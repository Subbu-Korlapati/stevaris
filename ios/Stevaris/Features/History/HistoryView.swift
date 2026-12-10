import Combine
import SwiftUI

@MainActor
final class HistoryViewModel: ObservableObject {
    @Published var chargingItems: [ChargingHistoryItem] = []
    @Published var isLoading = false
    @Published var errorMessage: String?

    /// Exposed (not `private`) so `HistoryView` can hand the same client to
    /// `ReceiptView` -- one `APIClient` per screen tree, consistent with
    /// `EstimateView`/`ActiveSessionView`.
    let apiClient: APIClient

    init(apiClient: APIClient) {
        self.apiClient = apiClient
    }

    func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let page = try await apiClient.chargingHistory()
            chargingItems = page.items
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

/// Terminal statuses a session can settle into (mirrors
/// `app/domain/enums.py::TERMINAL_STATES`) -- every one of these has a
/// meaningful Session Proof timeline, even the non-captured outcomes
/// (canceled/expired/incomplete explain *why* nothing was charged).
private let terminalHistoryStatuses: Set<String> = [
    "captured", "partially_captured", "canceled", "expired", "incomplete", "failed", "refunded",
]
private let captureStatuses: Set<String> = ["captured", "partially_captured"]

/// `GET /v1/history/charging` -- past charging sessions. Rows for a
/// captured/partially-captured session open the invoice (`ReceiptView`,
/// which itself links onward to Session Proof); every other terminal
/// outcome (canceled/expired/incomplete/failed/refunded -- no invoice
/// exists for these) opens `SessionProofView` directly, so a driver can
/// always see *why* a session ended the way it did, not just the ones that
/// resulted in a charge.
struct HistoryView: View {
    @StateObject private var viewModel: HistoryViewModel

    init(apiClient: APIClient? = nil) {
        _viewModel = StateObject(wrappedValue: HistoryViewModel(apiClient: apiClient ?? APIClient()))
    }

    var body: some View {
        List {
            if let error = viewModel.errorMessage {
                Text(error).foregroundStyle(AppTheme.Colors.danger)
            }
            ForEach(viewModel.chargingItems) { item in
                NavigationLink {
                    if captureStatuses.contains(item.status) {
                        ReceiptView(intentId: item.paymentIntentId, apiClient: viewModel.apiClient)
                    } else {
                        SessionProofView(intentId: item.paymentIntentId, apiClient: viewModel.apiClient)
                    }
                } label: {
                    VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
                        Text(item.chargePointIdentifier ?? "Unknown charger")
                            .font(AppTheme.Typography.headline)
                        HStack {
                            Text(item.status.replacingOccurrences(of: "_", with: " ").capitalized)
                                .font(AppTheme.Typography.caption)
                            Spacer()
                            if let cost = item.amountCaptured, let currency = item.currency {
                                Text(Money.format(cost, currency: currency))
                            }
                        }
                        .font(AppTheme.Typography.caption)
                    }
                }
                .disabled(!terminalHistoryStatuses.contains(item.status))
            }
        }
        .overlay {
            if viewModel.isLoading && viewModel.chargingItems.isEmpty {
                ProgressView()
            } else if viewModel.chargingItems.isEmpty && !viewModel.isLoading {
                EmptyStateView("No sessions yet", systemImage: "clock.arrow.circlepath")
            }
        }
        .navigationTitle("Activity")
        .refreshable { await viewModel.load() }
        .task { await viewModel.load() }
    }
}
