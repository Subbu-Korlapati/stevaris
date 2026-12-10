import Combine
import SwiftUI
#if canImport(StripePaymentSheet)
import StripePaymentSheet
#endif

/// Which card action a confirmed SetupIntent should complete as, once the
/// PaymentSheet handed back control -- `WalletView` presents one shared
/// sheet for both "Add card" and "Replace" so there's a single PaymentSheet
/// call site, but the two need different backend follow-ups
/// (`POST /v1/methods` vs. `POST /v1/methods/{id}/replace`).
enum PendingCardFlow: Identifiable {
    case add(clientSecret: String)
    case replace(clientSecret: String, oldMethod: PaymentMethodDTO)

    var id: String {
        switch self {
        case .add(let secret): return "add:\(secret)"
        case .replace(let secret, let old): return "replace:\(secret):\(old.id)"
        }
    }

    var clientSecret: String {
        switch self {
        case .add(let secret), .replace(let secret, _): return secret
        }
    }
}

@MainActor
final class WalletViewModel: ObservableObject {
    @Published var methods: [PaymentMethodDTO] = []
    /// Starts true so the first frame is the loading row. Flipping this
    /// after the list has already drawn "No saved cards" is a one-row
    /// replacement, which crashes the list (see `savedCardRows`).
    @Published var isLoading = true
    @Published var errorMessage: String?
    /// Local-only routing hint for `EstimateView`'s "Pay & charge" --
    /// mirrors `PaymentPreferenceStore` so this screen and the checkout
    /// screen never read it out of sync mid-session.
    @Published var preferWallet: Bool = PaymentPreferenceStore.shared.preferWallet
    /// Non-nil while the "Add card"/"Replace" PaymentSheet is (about to be)
    /// presented -- see `PendingCardFlow` and `WalletView`'s
    /// `.paymentSheet` modifier.
    @Published var pendingCardFlow: PendingCardFlow?
    @Published var isPreparingCardSheet = false
    @Published var isPresentingApplePay = false

    private let apiClient: APIClient
    private var applePayPresenter: ApplePayPresenter?
    private var pendingSetupClientSecret: String?

    init(apiClient: APIClient) {
        self.apiClient = apiClient
    }

