package com.stevaris.app.core.common

/**
 * Country dialing codes for the mobile OTP phone field
 * (`IdentityVerificationScreen`). The backend only accepts full E.164
 * (`^\+[1-9]\d{6,14}$`), but users type a country picker + national number
 * instead of memorizing/typing "+353" themselves. Ported 1:1 from
 * `Shared/CountryCode.swift` -- keep the catalog in sync if that list
 * changes.
 */
data class CountryCode(
    val name: String,
    val isoCode: String, // ISO 3166-1 alpha-2, e.g. "IE"
    val dialCode: String, // e.g. "+353"
) {
    /** Derives the flag emoji from the ISO code via Unicode regional
     * indicator symbols (no image assets needed). */
    val flag: String
        get() = isoCode.map { char -> Character.toChars(0x1F1E6 - 'A'.code + char.uppercaseChar().code) }
            .joinToString(separator = "") { String(it) }

    val displayLabel: String get() = "$flag $dialCode"

    companion object {
        /** EU markets first (matches the AWS SNS SMS production-access
         * request's target countries), then other common markets
         * alphabetically by name. */
        val all: List<CountryCode> = listOf(
            CountryCode("Ireland", "IE", "+353"),
            CountryCode("Germany", "DE", "+49"),
            CountryCode("France", "FR", "+33"),
            CountryCode("Spain", "ES", "+34"),
            CountryCode("Italy", "IT", "+39"),
            CountryCode("Netherlands", "NL", "+31"),
            CountryCode("Belgium", "BE", "+32"),
            CountryCode("Portugal", "PT", "+351"),
            CountryCode("Austria", "AT", "+43"),
            CountryCode("Sweden", "SE", "+46"),
            CountryCode("Denmark", "DK", "+45"),
            CountryCode("Finland", "FI", "+358"),
            CountryCode("Poland", "PL", "+48"),
            CountryCode("Luxembourg", "LU", "+352"),
            CountryCode("Greece", "GR", "+30"),
            CountryCode("Czech Republic", "CZ", "+420"),
            CountryCode("Romania", "RO", "+40"),
            CountryCode("Hungary", "HU", "+36"),
            CountryCode("Australia", "AU", "+61"),
            CountryCode("Canada", "CA", "+1"),
            CountryCode("India", "IN", "+91"),
            CountryCode("New Zealand", "NZ", "+64"),
            CountryCode("Norway", "NO", "+47"),
            CountryCode("Switzerland", "CH", "+41"),
            CountryCode("United Arab Emirates", "AE", "+971"),
            CountryCode("United Kingdom", "GB", "+44"),
            CountryCode("United States", "US", "+1"),
        )

        /** Matches `VAT_COUNTRY=IE` in the backend's `.env` -- Ireland is
         * this app's home market. */
        val default: CountryCode = all[0]
    }
}
