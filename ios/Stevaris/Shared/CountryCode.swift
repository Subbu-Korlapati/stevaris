import Foundation

/// Country dialing codes for the mobile OTP phone field (`IdentityVerificationView`).
/// The backend only accepts full E.164 (`^\+[1-9]\d{6,14}$` -- see
/// `app/api/schemas.py::MobileOtpSendRequest`), but users type a country
/// picker + national number instead of memorizing/typing "+353" themselves.
///
/// List is deliberately curated (not exhaustive ITU coverage) -- EU markets
/// first since that's where AWS SNS production access was requested for
/// Stevaris (see AWS Support case notes), then other common markets
/// alphabetically. Add more here as the app expands to new countries.
public struct CountryCode: Identifiable, Equatable, Hashable {
    public let name: String
    public let isoCode: String   // ISO 3166-1 alpha-2, e.g. "IE"
    public let dialCode: String  // e.g. "+353"

    public var id: String { isoCode }

    /// Derives the flag emoji from the ISO code via Unicode regional
    /// indicator symbols (no image assets needed).
    public var flag: String {
        isoCode.unicodeScalars.reduce(into: "") { result, scalar in
            if let regionalIndicator = Unicode.Scalar(127397 + scalar.value) {
                result.unicodeScalars.append(regionalIndicator)
            }
        }
    }

    public var displayLabel: String { "\(flag) \(dialCode)" }

    // MARK: - Catalog

    /// EU markets first (matches the AWS SNS SMS production-access request's
    /// target countries), then other common markets alphabetically by name.
    public static let all: [CountryCode] = [
        CountryCode(name: "Ireland", isoCode: "IE", dialCode: "+353"),
        CountryCode(name: "Germany", isoCode: "DE", dialCode: "+49"),
        CountryCode(name: "France", isoCode: "FR", dialCode: "+33"),
        CountryCode(name: "Spain", isoCode: "ES", dialCode: "+34"),
        CountryCode(name: "Italy", isoCode: "IT", dialCode: "+39"),
        CountryCode(name: "Netherlands", isoCode: "NL", dialCode: "+31"),
        CountryCode(name: "Belgium", isoCode: "BE", dialCode: "+32"),
        CountryCode(name: "Portugal", isoCode: "PT", dialCode: "+351"),
        CountryCode(name: "Austria", isoCode: "AT", dialCode: "+43"),
        CountryCode(name: "Sweden", isoCode: "SE", dialCode: "+46"),
        CountryCode(name: "Denmark", isoCode: "DK", dialCode: "+45"),
        CountryCode(name: "Finland", isoCode: "FI", dialCode: "+358"),
        CountryCode(name: "Poland", isoCode: "PL", dialCode: "+48"),
        CountryCode(name: "Luxembourg", isoCode: "LU", dialCode: "+352"),
        CountryCode(name: "Greece", isoCode: "GR", dialCode: "+30"),
        CountryCode(name: "Czech Republic", isoCode: "CZ", dialCode: "+420"),
        CountryCode(name: "Romania", isoCode: "RO", dialCode: "+40"),
        CountryCode(name: "Hungary", isoCode: "HU", dialCode: "+36"),
        CountryCode(name: "Australia", isoCode: "AU", dialCode: "+61"),
        CountryCode(name: "Canada", isoCode: "CA", dialCode: "+1"),
        CountryCode(name: "India", isoCode: "IN", dialCode: "+91"),
        CountryCode(name: "New Zealand", isoCode: "NZ", dialCode: "+64"),
        CountryCode(name: "Norway", isoCode: "NO", dialCode: "+47"),
        CountryCode(name: "Switzerland", isoCode: "CH", dialCode: "+41"),
        CountryCode(name: "United Arab Emirates", isoCode: "AE", dialCode: "+971"),
        CountryCode(name: "United Kingdom", isoCode: "GB", dialCode: "+44"),
        CountryCode(name: "United States", isoCode: "US", dialCode: "+1"),
    ]

    /// Matches `VAT_COUNTRY=IE` in the backend's `.env` -- Ireland is this
    /// app's home market.
    public static let `default` = all[0]
}
