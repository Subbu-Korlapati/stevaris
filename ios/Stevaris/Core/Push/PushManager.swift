import ActivityKit
import Combine
import Foundation
import UIKit
import UserNotifications

/// Owns APNs device-token registration (alert-style pushes: charging
/// confirmed/captured/incomplete/hold-expired -- see `push_service.py`'s
/// `_send_alert`) and this session's Live Activity lifecycle (Dynamic
/// Island / Lock Screen while charging -- `push_service.py`'s
/// `_update_live_activity`).
///
/// A singleton (like `KeychainStore.shared`) rather than an
/// `@EnvironmentObject`: it needs to be reachable from `AppDelegate`'s
/// UIKit-era callback (`didRegisterForRemoteNotificationsWithDeviceToken`),
/// which has no access to SwiftUI's environment.
///
/// Every method here is deliberately best-effort/non-throwing at the call
/// site -- exactly like its backend counterpart, a push/Live-Activity
/// registration failure must never block or fail the charging flow itself.
@MainActor
public final class PushManager: NSObject, ObservableObject {
    public static let shared = PushManager()

    @Published public private(set) var deviceToken: String?
    /// Set when the driver taps a charging alert or Live Activity. The sheet
    /// in `MainTabView` clears it on dismiss. A new tap always allocates a
    /// new `SessionOpenRequest.id`, so opening the same session twice still
    /// presents.
    @Published public var sessionOpenRequest: SessionOpenRequest?

    private var apiClient: APIClient?
    private var currentActivity: Activity<ChargingActivityAttributes>?
    private var pushTokenTask: Task<Void, Never>?

    private override init() {}

    /// Call once at launch (see `StevarisApp.init`) so every registration
    /// call below has an `APIClient` to go through -- kept as a separate
    /// `configure` step (rather than an initializer parameter) since this
    /// is a singleton constructed before `AuthManager`/`APIClient` exist.
    public func configure(apiClient: APIClient) {
        self.apiClient = apiClient
    }

    // MARK: - Device registration (alert-style pushes)

