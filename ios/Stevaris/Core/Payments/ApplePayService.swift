import PassKit
import StripeApplePay
import SwiftUI

/// Apple Pay for charging holds and for saving a card.
///
/// PassKit is the framework Apple named in the Guideline 2.1 review note.
/// It is how an iOS app presents the system Apple Pay sheet
/// (`PKPaymentAuthorizationController`). This app already linked it through
/// Stripe PaymentSheet and declared `com.apple.developer.in-app-payments`
/// for `merchant.com.stevaris.app`. Review still could not find Apple Pay,
/// because the only in-app check was `StripeAPI.deviceSupportsApplePay()`.
///
/// In stripe-ios 26.0.0 that method is
/// `PKPaymentAuthorizationController.canMakePayments(usingNetworks:)`.
/// It returns false until Wallet already contains a supported card
/// (Visa, Mastercard, Amex, Discover, or Maestro). PaymentSheet uses the
/// same check, so its Apple Pay button was hidden on a review device with
/// no card. `STPApplePayContext` does not: on iOS 15 and later it presents
/// whenever `canMakePayments()` is true, and the sheet itself offers to add
/// a card. That is the check used here.
///
/// Card entry stays on `StripeService` / PaymentSheet. This type never sees
/// a PAN or CVV; PassKit and Stripe exchange the payment token.
enum ApplePaySupport {
    /// Must match `Stevaris.entitlements` `com.apple.developer.in-app-payments`.
    static let merchantIdentifier = "merchant.\(AppConfig.bundleIdentifier)"
    /// Merchant country for the Apple Pay sheet, not the driver's country.
    static let merchantCountryCode = "IE"
    static let merchantDisplayName = "Stevaris"

    /// Hardware and account can present Apple Pay, including when Wallet
    /// has no card yet. This is not `StripeAPI.deviceSupportsApplePay()`.
    static var canOffer: Bool {
        PKPaymentAuthorizationController.canMakePayments()
    }

    /// The quote on screen has to be the quote for the kWh the driver
    /// selected. The Apple Pay sheet is filled with that quote's hold, and
    /// the later authorize call must use the same kWh or the PaymentIntent
    /// amount will not match the sheet.
    static func quoteMatches(estimatedKwh: Double, selectedKwh: Double) -> Bool {
        abs(estimatedKwh - selectedKwh) < 0.001
    }

    /// Two pending lines for the same server hold. The last line is the
    /// Apple Pay total and must be the merchant name. Pending, because
    /// settlement captures the metered amount, which can be lower than the
    /// hold. The number is still the hold, in minor units.
    static func chargingHoldSummary(minorUnits: Int, currency: String) -> [PKPaymentSummaryItem] {
        let amount = Money.decimalNumber(minorUnits: minorUnits, currency: currency)
        return [
            PKPaymentSummaryItem(label: "Estimated charging hold", amount: amount, type: .pending),
            PKPaymentSummaryItem(label: merchantDisplayName, amount: amount, type: .pending),
        ]
    }

    /// Wallet card setup. Not a charge. Stripe's own SetupIntent Apple Pay
    /// request uses a zero total for the same reason.
    static func cardSetupSummary() -> [PKPaymentSummaryItem] {
        [
            PKPaymentSummaryItem(label: merchantDisplayName, amount: .zero, type: .final),
        ]
    }
}

enum ApplePayError: LocalizedError, Equatable {
    case unavailable
    case amountMismatch
    case missingClientSecret
    case canceled

    var errorDescription: String? {
        switch self {
        case .unavailable:
            return "Apple Pay could not be opened on this device."
        case .amountMismatch:
            return "The charging hold changed before Apple Pay could confirm it. Please try again."
        case .missingClientSecret:
            return "Apple Pay could not be confirmed. Please try again."
        case .canceled:
            return "Payment was canceled."
        }
    }
}

/// Presents the system Apple Pay sheet from the button tap, before any
/// network call. Stripe's delegate asks for the PaymentIntent or SetupIntent
/// client secret only after the driver authorizes. Apple requires that
/// order: the sheet has to open from the gesture, not after an await.
///
/// One instance per presentation. Retain it until `onFinish` runs; the
/// PassKit controller also retains it for the life of the sheet.
@MainActor
final class ApplePayPresenter: NSObject, ApplePayContextDelegate {
    private var context: STPApplePayContext?
    private let clientSecretProvider: @MainActor () async throws -> String
    private let onFinish: @MainActor (Result<Void, Error>) -> Void

    init(
        clientSecretProvider: @escaping @MainActor () async throws -> String,
        onFinish: @escaping @MainActor (Result<Void, Error>) -> Void
    ) {
        self.clientSecretProvider = clientSecretProvider
        self.onFinish = onFinish
    }

    /// Returns false when PassKit refuses the request (Apple Pay turned off,
    /// parental controls, or an invalid merchant / amount). Callers show
    /// `ApplePayError.unavailable` in that case.
    @discardableResult
    func present(currencyCode: String, summaryItems: [PKPaymentSummaryItem]) -> Bool {
        guard ApplePaySupport.canOffer, !summaryItems.isEmpty else { return false }
        let request = StripeAPI.paymentRequest(
            withMerchantIdentifier: ApplePaySupport.merchantIdentifier,
            country: ApplePaySupport.merchantCountryCode,
            currency: currencyCode
        )
        request.paymentSummaryItems = summaryItems
        guard let context = STPApplePayContext(paymentRequest: request, delegate: self) else {
            return false
        }
        self.context = context
        context.presentApplePay()
        return true
    }

    func applePayContext(
        _ context: STPApplePayContext,
        didCreatePaymentMethod paymentMethod: StripeAPI.PaymentMethod,
        paymentInformation: PKPayment
    ) async throws -> String {
        try await clientSecretProvider()
    }

    func applePayContext(
        _ context: STPApplePayContext,
        didCompleteWith status: STPApplePayContext.PaymentStatus,
        error: Error?
    ) {
        switch status {
        case .success:
            onFinish(.success(()))
        case .userCancellation:
            onFinish(.failure(ApplePayError.canceled))
        case .error:
            onFinish(.failure(error ?? ApplePayError.unavailable))
        @unknown default:
            onFinish(.failure(error ?? ApplePayError.unavailable))
        }
    }
}

/// Official Apple Pay button. Apple's Human Interface Guidelines require
/// this control, not a text label, wherever Apple Pay is offered.
struct ApplePayButton: UIViewRepresentable {
    var type: PKPaymentButtonType = .plain
    var isEnabled: Bool = true
    var action: () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(action: action)
    }

    func makeUIView(context: Context) -> PKPaymentButton {
        let button = PKPaymentButton(paymentButtonType: type, paymentButtonStyle: .automatic)
        button.addTarget(context.coordinator, action: #selector(Coordinator.tapped), for: .touchUpInside)
        return button
    }

    func updateUIView(_ button: PKPaymentButton, context: Context) {
        button.isEnabled = isEnabled
        context.coordinator.action = action
    }

    @MainActor
    final class Coordinator: NSObject {
        var action: () -> Void
        init(action: @escaping () -> Void) { self.action = action }
        /// Synchronous on purpose. Apple Pay has to be presented inside the
        /// tap, not on a later turn of the run loop.
        @objc func tapped() { action() }
    }
}
