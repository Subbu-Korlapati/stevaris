import Foundation

/// Client-side mirror of `app/domain/money.py`'s ISO-4217 minor-unit table.
///
/// The backend is the SOURCE OF TRUTH for money math (this app never
/// computes a charge amount itself -- every price/hold/total comes from an
/// API response already in minor units). This exists purely to FORMAT a
/// minor-units integer for display consistently with the backend's own
/// `money.format_amount`, without a network round-trip for every label, and
/// to stay correct for zero-decimal (JPY) / three-decimal (KWD) currencies
/// once a non-EUR market goes live (see app/domain/markets.py).
///
/// Keep this table's keys in sync with `_MINOR_UNIT_EXPONENTS` in
/// `app/domain/money.py` if that ever changes.
public enum Money {
    private static let zeroDecimalCurrencies: Set<String> = [
        "BIF", "CLP", "DJF", "GNF", "ISK", "JPY", "KMF", "KRW", "PYG",
        "RWF", "UGX", "VND", "VUV", "XAF", "XOF", "XPF",
    ]
    private static let threeDecimalCurrencies: Set<String> = [
        "BHD", "IQD", "JOD", "KWD", "LYD", "OMR", "TND",
    ]

    public static func minorUnitExponent(for currency: String) -> Int {
        let code = currency.uppercased()
        if zeroDecimalCurrencies.contains(code) { return 0 }
        if threeDecimalCurrencies.contains(code) { return 3 }
        return 2
    }

    /// e.g. `format(3820, currency: "EUR") == "€38.20"`,
    /// `format(1500, currency: "JPY") == "¥1,500"`.
    public static func format(_ minorUnits: Int, currency: String) -> String {
        let exponent = minorUnitExponent(for: currency)
        let divisor = pow(10.0, Double(exponent))
        let majorValue = Double(minorUnits) / divisor

        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currency.uppercased()
        formatter.minimumFractionDigits = exponent
        formatter.maximumFractionDigits = exponent
        return formatter.string(from: NSNumber(value: majorValue))
            ?? String(format: "%.\(exponent)f %@", majorValue, currency.uppercased())
    }

    public static func majorUnits(_ minorUnits: Int, currency: String) -> Double {
        Double(minorUnits) / pow(10.0, Double(minorUnitExponent(for: currency)))
    }

    /// Inverse of `majorUnits` -- for the rare display case where the API
    /// hands back an already-major-unit value (e.g. `TariffSummary.pricePerKwh`,
    /// see app/api/routes_discovery.py's `price_per_kwh_e4 / 10000.0`) that
    /// still needs to go through `format`'s minor-units signature. Rounds to
    /// the nearest minor unit rather than truncating.
    public static func minorUnits(fromMajor value: Double, currency: String) -> Int {
        Int((value * pow(10.0, Double(minorUnitExponent(for: currency)))).rounded())
    }

    /// Minor units as an `NSDecimalNumber` for PassKit summary items.
    ///
    /// Apple Pay's sheet total has to be the same number the server will
    /// authorize. Dividing a `Double` (or going through `majorUnits`) can
    /// turn 3820 cents into 38.199999, which Stripe then rejects as a
    /// mismatch against the PaymentIntent. This divides by an exact power
    /// of ten instead.
    public static func decimalNumber(minorUnits: Int, currency: String) -> NSDecimalNumber {
        let exponent = minorUnitExponent(for: currency)
        let minor = NSDecimalNumber(value: minorUnits)
        guard exponent > 0 else { return minor }
        let divisor = NSDecimalNumber(decimal: Decimal(sign: .plus, exponent: exponent, significand: 1))
        return minor.dividing(by: divisor)
    }
}
