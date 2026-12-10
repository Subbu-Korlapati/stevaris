import Foundation

/// Persists the driver's PREFERRED payment method choice -- wallet (Apple
/// Pay) vs their saved default card -- across app launches, so a choice
/// made once in `WalletView` sticks for every future session without
/// re-asking on `EstimateView` each time.
///
/// `UserDefaults`-backed, not Keychain, and not a backend field: this is a
/// pure client-side UX convenience for "which button should already be
/// selected", never money-sensitive state -- the actual charge always goes
/// through `POST /v1/sessions/authorize`'s `prefer_wallet` flag (resolved
/// server-side against the caller's real saved cards/Stripe customer), so a
/// stale/cleared local default here can never cause an unintended charge.
///
/// `nonisolated` -- see `KeychainStore`/`ActiveSessionStore`'s doc comments
/// for why plain, non-UI singletons must not inherit MainActor isolation.
nonisolated public final class PaymentPreferenceStore {
    public static let shared = PaymentPreferenceStore()

    private let key = "stevaris.prefer_wallet_payment"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// `false` (prefer the saved default card) until the driver explicitly
    /// opts into Apple Pay. A device that cannot present Apple Pay ignores
    /// a stored `true` at checkout (`EstimateView` only sends `prefer_wallet`
    /// from the Apple Pay button).
    public var preferWallet: Bool {
        get { defaults.bool(forKey: key) }
        set { defaults.set(newValue, forKey: key) }
    }
}
