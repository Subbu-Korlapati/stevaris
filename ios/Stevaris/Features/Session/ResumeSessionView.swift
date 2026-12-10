import SwiftUI

/// Re-attaches to a session that was authorized/active when the app was
/// last killed (plan §4's "app closed/phone died" case) -- see
/// `ActiveSessionStore`. A thin, resume-only sibling of `EstimateView`: it
/// skips straight to `SessionViewModel.resume`, since there's no estimate to
/// re-review for a hold that's already been placed.
struct ResumeSessionView: View {
    @StateObject private var viewModel: SessionViewModel
    let ref: ActiveSessionRef

    init(ref: ActiveSessionRef, apiClient: APIClient? = nil) {
        self.ref = ref
        _viewModel = StateObject(wrappedValue: SessionViewModel(
            chargePointIdentifier: ref.chargePointIdentifier, connectorId: ref.connectorId,
            apiClient: apiClient ?? APIClient()
        ))
    }

    var body: some View {
        VStack(spacing: AppTheme.Spacing.lg) {
            switch viewModel.phase {
            case .active(let status), .stopping(let status), .finished(let status):
                ActiveSessionView(status: status, viewModel: viewModel)
            case .failed(let message):
                VStack(spacing: AppTheme.Spacing.md) {
                    Text(message).foregroundStyle(AppTheme.Colors.danger)
                    Button("Try again") { Task { await viewModel.resume(intentId: ref.intentId) } }
                        .buttonStyle(PrimaryButtonStyle())
                }
            case .estimating, .reviewing, .authorizing, .requiresPaymentConfirmation:
                // Not reachable via resume (those phases precede the first
                // `beginPolling` call that persists an `ActiveSessionRef` in
                // the first place) -- handled only so the switch is exhaustive.
                ProgressView("Reconnecting…")
            }
        }
        .padding(AppTheme.Spacing.lg)
        .navigationTitle("Active session")
        // `resume` ignores a repeat call while its poll is already running.
        // This `.task` restarts on every appearance; letting that cancel the
        // in-flight status request showed the word "cancelled" and stopped
        // the loop, so the live session only came back from "View active session".
        .task { await viewModel.resume(intentId: ref.intentId) }
    }
}
