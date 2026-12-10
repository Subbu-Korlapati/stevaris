import Combine
import SwiftUI

/// `GET /v1/invoices` has no `payment_intent_id` filter (see
/// app/api/routes_payments.py::list_invoices) -- it's a small, per-user,
/// newest-first list, so fetching a page and matching client-side is
/// simpler than adding a query param the backend doesn't otherwise need.
/// `settlement_service.finalize` writes the invoice row a moment after it
/// flips the payment_intent to `captured` (see settlement_service.py:374-393),
/// so a session that *just* finished can briefly have no matching invoice
/// yet -- `load()` retries a few times before giving up.
@MainActor
final class ReceiptViewModel: ObservableObject {
    enum State: Equatable {
        case loading
        case found(Invoice)
        case pending
        case failed(String)
    }

    @Published var state: State = .loading

    private let intentId: String
    private let apiClient: APIClient

    init(intentId: String, apiClient: APIClient) {
        self.intentId = intentId
        self.apiClient = apiClient
    }

    func load() async {
        state = .loading
        for attempt in 0..<5 {
            do {
                let page = try await apiClient.invoices(limit: 20)
                if let match = page.items.first(where: { $0.paymentIntentId == intentId }) {
                    state = .found(match)
                    return
                }
            } catch {
                state = .failed(error.localizedDescription)
                return
            }
            if attempt < 4 {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
            }
        }
        state = .pending
    }
}

/// Receipt screen for a finished session -- amount breakdown (net/tax/gross),
/// VAT rate, and a link out to Stripe's hosted PDF (`invoice_pdf_url` /
/// `hosted_invoice_url`; never rendered in-app to avoid re-solving PDF
/// rendering the backend/Stripe already handles).
struct ReceiptView: View {
    let intentId: String
    let apiClient: APIClient
    @StateObject private var viewModel: ReceiptViewModel

    init(intentId: String, apiClient: APIClient) {
        self.intentId = intentId
        self.apiClient = apiClient
        _viewModel = StateObject(wrappedValue: ReceiptViewModel(intentId: intentId, apiClient: apiClient))
    }

    var body: some View {
        VStack(spacing: AppTheme.Spacing.lg) {
            switch viewModel.state {
            case .loading:
                ProgressView("Loading receipt…")
            case .found(let invoice):
                content(invoice)
            case .pending:
                VStack(spacing: AppTheme.Spacing.md) {
                    Image(systemName: "clock").font(.largeTitle)
                        .foregroundStyle(AppTheme.Colors.textSecondary)
                    Text("Your receipt is still being generated.")
                        .foregroundStyle(AppTheme.Colors.textSecondary)
                    Button("Check again") { Task { await viewModel.load() } }
                        .buttonStyle(PrimaryButtonStyle())
                }
            case .failed(let message):
                VStack(spacing: AppTheme.Spacing.md) {
                    Text(message).foregroundStyle(AppTheme.Colors.danger)
                    Button("Try again") { Task { await viewModel.load() } }
                        .buttonStyle(PrimaryButtonStyle())
                }
            }
        }
        .padding(AppTheme.Spacing.lg)
        .navigationTitle("Receipt")
        .task { await viewModel.load() }
    }

    @ViewBuilder
    private func content(_ invoice: Invoice) -> some View {
        let currency = invoice.currency ?? "EUR"
        VStack(alignment: .leading, spacing: AppTheme.Spacing.md) {
            VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
                if let number = invoice.invoiceNumber {
                    Text(number).font(AppTheme.Typography.caption)
                        .foregroundStyle(AppTheme.Colors.textSecondary)
                }
                if let gross = invoice.amountGross {
                    Text(Money.format(gross, currency: currency))
                        .font(AppTheme.Typography.title)
                }
                Text("Total charged").font(AppTheme.Typography.caption)
                    .foregroundStyle(AppTheme.Colors.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardStyle()

            VStack(spacing: AppTheme.Spacing.sm) {
                if let kwh = invoice.energyKwh {
                    lineRow("Energy delivered", String(format: "%.2f kWh", kwh))
                }
                if let net = invoice.amountNet {
                    lineRow("Subtotal", Money.format(net, currency: currency))
                }
                if let tax = invoice.amountTax {
                    let rate = invoice.taxRateBp.map { " (\(String(format: "%.1f", Double($0) / 100))%)" } ?? ""
                    lineRow("VAT\(rate)", Money.format(tax, currency: currency))
                }
                Divider()
                if let gross = invoice.amountGross {
                    lineRow("Total", Money.format(gross, currency: currency), emphasized: true)
                }
            }
            .cardStyle()

            if let urlString = invoice.hostedInvoiceUrl ?? invoice.invoicePdfUrl, let url = URL(string: urlString) {
                Link(destination: url) {
                    Label("View hosted receipt", systemImage: "arrow.up.right.square")
                }
                .buttonStyle(PrimaryButtonStyle())
            }

            NavigationLink {
                SessionProofView(intentId: intentId, apiClient: apiClient)
            } label: {
                Label("How this was calculated", systemImage: "list.bullet.rectangle")
            }
            .buttonStyle(.bordered)

            Spacer()
        }
    }

    private func lineRow(_ label: String, _ value: String, emphasized: Bool = false) -> some View {
        HStack {
            Text(label).font(emphasized ? AppTheme.Typography.headline : AppTheme.Typography.body)
            Spacer()
            Text(value).font(emphasized ? AppTheme.Typography.headline : AppTheme.Typography.monoNumeric)
        }
    }
}