    /// Requests notification authorization (alert/sound/badge) and, if
    /// granted, registers for remote notifications so
    /// `AppDelegate.didRegisterForRemoteNotificationsWithDeviceToken` fires.
    /// A denial here is a fully normal, silent outcome -- this whole flow
    /// is best-effort convenience (a captured/incomplete alert), never a
    /// gate on charging, so there is no retry UI or re-prompt anywhere.
    public func requestAuthorizationAndRegister() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            guard granted else { return }
            Task { @MainActor in
                UIApplication.shared.registerForRemoteNotifications()
            }
        }
    }

    /// Converts the raw APNs device token to the lowercase hex string the
    /// backend expects (`app/api/schemas.py::DeviceTokenRequest`) and posts
    /// it. Pulled out as a pure, `nonisolated` static function (no
    /// dependency on `PushManager`'s own `@MainActor` state) so the encoding
    /// itself is unit-testable without hopping actors or standing up a real
    /// `Data` from `UIApplicationDelegate`
    /// (see `StevarisTests/PushManagerTests.swift`).
    public nonisolated static func hexString(from data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    public func didRegister(deviceToken tokenData: Data) {
        let token = Self.hexString(from: tokenData)
        deviceToken = token
        Task { await postDeviceToken(token) }
    }

    public func didFailToRegister(error: Error) {
        // Best-effort: no device token this launch -- alert-style pushes
        // just won't arrive; nothing else in the app depends on this, and
        // Apple retries registration automatically on future launches.
    }

    private func postDeviceToken(_ token: String) async {
        guard let apiClient else { return }
        try? await apiClient.registerDevice(deviceToken: token, environment: AppConfig.apnsEnvironment)
    }

    // MARK: - Live Activity (Dynamic Island / Lock Screen while charging)

    /// Starts a Live Activity for a session that has just been authorized
    /// (called from `SessionViewModel.beginPolling`, i.e. before the
    /// charger has even confirmed the handshake) and streams its
    /// push-to-update token to the backend. Once
    /// `POST /v1/sessions/{id}/live-activity-token` has succeeded, the
    /// backend can push every subsequent update (`charging` ->
    /// optionally `paused`/`charging` again -> a terminal state) directly
    /// via APNs -- the app does not need to be foregrounded, or even
    /// running, for the Lock Screen / Dynamic Island to keep updating.
    ///
    /// A no-op if the user has disabled Live Activities (system-wide or
    /// for this app specifically) -- `SessionStateMachine`'s REST/WS-driven
    /// in-app UI is entirely unaffected either way, so there is nothing to
    /// surface to the user on failure.
    public func startActivity(intentId: String, chargePointIdentifier: String) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        if currentActivity?.attributes.paymentIntentId == intentId { return }
        if currentActivity != nil { endActivity() }

        let attributes = ChargingActivityAttributes(
            paymentIntentId: intentId, chargePointIdentifier: chargePointIdentifier
        )
        let initialState = ChargingActivityAttributes.ContentState(
            status: "authorized", energyKwh: 0, powerKw: nil, costMinorUnits: 0, currency: nil
        )
        do {
            let activity = try Activity<ChargingActivityAttributes>.request(
                attributes: attributes, content: ActivityContent(state: initialState, staleDate: nil), pushType: .token
            )
            currentActivity = activity
            observePushToken(of: activity, intentId: intentId)
        } catch {
            // e.g. per-app Live Activities disabled, or the OS refused for
            // some other reason -- see the doc comment above.
        }
    }

    private func observePushToken(of activity: Activity<ChargingActivityAttributes>, intentId: String) {
        pushTokenTask?.cancel()
        pushTokenTask = Task {
            for await tokenData in activity.pushTokenUpdates {
                guard let apiClient else { continue }
                let token = Self.hexString(from: tokenData)
                try? await apiClient.registerLiveActivityToken(
                    intentId: intentId, pushToken: token, environment: AppConfig.apnsEnvironment
                )
            }
        }
    }

    /// Ends the currently-tracked Live Activity, if any. Call once
    /// `SessionStateMachine` resolves a terminal state -- purely a local,
    /// best-effort tidy-up: the backend's own `event: "end"` push (see
    /// `push_service.py`'s terminal `notify_*` functions) is what actually
    /// finalizes the Activity's on-screen content when the app is
    /// backgrounded/killed and this method never runs, so ending it here
    /// too (with no final content) is just a same-process-foreground
    /// optimization, not the only path to a correct end state.
    public func endActivity() {
        pushTokenTask?.cancel()
        pushTokenTask = nil
        guard let activity = currentActivity else { return }
        currentActivity = nil
        Task {
            // `nil` content means "end without pushing one final content
            // update", matching the previous no-final-content behavior
            // described above.
            await activity.end(nil, dismissalPolicy: .default)
        }
    }

    // MARK: - Stale-Activity reconciliation (Dynamic Island reliability)

    /// Cleans up any Live Activity still alive at the OS level from a
    /// PREVIOUS process instance. `Activity<ChargingActivityAttributes>.activities`
    /// (ActivityKit's own "what's actually showing on the Lock Screen/Dynamic
    /// Island right now" list) survives app termination even though
    /// `currentActivity` above starts back at `nil` on every fresh launch --
    /// so relying solely on this app's own `endActivity()` calls (which only
    /// ever run while some `SessionViewModel` is alive and polling) or on the
    /// backend's push (`push_service._update_live_activity`, a no-op
    /// whenever `Settings.apns_configured` is false, e.g. this environment)
    /// leaves a real gap: a session that finished while the app was killed
    /// can leave its Activity on screen indefinitely. This is the fix --
    /// call once per launch (see `StevarisApp`'s `authManager.state`
    /// observer, right after requesting push authorization) so every
    /// leftover Activity gets checked against the ONE source of truth
    /// (`GET /v1/sessions/{id}`) and ended if the session it represents is
    /// no longer actually in progress.
    ///
    /// Any Activity found to still be genuinely active is adopted as
    /// `currentActivity` (rather than left untracked) so a later
    /// `startMonitoringArrival`-style resume (`ResumeSessionView` ->
    /// `SessionViewModel.resume` -> `beginPolling` -> `startActivity`) sees
    /// its id already tracked and correctly no-ops instead of ending and
    /// re-requesting a new one.
    public func reconcileStaleActivities(apiClient: APIClient) async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        for activity in Activity<ChargingActivityAttributes>.activities {
            await reconcile(activity, apiClient: apiClient)
        }
    }

    private func reconcile(_ activity: Activity<ChargingActivityAttributes>, apiClient: APIClient) async {
        let intentId = activity.attributes.paymentIntentId
        do {
            let status = try await apiClient.sessionStatus(intentId: intentId)
            let resolved = SessionStateMachine.resolve(
                intentStatus: status.status, transactionId: status.transactionId,
                liveState: nil, stopRequested: false
            )
            if resolved.isTerminal {
                await endStaleActivity(activity)
            } else {
                currentActivity = activity
                observePushToken(of: activity, intentId: intentId)
            }
        } catch let error as APIError {
            switch error {
            case .api:
                // The backend definitively rejected this intent id (not
                // found / not this customer's / etc, e.g. a Keychain-restored
                // session for an account that no longer exists) -- nothing
                // will ever resolve this any further, so end it now rather
                // than leave it on screen forever.
                await endStaleActivity(activity)
            case .unauthorized, .transport, .decoding, .invalidResponse:
                // Can't tell right now (token refresh failing at launch,
                // no connectivity, ...) -- leave it as-is rather than risk
                // ending a genuinely still-active session's Activity on a
                // transient hiccup. The next launch, or the driver actually
                // reopening this session, gets another chance to reconcile it.
                return
            }
        } catch {
            return
        }
    }

    // MARK: - Opening a session from a notification or Live Activity

    /// Alert payload (`payment_intent_id` from `push_service._send_alert`).
    /// No-op for notifications that aren't a session, such as arrival.
    public func openSession(userInfo: [AnyHashable: Any]) {
        guard let request = SessionLink.parse(userInfo: userInfo) else { return }
        sessionOpenRequest = request
    }

    /// `stevaris://session?...` from a Live Activity tap. Returns false for
    /// every other URL, including the auth callback, so the caller can fall
    /// through.
    public func openSession(url: URL) -> Bool {
        guard let request = SessionLink.parse(url: url) else { return false }
        sessionOpenRequest = request
        return true
    }

    private func endStaleActivity(_ activity: Activity<ChargingActivityAttributes>) async {
        if currentActivity?.id == activity.id {
            pushTokenTask?.cancel()
            pushTokenTask = nil
            currentActivity = nil
        }
        await activity.end(nil, dismissalPolicy: .immediate)
    }
}
