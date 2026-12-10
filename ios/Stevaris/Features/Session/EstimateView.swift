import SwiftUI
#if canImport(StripePaymentSheet)
import StripePaymentSheet
#endif

/// Pre-charge review screen: quote -> "Pay & charge". `ios-session-flow`
/// adds the kWh slider/vehicle-aware default and the full PaymentSheet
/// presentation; this scaffold calls the real `/v1/estimate` +
/// `/v1/sessions/authorize` endpoints and hands off to `ActiveSessionView`.
struct EstimateView: View {
    @StateObject private var viewModel: SessionViewModel
    @State private var estKwh: Double = 20
    /// Seeded from `WalletView`'s persisted preference (`PaymentPreferenceStore`)
    /// so a choice made there is already selected here without asking again --
    /// still changeable per-session via `paymentMethodPicker` below.
    @State private var preferWallet: Bool = PaymentPreferenceStore.shared.preferWallet

    init(chargePointIdentifier: String, connectorId: Int?, apiClient: APIClient? = nil) {
        _viewModel = StateObject(wrappedValue: SessionViewModel(
            chargePointIdentifier: chargePointIdentifier, connectorId: connectorId,
            apiClient: apiClient ?? APIClient()
        ))
    }

    var body: some View {
        VStack(spacing: AppTheme.Spacing.lg) {
            switch viewModel.phase {
            case .estimating:
                // `.estimating` is also the placeholder while re-attaching to
                // a session that is already running. That must not say
                // "Getting a quote…" — that copy is the Pay & charge screen.
                ProgressView(viewModel.isAttachingToExistingSession ? "Reconnecting…" : "Getting a quote…")
            case .reviewing(let estimate):
                reviewContent(estimate)
            case .authorizing:
                ProgressView("Placing hold…")
            case .requiresPaymentConfirmation(let clientSecret, let intentId):
                PaymentConfirmationView(clientSecret: clientSecret, intentId: intentId, viewModel: viewModel)
            case .active(let status), .stopping(let status), .finished(let status):
                ActiveSessionView(status: status, viewModel: viewModel)
            case .failed(let message):
                VStack(spacing: AppTheme.Spacing.md) {
                    Text(message).foregroundStyle(AppTheme.Colors.danger)
                    Button("Try again") { Task { await viewModel.retry(estKwh: estKwh) } }
                }
            }
        }
        .padding(AppTheme.Spacing.lg)
        .navigationTitle(viewModel.screenTitle)
        // `.task` is restarted every time this view leaves and comes back
        // (other tabs, Notification Center). `handleAppearance` keeps the
        // quote or the live session instead of always calling `loadEstimate`,
        // which used to paint Pay & charge over an in-progress charge until
        // the next poll tick.
        .task { await viewModel.handleAppearance(estKwh: estKwh) }
        .onChangeCompat(of: estKwh) { newValue in
            viewModel.scheduleEstimateRefresh(estKwh: newValue)
        }
        .onChangeCompat(of: viewModel.phase) { newPhase in
            if case .failed = newPhase { HapticManager.shared.error() }
        }
    }

