import Combine
import SwiftUI

/// Streams `WS /v1/sessions/{id}/live` for sub-second energy/power/cost
/// updates while a session is actually charging. Deliberately separate from
/// `SessionViewModel`'s 3s REST poll (which only carries
/// `payment_intents` fields, no meter data) -- kept its own small view model
/// so a WS reconnect/teardown is scoped to exactly the lifetime of
/// `ActiveSessionView` being on screen.
@MainActor
final class LiveMetricsViewModel: ObservableObject {
    @Published private(set) var snapshot: LiveSessionSnapshot?

    private let apiClient: APIClient
    private let socket = LiveSessionSocket()
    private var streamTask: Task<Void, Never>?
    private var connectedIntentId: String?

    init(apiClient: APIClient) {
        self.apiClient = apiClient
    }

    func connect(intentId: String) {
        guard connectedIntentId != intentId else { return }
        connectedIntentId = intentId
        streamTask?.cancel()
        streamTask = Task {
            guard let token = await apiClient.currentAccessToken() else { return }
            do {
                for try await snap in socket.connect(intentId: intentId, accessToken: token, baseURL: apiClient.baseURL) {
                    snapshot = snap
                }
            } catch {
                // Best-effort: SessionStateMachine's REST-driven resolution
                // remains correct without live meter numbers -- a WS drop
                // just means those numbers stop updating, not an error worth
                // surfacing to the user.
            }
        }
    }

    func disconnect() {
        connectedIntentId = nil
        streamTask?.cancel()
        socket.disconnect()
    }

    deinit {
        socket.disconnect()
    }
}

/// Renders whatever `SessionStateMachine.resolve` says the session is doing
/// right now -- driven by `SessionStatus` (REST, money truth) and
/// `LiveMetricsViewModel.snapshot` (WS, OCPP truth). Covers every node in the
/// plan's §4 state diagram: handshake -> charging -> (optionally paused) ->
/// stop requested -> finalizing -> one of several terminal outcomes, each
/// with its own copy and next action (view receipt / update payment method /
/// retry) rather than a single generic "finished" screen.
struct ActiveSessionView: View {
    let status: SessionStatus
    let viewModel: SessionViewModel
    @StateObject private var liveMetrics: LiveMetricsViewModel

    init(status: SessionStatus, viewModel: SessionViewModel) {
        self.status = status
        self.viewModel = viewModel
        _liveMetrics = StateObject(wrappedValue: LiveMetricsViewModel(apiClient: viewModel.apiClient))
    }

    private var resolvedState: SessionUIState {
        SessionStateMachine.resolve(
            intentStatus: status.status,
            transactionId: status.transactionId,
            liveState: liveMetrics.snapshot?.state,
            stopRequested: viewModel.stopRequested
        )
    }

    private var copy: SessionStateCopy { SessionStateMachine.copy(for: resolvedState) }

    /// The WS is only useful once a transaction is bound and the session
    /// hasn't reached a terminal state -- connecting before that (or after)
    /// would just spin up a socket the backend will immediately close.
    private var shouldStreamLiveMetrics: Bool {
        status.transactionId != nil && !resolvedState.isTerminal
    }

    var body: some View {
        VStack(spacing: AppTheme.Spacing.lg) {
            Text(copy.title)
                .font(AppTheme.Typography.headline)
                .foregroundStyle(titleColor)

            switch resolvedState {
            case .waitingForHandshake:
                startingSequence
            case .chargingConfirmed, .paused, .stopRequested, .finalizing:
                chargingMetrics
                if resolvedState == .paused {
                    Text(copy.message).font(AppTheme.Typography.caption)
                        .foregroundStyle(AppTheme.Colors.warning)
                        .multilineTextAlignment(.center)
                } else if resolvedState == .stopRequested || resolvedState == .finalizing {
                    HStack(spacing: AppTheme.Spacing.sm) {
                        ProgressView().controlSize(.small)
                        Text(copy.message).font(AppTheme.Typography.caption)
                            .foregroundStyle(AppTheme.Colors.textSecondary)
                    }
                }
            case .captured, .canceled, .startFailed, .incomplete, .refunded, .failed:
                terminalSummary
            }

            if resolvedState == .waitingForHandshake || resolvedState == .chargingConfirmed
                || resolvedState == .paused {
                Button("Stop charging") {
                    HapticManager.shared.tap()
                    Task { await viewModel.stop(intentId: status.id) }
                }
                .buttonStyle(PrimaryButtonStyle(isDestructive: true))
            }
        }
        .cardStyle()
        .onAppear { updateLiveMetricsConnection() }
        .onChangeCompat(of: resolvedState) { newState in
            updateLiveMetricsConnection()
            hapticFeedback(for: newState)
        }
        .onDisappear { liveMetrics.disconnect() }
    }

    /// One haptic per meaningful state TRANSITION (never on first render --
    /// `onChangeCompat` only fires on an actual value change, so the initial
    /// `.waitingForHandshake` never buzzes) -- lets a driver feel a session
    /// go from "charging" to "paused"/"done" without having to keep glancing
    /// at the screen, matching the plan's "important actions and
    /// charging-session state changes" haptic requirement.
    private func hapticFeedback(for state: SessionUIState) {
        switch state {
        case .chargingConfirmed, .captured, .refunded:
            HapticManager.shared.success()
        case .paused, .canceled:
            HapticManager.shared.warning()
        case .startFailed, .incomplete, .failed:
            HapticManager.shared.error()
        case .stopRequested, .finalizing:
            HapticManager.shared.tap()
        case .waitingForHandshake:
            break
        }
    }