    /// Creates a fresh SetupIntent and stages the "Add card" flow --
    /// `WalletView` reacts to `pendingCardFlow` becoming non-nil by
    /// presenting the PaymentSheet.
    func startAddCard() async {
        guard applePayPresenter == nil else { return }
        errorMessage = nil
        isPreparingCardSheet = true
        defer { isPreparingCardSheet = false }
        do {
            let intent = try await apiClient.createSetupIntent()
            pendingCardFlow = .add(clientSecret: intent.clientSecret)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Same as `startAddCard`, but for swapping out an existing card (e.g.
    /// expired/reissued) via `POST /v1/methods/{id}/replace` instead of a
    /// plain add.
    func startReplace(_ method: PaymentMethodDTO) async {
        guard applePayPresenter == nil else { return }
        errorMessage = nil
        isPreparingCardSheet = true
        defer { isPreparingCardSheet = false }
        do {
            let intent = try await apiClient.createSetupIntent()
            pendingCardFlow = .replace(clientSecret: intent.clientSecret, oldMethod: method)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    #if canImport(StripePaymentSheet)
    /// Called once the PaymentSheet staged by `startAddCard`/`startReplace`
    /// resolves. Cancellation is silent (matches the Apple/Google
    /// sign-in buttons' treatment of a dismissed sheet); an actual failure
    /// surfaces via `errorMessage`.
    func handleCardSheetResult(_ result: PaymentSheetResult, flow: PendingCardFlow) async {
        switch result {
        case .canceled:
            return
        case .failed(let error):
            errorMessage = error.localizedDescription
            HapticManager.shared.error()
        case .completed:
            do {
                let paymentMethodId = try await StripeService.shared.paymentMethodID(
                    fromSetupIntentClientSecret: flow.clientSecret
                )
                switch flow {
                case .add:
                    // First card ever saved always becomes the default --
                    // there is otherwise no way to charge it.
                    _ = try await apiClient.savePaymentMethod(
                        paymentMethodId: paymentMethodId, setDefault: methods.isEmpty
                    )
                case .replace(_, let oldMethod):
                    _ = try await apiClient.replacePaymentMethod(
                        id: oldMethod.id, newPaymentMethodId: paymentMethodId
                    )
                }
                await load()
                HapticManager.shared.success()
            } catch {
                errorMessage = error.localizedDescription
                HapticManager.shared.error()
            }
        }
    }
    #endif

    func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            methods = try await apiClient.paymentMethods()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func delete(_ method: PaymentMethodDTO) async {
        do {
            try await apiClient.deletePaymentMethod(id: method.id)
            methods.removeAll { $0.id == method.id }
            HapticManager.shared.tap()
        } catch {
            errorMessage = error.localizedDescription
            HapticManager.shared.error()
        }
    }

    /// Wires up `POST /v1/methods/{id}/default` (`PaymentAPI.swift`'s
    /// `setDefaultPaymentMethod`, previously called from nowhere in the UI --
    /// the only way to change a saved card's default used to be deleting
    /// every OTHER card). Also flips the local wallet preference back to
    /// "saved card" -- picking a specific card as default is an unambiguous
    /// signal the driver wants THIS card charged next, not Apple Pay.
    func setDefault(_ method: PaymentMethodDTO) async {
        guard !method.isDefault else { return }
        do {
            _ = try await apiClient.setDefaultPaymentMethod(id: method.id)
            // Re-fetch rather than hand-patch every row's `isDefault` locally --
            // the backend is the only source of truth for which ONE card ends
            // up flagged default, and this list is small/infrequently changed,
            // so the extra round trip is not worth the risk of the two ever
            // drifting apart.
            await load()
            setPreferWallet(false)
            HapticManager.shared.success()
        } catch {
            errorMessage = error.localizedDescription
            HapticManager.shared.error()
        }
    }

    func setPreferWallet(_ prefer: Bool) {
        preferWallet = prefer
        PaymentPreferenceStore.shared.preferWallet = prefer
    }

    /// Opens the system Apple Pay sheet to save a card. No charging hold is
    /// created. The sheet is presented before `POST /v1/methods/setup-intent`,
    /// which runs only after the driver authorizes. Cancel is silent, same
    /// as dismissing the add-card PaymentSheet.
    func beginApplePaySetup() {
        guard applePayPresenter == nil, pendingCardFlow == nil, !isPreparingCardSheet else { return }
        errorMessage = nil
        let presenter = ApplePayPresenter(
            clientSecretProvider: { [weak self] in
                guard let self else { throw ApplePayError.unavailable }
                let intent = try await self.apiClient.createSetupIntent()
                self.pendingSetupClientSecret = intent.clientSecret
                return intent.clientSecret
            },
            onFinish: { [weak self] result in
                guard let self else { return }
                let secret = self.pendingSetupClientSecret
                self.pendingSetupClientSecret = nil
                self.applePayPresenter = nil
                self.isPresentingApplePay = false
                switch result {
                case .success:
                    guard let secret, !secret.isEmpty else {
                        self.errorMessage = ApplePayError.missingClientSecret.localizedDescription
                        HapticManager.shared.error()
                        return
                    }
                    Task { await self.saveApplePayMethod(clientSecret: secret) }
                case .failure(let error as ApplePayError) where error == .canceled:
                    break
                case .failure(let error):
                    self.errorMessage = error.localizedDescription
                    HapticManager.shared.error()
                }
            }
        )
        guard presenter.present(currencyCode: "EUR", summaryItems: ApplePaySupport.cardSetupSummary()) else {
            errorMessage = ApplePayError.unavailable.localizedDescription
            return
        }
        applePayPresenter = presenter
        isPresentingApplePay = true
    }

    private func saveApplePayMethod(clientSecret: String) async {
        do {
            let paymentMethodId = try await StripeService.shared.paymentMethodID(
                fromSetupIntentClientSecret: clientSecret
            )
            _ = try await apiClient.savePaymentMethod(
                paymentMethodId: paymentMethodId, setDefault: methods.isEmpty
            )
            await load()
            HapticManager.shared.success()
        } catch {
            errorMessage = error.localizedDescription
            HapticManager.shared.error()
        }
    }
}

/// Payment method management (`GET/POST/DELETE /v1/methods`,
/// `POST /v1/methods/{id}/default`, `POST /v1/methods/{id}/replace`) plus
/// the wallet-vs-saved-card preference that `EstimateView`'s checkout reads
/// (`prefer_wallet` on `POST /v1/sessions/authorize`). Adding/replacing a
/// card presents Stripe's PaymentSheet against a fresh SetupIntent
/// (`POST /v1/methods/setup-intent`) -- see `WalletViewModel.startAddCard`/
/// `startReplace` and `PendingCardFlow`.
private enum SavedCardRow: Identifiable {
    case loading
    case empty
    case method(PaymentMethodDTO)

    var id: String {
        switch self {
        case .loading: return "loading"
        case .empty: return "empty"
        case .method(let method): return "method:\(method.id)"
        }
    }
}

struct WalletView: View {
    @StateObject private var viewModel: WalletViewModel

    init(apiClient: APIClient? = nil) {
        _viewModel = StateObject(wrappedValue: WalletViewModel(apiClient: apiClient ?? APIClient()))
    }

    var body: some View {
        List {
            if let error = viewModel.errorMessage {
                Section {
                    Text(error).foregroundStyle(AppTheme.Colors.danger)
                }
            }

            if isApplePayAvailable {
                applePaySection
            }

            preferredMethodSection

            Section {
                // One ForEach with stable ids. An if/else that swaps
                // ProgressView, "No saved cards", and the card rows is a
                // single section item either way, but SwiftUI emits only
                // the deletion. UICollectionView then crashes: section still
                // has 1 item, update deleted 1.
                ForEach(savedCardRows) { row in
                    switch row {
                    case .loading:
                        ProgressView()
                    case .empty:
                        Text("No saved cards")
                            .foregroundStyle(AppTheme.Colors.textSecondary)
                    case .method(let method):
                        methodRow(method)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    Task { await viewModel.delete(method) }
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                    }
                }
            } header: {
                Text("Saved cards")
            }

            Section {
                Button {
                    Task { await viewModel.startAddCard() }
                } label: {
                    if viewModel.isPreparingCardSheet {
                        ProgressView()
                    } else {
                        Label("Add a card", systemImage: "plus.circle.fill")
                    }
                }
                .disabled(viewModel.isPreparingCardSheet || viewModel.isPresentingApplePay)
            }
        }
        .navigationTitle("Wallet")
        .refreshable { await viewModel.load() }
        .task { await viewModel.load() }
        #if canImport(StripePaymentSheet)
        .sheet(item: $viewModel.pendingCardFlow) { flow in
            CardSetupPaymentSheetHost(flow: flow) { result in
                Task { @MainActor in
                    viewModel.pendingCardFlow = nil
                    await viewModel.handleCardSheetResult(result, flow: flow)
                }
            }
        }
        #endif
    }

    /// Rows for the Saved cards section. Loading and empty are their own
    /// ids, so replacing one with the other is a delete plus an insert.
    private var savedCardRows: [SavedCardRow] {
        if viewModel.isLoading && viewModel.methods.isEmpty {
            return [.loading]
        }
        if viewModel.methods.isEmpty {
            return [.empty]
        }
        return viewModel.methods.map { .method($0) }
    }

    /// The system Apple Pay button. Visible with or without a saved card,
    /// and not covered by the old full-screen "No saved cards" overlay.
    /// Tapping it presents PassKit. It does not start a charging session.
    private var applePaySection: some View {
        Section {
            ApplePayButton(type: .plain, isEnabled: !viewModel.isPresentingApplePay) {
                viewModel.beginApplePaySetup()
            }
            .frame(maxWidth: .infinity)
            .frame(height: 44)
        } header: {
            Text("Apple Pay")
        } footer: {
            Text("Opens Apple Pay to save a card. No charging hold is placed here. To pay for a session, use the Apple Pay button on the charger screen.")
        }
    }

    /// "Which payment method should Stripe try first the next time I start
    /// a session." Apple Pay is offered when the device can present the
    /// system sheet (`ApplePaySupport.canOffer`), including with an empty
    /// Wallet. A Simulator, where that check is false, does not show it.
    @ViewBuilder
    private var preferredMethodSection: some View {
        Section {
            Picker("Preferred payment method", selection: Binding(
                get: { isApplePayAvailable && viewModel.preferWallet },
                set: { newValue in
                    HapticManager.shared.select()
                    viewModel.setPreferWallet(newValue)
                }
            )) {
                Text("Saved card").tag(false)
                if isApplePayAvailable {
                    Text("Apple Pay").tag(true)
                }
            }
            .pickerStyle(.segmented)
        } header: {
            Text("Preferred payment method")
        } footer: {
            Text(preferredMethodFooter)
        }
    }

    private func methodRow(_ method: PaymentMethodDTO) -> some View {
        HStack {
            Image(systemName: "creditcard.fill")
            VStack(alignment: .leading) {
                Text("\((method.brand ?? "Card").capitalized) •••• \(method.last4 ?? "")")
                if let month = method.expMonth, let year = method.expYear {
                    // NOTE: don't interpolate raw Ints straight into `Text(...)` --
                    // SwiftUI's Text string interpolation runs numeric values
                    // through the current locale's NumberFormatter (grouping
                    // enabled by default), so a year like 2029 renders as
                    // "2,029". Format to plain, non-grouped strings first, as
                    // the standard card convention MM/YY (e.g. "03/29").
                    Text("Expires \(Self.expiryString(month: month, year: year))")
                        .font(AppTheme.Typography.caption)
                        .foregroundStyle(AppTheme.Colors.textSecondary)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: AppTheme.Spacing.xs) {
                if method.isDefault {
                    Text("Default").font(AppTheme.Typography.caption)
                        .foregroundStyle(AppTheme.Colors.brandPrimary)
                } else {
                    Button("Set as default") {
                        Task { await viewModel.setDefault(method) }
                    }
                    .font(AppTheme.Typography.caption)
                    .buttonStyle(.borderless)
                }
                Button("Replace") {
                    Task { await viewModel.startReplace(method) }
                }
                .font(AppTheme.Typography.caption)
                .buttonStyle(.borderless)
                .disabled(viewModel.isPreparingCardSheet || viewModel.isPresentingApplePay)
            }
        }
    }

    private var isApplePayAvailable: Bool {
        ApplePaySupport.canOffer
    }

    private var preferredMethodFooter: String {
        guard isApplePayAvailable else {
            return "Sessions are charged to your default saved card, with no extra confirmation step."
        }
        return viewModel.preferWallet
            ? "The charger screen lists Apple Pay first. Saved card is still there."
            : "The charger screen lists your saved card first. Apple Pay is still on that screen."
    }

    /// Plain, non-locale-grouped "MM/YY" (e.g. "03/29") -- the standard card
    /// display convention, and the actual fix for the "2,029" bug: builds
    /// the string with plain zero-padding via *regular* String interpolation
    /// (which never applies locale/grouping formatting -- only `Text`'s own
    /// custom numeric interpolation does that) instead of ever handing
    /// `month`/`year` straight to `Text`.
    private static func expiryString(month: Int, year: Int) -> String {
        let mm = month < 10 ? "0\(month)" : "\(month)"
        let yy = year % 100
        let yyStr = yy < 10 ? "0\(yy)" : "\(yy)"
        return "\(mm)/\(yyStr)"
    }
}

#if canImport(StripePaymentSheet)
/// Single-shot PaymentSheet host for one `PendingCardFlow` (add or replace).
/// `WalletView` presents a fresh instance of this per flow via
/// `.sheet(item:)`, so the `PaymentSheet` object is constructed exactly
/// once per attempt and this whole view is torn down afterwards --
/// mirroring `EstimateView.swift`'s `PaymentSheetPresenter` exactly.
///
/// An earlier version of this instead attached ONE long-lived
/// `.paymentSheet` modifier directly to `WalletView` and recomputed the
/// `PaymentSheet` value reactively from `WalletViewModel.pendingCardFlow`.
/// Because that modifier's `isPresented` binding stayed live across the
/// whole screen's lifetime, any unrelated re-render of `WalletView` (e.g.
/// `load()` refreshing the list after a completed flow) handed the
/// modifier a brand-new `PaymentSheet` instance while presentation state
/// was still settling, which made Stripe's SDK dismiss and immediately
/// re-present the sheet in a loop (visible in device logs as repeated
/// `mc_dismiss` -> `mc_load_started` cycles with no corresponding tap).
/// Scoping the `PaymentSheet` to a value that's fully destroyed between
/// flows removes that failure mode entirely.
private struct CardSetupPaymentSheetHost: View {
    let flow: PendingCardFlow
    let onCompletion: (PaymentSheetResult) -> Void
    @State private var isPresented = false

    var body: some View {
        // No visible content of our own -- purely a vehicle for
        // `.paymentSheet`, same as EstimateView's PaymentConfirmationView.
        ProgressView()
            .paymentSheet(
                isPresented: $isPresented,
                paymentSheet: StripeService.shared.makeSetupPaymentSheet(clientSecret: flow.clientSecret),
                onCompletion: onCompletion
            )
            .onAppear { isPresented = true }
    }
}
#endif