    @ViewBuilder
    private func reviewContent(_ estimate: EstimateResponse) -> some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.md) {
            VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
                Text("Estimated hold").font(AppTheme.Typography.headline)
                Text(estimate.recommendedHoldDisplay)
                    .font(AppTheme.Typography.monoNumeric)
                Text(estimate.pricePerKwhDisplay + "/kWh")
                    .font(AppTheme.Typography.caption)
                    .foregroundStyle(AppTheme.Colors.textSecondary)
                if estimate.isPeak {
                    Text("Peak pricing applies").font(AppTheme.Typography.caption)
                        .foregroundStyle(AppTheme.Colors.warning)
                }
                if !quoteMatches(estimate) {
                    Text("Updating hold for \(Int(estKwh)) kWh…")
                        .font(AppTheme.Typography.caption)
                        .foregroundStyle(AppTheme.Colors.textSecondary)
                }
            }
            .cardStyle()

            Slider(value: $estKwh, in: 5...100, step: 5) {
                Text("Estimated kWh")
            }
            Text("\(Int(estKwh)) kWh estimated")
                .font(AppTheme.Typography.caption)

            if isApplePayAvailable {
                paymentMethodPicker
            }

            Spacer()

            if isApplePayAvailable && preferWallet {
                applePayControl(estimate)
            }
            Button("Pay & charge") {
                HapticManager.shared.tap()
                Task { await viewModel.authorize(estKwh: estKwh, preferWallet: false) }
            }
            .buttonStyle(PrimaryButtonStyle())
            if isApplePayAvailable && !preferWallet {
                applePayControl(estimate)
            }
        }
    }

    /// The system Apple Pay button stays on this screen whether or not
    /// "Apple Pay" is the selected segment. Hiding it behind the segment,
    /// and behind `StripeAPI.deviceSupportsApplePay()`, is what App Review
    /// could not find. Saved card stays "Pay & charge" and does not send
    /// `prefer_wallet`.
    @ViewBuilder
    private func applePayControl(_ estimate: EstimateResponse) -> some View {
        if quoteMatches(estimate) {
            ApplePayButton(type: .inStore) {
                HapticManager.shared.tap()
                viewModel.beginApplePay(estimate: estimate)
            }
            .frame(maxWidth: .infinity)
            .frame(height: 48)
            Text("The hold is confirmed with Apple Pay. The final charge can be lower once charging ends.")
                .font(AppTheme.Typography.caption)
                .foregroundStyle(AppTheme.Colors.textSecondary)
        } else {
            ProgressView("Updating the hold…")
        }
    }

    /// Shown when the device can present Apple Pay, including when Wallet
    /// has no card yet (`ApplePaySupport.canOffer`). The segment chooses
    /// which action is listed first. It does not remove the other one.
    private var paymentMethodPicker: some View {
        VStack(alignment: .leading, spacing: AppTheme.Spacing.xs) {
            Text("Pay with").font(AppTheme.Typography.caption)
                .foregroundStyle(AppTheme.Colors.textSecondary)
            Picker("Pay with", selection: Binding(
                get: { preferWallet },
                set: { newValue in
                    HapticManager.shared.select()
                    preferWallet = newValue
                }
            )) {
                Text("Saved card").tag(false)
                Text("Apple Pay").tag(true)
            }
            .pickerStyle(.segmented)
        }
    }

    private var isApplePayAvailable: Bool {
        ApplePaySupport.canOffer
    }

    private func quoteMatches(_ estimate: EstimateResponse) -> Bool {
        ApplePaySupport.quoteMatches(estimatedKwh: estimate.estimatedKwh, selectedKwh: estKwh)
    }
}

/// Card authentication (3DS / SCA) for a saved-card hold that Stripe could
/// not confirm off-session. Apple Pay does not come through here; that
/// sheet is `SessionViewModel.beginApplePay`. The session itself starts
/// asynchronously off the resulting webhook (see
/// `authorization_service.complete_pending_authorization`), so `.completed`
/// just hands off to `SessionViewModel.paymentConfirmed`'s poll loop rather
/// than assuming the charger has started yet.
struct PaymentConfirmationView: View {
    let clientSecret: String
    let intentId: String
    let viewModel: SessionViewModel

    var body: some View {
        VStack(spacing: AppTheme.Spacing.md) {
            Text("Confirm payment").font(AppTheme.Typography.title)
            Text("A secure payment step is required to start this session.")
                .foregroundStyle(AppTheme.Colors.textSecondary)
            ProgressView()
        }
        .padding(AppTheme.Spacing.lg)
        #if canImport(StripePaymentSheet)
        .modifier(PaymentSheetPresenter(clientSecret: clientSecret, onCompletion: handle))
        #endif
    }

    #if canImport(StripePaymentSheet)
    // `onCompletion` isn't itself MainActor-isolated, but `SessionViewModel`
    // is (`@MainActor final class`) -- hop explicitly rather than relying on
    // the call site's inferred isolation.
    private func handle(_ result: PaymentSheetResult) {
        Task { @MainActor in
            switch result {
            case .completed:
                await viewModel.paymentConfirmed(intentId: intentId)
            case .canceled:
                viewModel.markFailed("Payment was canceled.")
            case .failed(let error):
                viewModel.markFailed(error.localizedDescription)
            }
        }
    }
    #endif
}

#if canImport(StripePaymentSheet)
/// Wraps the `.paymentSheet(isPresented:paymentSheet:onCompletion:)`
/// modifier so it auto-presents exactly once `onAppear`, without the caller
/// needing to juggle a `PaymentSheet?` optional through multiple view
/// updates.
private struct PaymentSheetPresenter: ViewModifier {
    let clientSecret: String
    let onCompletion: (PaymentSheetResult) -> Void
    @State private var isPresented = false

    func body(content: Content) -> some View {
        content
            .paymentSheet(
                isPresented: $isPresented,
                paymentSheet: StripeService.shared.makePaymentSheet(clientSecret: clientSecret),
                onCompletion: onCompletion
            )
            .onAppear { isPresented = true }
    }
}
#endif
