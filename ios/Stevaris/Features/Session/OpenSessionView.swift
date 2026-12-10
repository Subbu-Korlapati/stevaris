import SwiftUI

/// Where a charging notification or Live Activity tap lands. Same screen as
/// "View active session" (`ResumeSessionView`), never the pre-charge quote.
struct OpenSessionView: View {
    let request: SessionOpenRequest
    let apiClient: APIClient
    @State private var ref: ActiveSessionRef?
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if let ref {
                ResumeSessionView(ref: ref, apiClient: apiClient)
            } else if let errorMessage {
                VStack(spacing: AppTheme.Spacing.md) {
                    Text(errorMessage).foregroundStyle(AppTheme.Colors.danger)
                    Button("Try again") { Task { await resolve() } }
                        .buttonStyle(PrimaryButtonStyle())
                }
                .padding(AppTheme.Spacing.lg)
                .navigationTitle("Active session")
            } else {
                ProgressView("Opening session…")
                    .padding(AppTheme.Spacing.lg)
                    .navigationTitle("Active session")
            }
        }
        .task { await resolve() }
    }

    private func resolve() async {
        if let existing = OpenSessionResolution.ref(for: request, stored: ActiveSessionStore.shared.load()) {
            ref = existing
            return
        }
        do {
            let status = try await apiClient.sessionStatus(intentId: request.intentId)
            guard let chargePoint = status.chargePointIdentifier else {
                errorMessage = "This session is no longer available."
                return
            }
            let resolved = ActiveSessionRef(
                intentId: status.id,
                chargePointIdentifier: chargePoint,
                connectorId: status.connectorId
            )
            let terminal = SessionStateMachine.resolve(
                intentStatus: status.status,
                transactionId: status.transactionId,
                liveState: nil,
                stopRequested: false
            ).isTerminal
            if !terminal {
                ActiveSessionStore.shared.save(resolved)
            }
            ref = resolved
        } catch {
            if Task.isCancelled || error.isRequestCancellation { return }
            errorMessage = error.localizedDescription
        }
    }
}

/// The on-device pointer wins when it is this same intent. Otherwise the
/// link's own charger id is enough to open the screen without another
/// round trip. Nil means `GET /v1/sessions/{id}` still has to fill it in.
enum OpenSessionResolution {
    static func ref(for request: SessionOpenRequest, stored: ActiveSessionRef?) -> ActiveSessionRef? {
        if let stored, stored.intentId == request.intentId {
            return stored
        }
        guard let chargePoint = request.chargePointIdentifier, !chargePoint.isEmpty else { return nil }
        return ActiveSessionRef(
            intentId: request.intentId,
            chargePointIdentifier: chargePoint,
            connectorId: request.connectorId
        )
    }
}