    private func updateLiveMetricsConnection() {
        if shouldStreamLiveMetrics {
            liveMetrics.connect(intentId: status.id)
        } else {
            liveMetrics.disconnect()
        }
    }

    /// "Payment authorized -> charger reserved -> waiting for handshake" --
    /// a stuck hold here times out server-side (reconciliation sweep) into
    /// `expired`, which the REST poll picks up as `.startFailed`, so there's
    /// no separate client-side timeout to manage; the reassurance copy
    /// (`copy.message`) covers the "cable not detected"/"wrong stall" cases
    /// from the research doc's failure table.
    private var startingSequence: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.sm) {
            startingStep("Payment authorized", done: true)
            startingStep("Charger reserved", done: true)
            HStack(spacing: AppTheme.Spacing.sm) {
                ProgressView().controlSize(.small)
                Text("Waiting for the charger to confirm...")
                    .font(AppTheme.Typography.body)
            }
            Text(copy.message)
                .font(AppTheme.Typography.caption)
                .foregroundStyle(AppTheme.Colors.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func startingStep(_ title: String, done: Bool) -> some View {
        Label(title, systemImage: done ? "checkmark.circle.fill" : "circle")
            .foregroundStyle(done ? AppTheme.Colors.success : AppTheme.Colors.textSecondary)
    }

    private var chargingMetrics: some View {
        VStack(spacing: AppTheme.Spacing.sm) {
            if let snapshot = liveMetrics.snapshot {
                HStack(spacing: AppTheme.Spacing.lg) {
                    metric(value: snapshot.powerKw.map { String(format: "%.1f kW", $0) } ?? "—", label: "Power")
                    metric(value: snapshot.energyKwh.map { String(format: "%.2f kWh", $0) } ?? "—", label: "Energy")
                }
                if let cost = snapshot.runningCost, let currency = snapshot.currency ?? status.currency {
                    Text(Money.format(cost, currency: currency))
                        .font(AppTheme.Typography.monoNumeric)
                    Text("Running cost").font(AppTheme.Typography.caption)
                        .foregroundStyle(AppTheme.Colors.textSecondary)
                }
            } else if let authorized = status.amountAuthorized, let currency = status.currency {
                Text("Hold placed").font(AppTheme.Typography.caption)
                Text(Money.format(authorized, currency: currency))
                    .font(AppTheme.Typography.monoNumeric)
                ProgressView("Connecting to live meter…").font(AppTheme.Typography.caption)
            }
        }
    }

    private func metric(value: String, label: String) -> some View {
        VStack {
            Text(value).font(AppTheme.Typography.monoNumeric)
            Text(label).font(AppTheme.Typography.caption).foregroundStyle(AppTheme.Colors.textSecondary)
        }
        .frame(maxWidth: .infinity)
    }

    /// One screen for every terminal branch in `SessionUIState` -- the
    /// research doc's "card declined"/"payment needs attention"/"final
    /// meter unavailable" failure cases each land here with copy and a CTA
    /// specific to what actually happened, rather than a single generic
    /// "session finished" message.
    private var terminalSummary: some View {
        VStack(spacing: AppTheme.Spacing.sm) {
            if case .captured = resolvedState, let captured = status.amountCaptured, let currency = status.currency {
                Text(Money.format(captured, currency: currency))
                    .font(AppTheme.Typography.monoNumeric)
                Text("Charged").font(AppTheme.Typography.caption)
                    .foregroundStyle(AppTheme.Colors.textSecondary)
            }
            Text(copy.message)
                .font(AppTheme.Typography.caption)
                .foregroundStyle(AppTheme.Colors.textSecondary)
                .multilineTextAlignment(.center)

            switch copy.action {
            case .viewReceipt:
                NavigationLink("View receipt") {
                    ReceiptView(intentId: status.id, apiClient: viewModel.apiClient)
                }
                .buttonStyle(PrimaryButtonStyle())
            case .managePaymentMethods:
                NavigationLink("Update payment method") {
                    WalletView(apiClient: viewModel.apiClient)
                }
                .buttonStyle(PrimaryButtonStyle())
            case .retry:
                // Back to a fresh estimate -- the failed hold is already
                // released server-side, so this is a normal new attempt,
                // not a resume of anything.
                Button("Try again") {
                    Task { await viewModel.loadEstimate() }
                }
                .buttonStyle(PrimaryButtonStyle())
            case .viewProof:
                NavigationLink("View session proof") {
                    SessionProofView(intentId: status.id, apiClient: viewModel.apiClient)
                }
                .buttonStyle(PrimaryButtonStyle())
            case .none:
                EmptyView()
            }
        }
    }

    private var titleColor: Color {
        switch resolvedState {
        case .chargingConfirmed, .captured:
            return AppTheme.Colors.success
        case .paused, .stopRequested, .finalizing:
            return AppTheme.Colors.textPrimary
        case .startFailed, .incomplete, .failed:
            return AppTheme.Colors.danger
        case .waitingForHandshake, .canceled, .refunded:
            return AppTheme.Colors.textPrimary
        }
    }
}
