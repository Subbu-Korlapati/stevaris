import Foundation
#if canImport(StripePaymentSheet)
import StripePaymentSheet
#endif

/// Thin wrapper around the Stripe iOS SDK's PaymentSheet -- card entry and
/// card authentication only. Apple Pay is `ApplePayService.swift`
/// (`STPApplePayContext` / PassKit), not a row inside this sheet.
///
/// PaymentSheet's own Apple Pay button is shown only when
/// `StripeAPI.deviceSupportsApplePay()` is true. In stripe-ios 26 that
/// calls `canMakePayments(usingNetworks:)`, which is false until the device
/// already has a Visa, Mastercard, Amex, Discover, or Maestro card in
/// Wallet. App Review's phones often have no such card, so the button never
/// appeared even though this binary links PassKit. Do not set
/// `configuration.applePay` here; that puts Apple Pay back behind that check.
///
/// No card data ever passes through app code. PaymentSheet collects it
/// against the `client_secret` from `POST /v1/sessions/authorize` (saved-card
/// authentication) or `POST /v1/methods/setup-intent` (add/replace card).
@MainActor
public protocol PaymentSheetProviding {
    func configure(publishableKey: String)
    #if canImport(StripePaymentSheet)
    func makePaymentSheet(clientSecret: String, merchantDisplayName: String) -> PaymentSheet
    func makeSetupPaymentSheet(clientSecret: String, merchantDisplayName: String) -> PaymentSheet
    #endif
}

/// `@MainActor` -- constructs `PaymentSheet`, a presentable UI object, and
/// is only ever called from SwiftUI view code that's itself on the main
/// actor. Explicit rather than relying on inference so this stays correct
/// regardless of the project's default-actor-isolation build setting.
/// (The protocol above is `@MainActor` too, for the same reason -- a
/// nonisolated protocol requirement can't be satisfied by a MainActor
/// conforming method.)
@MainActor
public final class StripeService: PaymentSheetProviding {
    public static let shared = StripeService()

    private init() {}

    public func configure(publishableKey: String) {
        #if canImport(StripePaymentSheet)
        StripeAPI.defaultPublishableKey = publishableKey
        #endif
    }

    #if canImport(StripePaymentSheet)
    public func makePaymentSheet(clientSecret: String, merchantDisplayName: String = "Stevaris") -> PaymentSheet {
        var configuration = PaymentSheet.Configuration()
        configuration.merchantDisplayName = merchantDisplayName
        // Manual capture (this platform holds, then captures at session end
        // -- see app/adapters/stripe_adapter.py's PaymentProvider contract),
        // so PaymentSheet only needs to CONFIRM the PaymentIntent Stripe
        // already created server-side; it must not also try to save/reuse a
        // method in a way that assumes automatic capture.
        // Apple Pay is intentionally not configured on this sheet. See the
        // type comment above and ApplePayService.
        return PaymentSheet(paymentIntentClientSecret: clientSecret, configuration: configuration)
    }

    /// Wallet card add/replace (`WalletView`'s "Add card"/"Replace" actions)
    /// use a SetupIntent, not a PaymentIntent -- there's no charge to
    /// collect right now, just a card to tokenize and attach to the
    /// customer for later off-session use. Apple Pay card setup is the
    /// separate PassKit button on Wallet, not this sheet.
    public func makeSetupPaymentSheet(clientSecret: String, merchantDisplayName: String = "Stevaris") -> PaymentSheet {
        var configuration = PaymentSheet.Configuration()
        configuration.merchantDisplayName = merchantDisplayName
        return PaymentSheet(setupIntentClientSecret: clientSecret, configuration: configuration)
    }

    /// `PaymentSheetResult.completed` alone doesn't carry the resulting
    /// PaymentMethod id, so once the SetupIntent above has been confirmed
    /// this reads it back directly from Stripe against the same client
    /// secret -- a public, non-sensitive lookup (no card data involved).
    /// payment-api's `POST /v1/methods` / `.../replace`
    /// (`payment_methods_service.save_payment_method`/`replace_method`)
    /// need exactly this `pm_...` token, not the SetupIntent id.
    public func paymentMethodID(fromSetupIntentClientSecret clientSecret: String) async throws -> String {
        try await withCheckedThrowingContinuation { continuation in
            STPAPIClient.shared.retrieveSetupIntent(withClientSecret: clientSecret) { setupIntent, error in
                if let paymentMethodID = setupIntent?.paymentMethodID {
                    continuation.resume(returning: paymentMethodID)
                } else {
                    continuation.resume(throwing: error ?? APIError.invalidResponse)
                }
            }
        }
    }
    #endif
}
