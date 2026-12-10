import Combine
import Foundation

/// Top-level screen-routing state for the estimate -> authorize -> active ->
/// stop flow (which of `EstimateView`'s child screens to show).
/// `SessionStateMachine` (plan §4) owns the finer-grained mapping of every
/// `payment_intents.status` value -- including `incomplete`/`expired`/
/// `refunded` -- to a dedicated UI state and failure screen *within*
/// `.active`/`.stopping`/`.finished`, since all three of those carry a
/// `SessionStatus` and are rendered by the same `ActiveSessionView`.
nonisolated enum SessionPhase: Equatable, Sendable {
    case estimating
    case reviewing(EstimateResponse)
    case authorizing
    case requiresPaymentConfirmation(clientSecret: String, intentId: String)
    case active(SessionStatus)
    /// Carries the last known `SessionStatus` (rather than being payload-less)
    /// so `ActiveSessionView` keeps showing the rich "stopping/finalizing"
    /// state -- driven by `SessionStateMachine` -- instead of a
    /// context-free spinner while the stop is in flight.
    case stopping(SessionStatus)
    case finished(SessionStatus)
    case failed(String)

    var entryKind: SessionEntryResolver.PhaseKind {
        switch self {
        case .estimating: return .estimating
        case .reviewing: return .reviewing
        case .authorizing: return .authorizing
        case .requiresPaymentConfirmation: return .confirmingPayment
        case .active: return .active
        case .stopping: return .stopping
        case .finished: return .finished
        case .failed: return .failed
        }
    }
}

@MainActor
final class SessionViewModel: ObservableObject {
    @Published var phase: SessionPhase = .estimating

    let chargePointIdentifier: String
    let connectorId: Int?
    let apiClient: APIClient
    private var pollTask: Task<Void, Never>?
    private var estimateRefreshTask: Task<Void, Never>?
    /// Retained for the life of the system Apple Pay sheet. The sheet is
    /// presented while `phase` stays `.reviewing`, so a tab change does not
    /// reload the quote out from under it (`SessionEntryResolver` keeps
    /// `.reviewing`).
    private var applePayPresenter: ApplePayPresenter?
    private var pendingApplePayIntentId: String?
    /// Set by `stop()` so a still-in-flight poll tick doesn't overwrite the
    /// "Stopping..." UI back to `.active` before the backend has actually
    /// finalized the stop (remote-stop -> stop_transaction -> capture is not
    /// instantaneous). Read (not just written) by `ActiveSessionView` via
    /// `SessionStateMachine.resolve`, hence not `private`.
    private(set) var stopRequested = false
    /// Intent this screen is attached to, once a hold exists. Kept even when
    /// the poll loop has stopped, so Try again resumes that session instead
    /// of opening a second quote on top of it.
    private var attachedIntentId: String?
    /// True while `pollTask` is the loop for `pollGeneration`. A second
    /// `resume` (every time SwiftUI restarts `.task`) must not cancel it.
    private var pollLoopRunning = false
    private var pollGeneration = 0
    /// True when this screen should show the active-session chrome while the
    /// first status fetch is still in flight. The default `.estimating`
    /// phase otherwise means "Getting a quote…", which is the Pay & charge
    /// screen the driver was briefly seeing on top of a live session.
    private(set) var isAttachingToExistingSession = false

    init(chargePointIdentifier: String, connectorId: Int?, apiClient: APIClient) {
        self.chargePointIdentifier = chargePointIdentifier
        self.connectorId = connectorId
        self.apiClient = apiClient
        if let stored = ActiveSessionStore.shared.load(),
           stored.matches(chargePointIdentifier: chargePointIdentifier, connectorId: connectorId) {
            attachedIntentId = stored.intentId
            isAttachingToExistingSession = true
        }
    }

    var screenTitle: String {
        switch phase {
        case .active, .stopping, .finished:
            return "Active session"
        default:
            return isAttachingToExistingSession ? "Active session" : "Review"
        }
    }

    /// Called from `EstimateView`'s `.task`, which SwiftUI cancels and runs
    /// again whenever that view disappears and comes back — switching tabs,
    /// or opening Notification Center. It must not reload the quote over a
    /// session that is already on screen.
    func handleAppearance(estKwh: Double) async {
        let decision = SessionEntryResolver.resolve(
            phase: phase.entryKind,
            chargePointIdentifier: chargePointIdentifier,
            connectorId: connectorId,
            stored: ActiveSessionStore.shared.load(),
            pollingIntentId: attachedIntentId,
            pollLoopRunning: pollLoopRunning
        )
        switch decision {
        case .loadEstimate:
            await loadEstimate(estKwh: estKwh)
        case .resume(let intentId):
            await resume(intentId: intentId)
        case .keep:
            break
        }
    }

