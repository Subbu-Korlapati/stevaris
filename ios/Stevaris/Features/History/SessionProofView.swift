import Combine
import SwiftUI

/// Maps `SessionProofEntry.action` (the backend's curated allow-list, see
/// `app/services/session_proof_service.py`) to a display icon/color. Purely
/// cosmetic -- `label`/`description` are always the plain-language source
/// of truth; an unmapped action still renders fine with the fallback icon.
private enum SessionProofIcon {
    static func systemImage(for action: String) -> String {
        switch action {
        case "requires_action": return "hand.raised.fill"
        case "authorize": return "lock.fill"
        case "bind", "legacy_fallback_bind": return "bolt.fill"
        case "capture": return "checkmark.circle.fill"
        case "void", "hold_canceled": return "arrow.uturn.backward.circle.fill"
        case "incomplete", "hold_failed": return "exclamationmark.triangle.fill"
        case "refund": return "arrow.counterclockwise.circle.fill"
        default: return "circle.fill"
        }
    }

    static func color(for action: String) -> Color {
        switch action {
        case "capture": return AppTheme.Colors.success
        case "incomplete", "hold_failed": return AppTheme.Colors.danger
        case "void", "hold_canceled", "refund": return AppTheme.Colors.warning
        default: return AppTheme.Colors.brandPrimary
        }
    }
}

@MainActor
final class SessionProofViewModel: ObservableObject {
    @Published var proof: SessionProof?
    @Published var isLoading = false
    @Published var errorMessage: String?

    private let intentId: String
    private let apiClient: APIClient

    init(intentId: String, apiClient: APIClient) {
        self.intentId = intentId
        self.apiClient = apiClient
    }

    func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            proof = try await apiClient.sessionProof(intentId: intentId)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// "Session Proof" (plan §6 Phase 2 `session-proof`) -- a plain-language,
/// chronological timeline of what happened to a session's money: when a
/// hold was placed, when charging started, and how it concluded (captured,
/// refunded, or released with no charge). Reads
/// `GET /v1/sessions/{id}/proof`, which is *already* curated server-side
/// (`app/services/session_proof_service.py`) -- this view never sees, and
/// so can never accidentally render, the internal `payment_audit_log`
/// ledger's raw `actor`/`metadata` columns.
///
/// Available for every terminal outcome (not just captured ones) -- shown
/// from `HistoryView` for every session, and linked from `ReceiptView` for
/// the captured case as a "how was this calculated" companion to the
/// invoice breakdown.
struct SessionProofView: View {
    let intentId: String
    @StateObject private var viewModel: SessionProofViewModel

    init(intentId: String, apiClient: APIClient) {
        self.intentId = intentId
        _viewModel = StateObject(wrappedValue: SessionProofViewModel(intentId: intentId, apiClient: apiClient))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppTheme.Spacing.lg) {
                if let proof {
                    summary(proof)
                    if proof.timeline.isEmpty {
                        EmptyStateView("No timeline yet", systemImage: "clock.arrow.circlepath")
                            .frame(height: 160)
                    } else {
                        timeline(proof)
                    }
                } else if viewModel.isLoading {
                    ProgressView()
                } else if let error = viewModel.errorMessage {
                    Text(error).foregroundStyle(AppTheme.Colors.danger)
                }
            }
            .padding(AppTheme.Spacing.lg)
        }
        .navigationTitle("Session proof")
        .navigationBarTitleDisplayMode(.inline)
        .task { await viewModel.load() }
    }

    private var proof: SessionProof? { viewModel.proof }

    private func summary(_ proof: SessionProof) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
            Text(proof.chargePointIdentifier ?? "Charging session")
                .font(AppTheme.Typography.headline)
            HStack {
                Text(proof.status.replacingOccurrences(of: "_", with: " ").capitalized)
                    .font(AppTheme.Typography.caption)
                    .foregroundStyle(AppTheme.Colors.textSecondary)
                Spacer()
                if let captured = proof.amountCaptured, captured > 0, let currency = proof.currency {
                    Text(Money.format(captured, currency: currency))
                        .font(AppTheme.Typography.headline)
                } else if let authorized = proof.amountAuthorized, let currency = proof.currency {
                    Text("\(Money.format(authorized, currency: currency)) held")
                        .font(AppTheme.Typography.caption)
                        .foregroundStyle(AppTheme.Colors.textSecondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private func timeline(_ proof: SessionProof) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(proof.timeline.enumerated()), id: \.element.id) { index, entry in
                timelineRow(entry, isLast: index == proof.timeline.count - 1, currency: proof.currency)
            }
        }
    }

    private func timelineRow(_ entry: SessionProofEntry, isLast: Bool, currency: String?) -> some View {
        HStack(alignment: .top, spacing: AppTheme.Spacing.sm) {
            VStack(spacing: 0) {
                Image(systemName: SessionProofIcon.systemImage(for: entry.action))
                    .foregroundStyle(SessionProofIcon.color(for: entry.action))
                    .frame(width: 24, height: 24)
                if !isLast {
                    Rectangle()
                        .fill(AppTheme.Colors.textSecondary.opacity(0.25))
                        .frame(width: 2)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(entry.label).font(AppTheme.Typography.headline)
                    Spacer()
                    if let amount = entry.amount, let currency {
                        Text(Money.format(amount, currency: currency))
                            .font(AppTheme.Typography.caption)
                    }
                }
                Text(entry.description)
                    .font(AppTheme.Typography.caption)
                    .foregroundStyle(AppTheme.Colors.textSecondary)
                if let when = SessionProofView.displayDate(entry.occurredAt) {
                    Text(when)
                        .font(AppTheme.Typography.caption)
                        .foregroundStyle(AppTheme.Colors.textSecondary.opacity(0.7))
                }
            }
            .padding(.bottom, AppTheme.Spacing.md)
        }
    }

    /// Best-effort ISO-8601 -> locale-formatted display string; falls back
    /// to `nil` (row simply omits a timestamp) rather than showing a raw
    /// unparsed string if the backend's format ever drifts.
    static func displayDate(_ iso: String?) -> String? {
        guard let iso else { return nil }
        let isoFormatter = ISO8601DateFormatter()
        isoFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var date = isoFormatter.date(from: iso)
        if date == nil {
            isoFormatter.formatOptions = [.withInternetDateTime]
            date = isoFormatter.date(from: iso)
        }
        guard let date else { return nil }
        let display = DateFormatter()
        display.dateStyle = .medium
        display.timeStyle = .short
        return display.string(from: date)
    }
}