    func loadEstimate(estKwh: Double = 20) async {
        switch phase {
        case .active, .stopping, .authorizing, .requiresPaymentConfirmation:
            return
        default:
            break
        }
        attachedIntentId = nil
        isAttachingToExistingSession = false
        phase = .estimating
        do {
            let estimate = try await apiClient.estimate(
                chargePointIdentifier: chargePointIdentifier, connectorId: connectorId, estKwh: estKwh
            )
            guard !Task.isCancelled else { return }
            phase = .reviewing(estimate)
        } catch {
            if Task.isCancelled || error.isRequestCancellation { return }
            phase = .failed(error.localizedDescription)
        }
    }

    /// Slider moved. Refresh the quote in place so the hold shown on the
    /// Apple Pay sheet is the hold `authorize` will create for this kWh.
    /// A failure leaves the previous quote up; Apple Pay stays disabled
    /// until the quote's kWh matches the slider again.
    func scheduleEstimateRefresh(estKwh: Double) {
        if case .reviewing(let estimate) = phase,
           ApplePaySupport.quoteMatches(estimatedKwh: estimate.estimatedKwh, selectedKwh: estKwh) {
            return
        }
        estimateRefreshTask?.cancel()
        estimateRefreshTask = Task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            await refreshEstimate(estKwh: estKwh)
        }
    }

    private func refreshEstimate(estKwh: Double) async {
        guard case .reviewing = phase else { return }
        do {
            let estimate = try await apiClient.estimate(
                chargePointIdentifier: chargePointIdentifier, connectorId: connectorId, estKwh: estKwh
            )
            guard !Task.isCancelled else { return }
            if case .reviewing = phase {
                phase = .reviewing(estimate)
            }
        } catch {
            if Task.isCancelled || error.isRequestCancellation { return }
        }
    }

    /// Opens the system Apple Pay sheet for this quote's hold. The sheet is
    /// presented before `POST /v1/sessions/authorize`. The authorize call
    /// runs from PassKit's delegate, after the driver confirms, and must
    /// come back with the same minor-unit amount or we refuse to confirm.
    func beginApplePay(estimate: EstimateResponse) {
        guard applePayPresenter == nil else { return }
        estimateRefreshTask?.cancel()
        let hold = estimate.recommendedHoldCents
        let currency = estimate.currency
        let kwh = estimate.estimatedKwh
        let idempotencyKey = UUID().uuidString
        let presenter = ApplePayPresenter(
            clientSecretProvider: { [weak self] in
                guard let self else { throw ApplePayError.unavailable }
                let result = try await self.apiClient.authorize(
                    chargePointIdentifier: self.chargePointIdentifier,
                    connectorId: self.connectorId,
                    estKwh: kwh,
                    preferWallet: true,
                    idempotencyKey: idempotencyKey
                )
                guard result.amountAuthorized == hold,
                      result.currency.uppercased() == currency.uppercased() else {
                    throw ApplePayError.amountMismatch
                }
                guard result.requiresAction == true, let secret = result.clientSecret, !secret.isEmpty else {
                    throw ApplePayError.missingClientSecret
                }
                self.pendingApplePayIntentId = result.paymentIntentId
                return secret
            },
            onFinish: { [weak self] result in
                guard let self else { return }
                let intentId = self.pendingApplePayIntentId
                self.applePayPresenter = nil
                self.pendingApplePayIntentId = nil
                switch result {
                case .success:
                    guard let intentId else {
                        self.markFailed("Apple Pay completed without a session.")
                        return
                    }
                    Task { await self.paymentConfirmed(intentId: intentId) }
                case .failure(let error):
                    self.markFailed(error.localizedDescription)
                }
            }
        )
        guard presenter.present(
            currencyCode: currency,
            summaryItems: ApplePaySupport.chargingHoldSummary(minorUnits: hold, currency: currency)
        ) else {
            markFailed(ApplePayError.unavailable.localizedDescription)
            return
        }
        applePayPresenter = presenter
    }

    /// `paymentMethodId` nil -> the backend resolves the caller's default
    /// saved card server-side (see routes_payments.py::authorize); pass a
    /// specific `pm_...` to override. Saved-card checkout does not send
    /// `prefer_wallet`. Apple Pay uses `beginApplePay`, which does.
    func authorize(estKwh: Double, paymentMethodId: String? = nil, preferWallet: Bool = false) async {
        phase = .authorizing
        do {
            let result = try await apiClient.authorize(
                chargePointIdentifier: chargePointIdentifier, connectorId: connectorId, estKwh: estKwh,
                paymentMethodId: paymentMethodId, preferWallet: preferWallet, idempotencyKey: UUID().uuidString
            )
            if result.requiresAction == true, let secret = result.clientSecret {
                phase = .requiresPaymentConfirmation(clientSecret: secret, intentId: result.paymentIntentId)
            } else {
                await beginPolling(intentId: result.paymentIntentId)
            }
        } catch {
            if Task.isCancelled || error.isRequestCancellation { return }
            phase = .failed(error.localizedDescription)
        }
    }

    /// Call after `StripeService`/PaymentSheet reports the hosted element
    /// was confirmed -- the session itself starts asynchronously off the
    /// backend's webhook (see authorization_service.complete_pending_authorization),
    /// so this just starts polling for the resulting status.
    func paymentConfirmed(intentId: String) async {
        await beginPolling(intentId: intentId)
    }

    /// Re-attaches to an already-authorized session after the app was
    /// relaunched mid-charge (plan §4's "app closed/phone died" case) --
    /// see `ActiveSessionStore`. Deliberately re-fetches fresh status rather
    /// than trusting anything cached; the persisted ref is just "which
    /// session to ask about", never the session's actual state.
    ///
    /// A second call for the same intent, while the poll is already running,
    /// does nothing. `.task` runs again on every appearance; cancelling the
    /// in-flight `GET /v1/sessions/{id}` made that request's "cancelled"
    /// error the whole screen.
    func resume(intentId: String) async {
        if pollLoopRunning, attachedIntentId == intentId { return }
        isAttachingToExistingSession = true
        if !isShowingLivePhase {
            phase = .estimating
        }
        await beginPolling(intentId: intentId)
    }

    /// Estimate-screen Try again. A failure while attached to a session
    /// retries that session; a failure of the quote itself fetches another.
    func retry(estKwh: Double) async {
        if let attachedIntentId {
            await resume(intentId: attachedIntentId)
        } else {
            await loadEstimate(estKwh: estKwh)
        }
    }

    /// Surfaces a client-side failure that never touched the API (e.g. the
    /// Stripe PaymentSheet itself reporting `.failed`) through the same
    /// `.failed` phase API errors use, so `EstimateView` has one code path
    /// for "show the error + let them retry" either way.
    func markFailed(_ message: String) {
        phase = .failed(message)
    }

    func stop(intentId: String) async {
        stopRequested = true
        if case .active(let status) = phase {
            phase = .stopping(status)
        }
        do {
            _ = try await apiClient.stopSession(intentId: intentId, idempotencyKey: UUID().uuidString)
        } catch {
            if Task.isCancelled || error.isRequestCancellation { return }
            stopRequested = false
            // The stop may not have reached the server. Put the charging
            // card back so the driver can tap Stop again. Do not replace it
            // with the phone's "network connection was lost" screen.
            if error.isTransientConnection, case .stopping(let status) = phase {
                phase = .active(status)
                return
            }
            phase = .failed(error.localizedDescription)
        }
    }

    private var isShowingLivePhase: Bool {
        switch phase {
        case .active, .stopping, .finished:
            return true
        default:
            return false
        }
    }

    private func beginPolling(intentId: String) async {
        if pollLoopRunning, attachedIntentId == intentId { return }
        pollGeneration += 1
        let generation = pollGeneration
        attachedIntentId = intentId
        pollLoopRunning = true
        ActiveSessionStore.shared.save(ActiveSessionRef(
            intentId: intentId, chargePointIdentifier: chargePointIdentifier, connectorId: connectorId
        ))
        // Started as early as possible (right after the hold is placed,
        // before the charger has even confirmed the handshake) so its
        // push-to-update token is registered with the backend well before
        // `push_service.notify_charging_confirmed` needs to reach it --
        // see `PushManager.startActivity`'s doc comment.
        PushManager.shared.startActivity(intentId: intentId, chargePointIdentifier: chargePointIdentifier)
        pollTask?.cancel()
        pollTask = Task {
            defer { self.endPollLoop(generation: generation) }
            while !Task.isCancelled {
                do {
                    let status = try await self.apiClient.sessionStatus(intentId: intentId)
                    if generation != self.pollGeneration || Task.isCancelled { return }
                    // Reuse SessionStateMachine's own terminal-status list rather
                    // than duplicating it, so the two can never drift apart.
                    let resolved = SessionStateMachine.resolve(
                        intentStatus: status.status, transactionId: status.transactionId,
                        liveState: nil, stopRequested: false
                    )
                    if resolved.isTerminal {
                        ActiveSessionStore.shared.clear()
                        PushManager.shared.endActivity()
                        self.attachedIntentId = nil
                        self.isAttachingToExistingSession = false
                        self.phase = .finished(status)
                        return
                    }
                    self.phase = self.stopRequested ? .stopping(status) : .active(status)
                } catch {
                    if generation != self.pollGeneration || Task.isCancelled || error.isRequestCancellation {
                        if error.isRequestCancellation, generation == self.pollGeneration, !Task.isCancelled {
                            try? await Task.sleep(nanoseconds: 1_000_000_000)
                            continue
                        }
                        return
                    }
                    // A dropped phone request is not a failed charge. The
                    // status polls above all returned 200 while the charger
                    // kept heartbeating. Keep the charging card and ask again.
                    if error.isTransientConnection {
                        try? await Task.sleep(nanoseconds: 3_000_000_000)
                        continue
                    }
                    self.phase = .failed(error.localizedDescription)
                    return
                }
                try? await Task.sleep(nanoseconds: 3_000_000_000)
            }
        }
    }

    private func endPollLoop(generation: Int) {
        if generation == pollGeneration {
            pollLoopRunning = false
        }
    }

    deinit {
        pollTask?.cancel()
    }
}
