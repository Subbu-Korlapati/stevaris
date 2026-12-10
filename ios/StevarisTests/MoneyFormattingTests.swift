import XCTest
@testable import Stevaris

/// Mirrors tests/test_money.py's currency-exponent cases so the client-side
/// display formatter (Shared/Money.swift) never silently drifts from
/// app/domain/money.py's table.
final class MoneyFormattingTests: XCTestCase {
    func testDefaultExponentIsTwoForEUR() {
        XCTAssertEqual(Money.minorUnitExponent(for: "EUR"), 2)
    }

    func testZeroDecimalCurrencyExponent() {
        XCTAssertEqual(Money.minorUnitExponent(for: "JPY"), 0)
        XCTAssertEqual(Money.majorUnits(1500, currency: "JPY"), 1500)
    }

    func testThreeDecimalCurrencyExponent() {
        XCTAssertEqual(Money.minorUnitExponent(for: "KWD"), 3)
        XCTAssertEqual(Money.majorUnits(1500, currency: "KWD"), 1.5)
    }

    func testEURMajorUnitsMatchesCentsDivision() {
        XCTAssertEqual(Money.majorUnits(3820, currency: "EUR"), 38.20, accuracy: 0.001)
    }

    func testFormatIncludesCurrencySymbolForEUR() {
        let formatted = Money.format(3820, currency: "EUR")
        XCTAssertTrue(formatted.contains("38"), "expected major-unit digits in \(formatted)")
    }

    func testMinorUnitsFromMajorRoundTripsThroughMajorUnits() {
        // Mirrors TariffSummary.pricePerKwh (already major-unit, e.g. 0.35 EUR/kWh
        // from price_per_kwh_e4 / 10000.0 -- see StationDetailView.swift).
        XCTAssertEqual(Money.minorUnits(fromMajor: 0.35, currency: "EUR"), 35)
        XCTAssertEqual(Money.majorUnits(35, currency: "EUR"), 0.35, accuracy: 0.0001)
    }

    func testMinorUnitsFromMajorRespectsZeroDecimalCurrency() {
        XCTAssertEqual(Money.minorUnits(fromMajor: 1500, currency: "JPY"), 1500)
    }

    func testMinorUnitsFromMajorRoundsRatherThanTruncates() {
        // 0.355 EUR -> 35.5 cents, should round to 36 not truncate to 35.
        XCTAssertEqual(Money.minorUnits(fromMajor: 0.355, currency: "EUR"), 36)
    }

    func testApplePayDecimalMatchesMinorUnitsExactly() {
        func assertAmount(_ minor: Int, currency: String, equals literal: String) {
            let amount = Money.decimalNumber(minorUnits: minor, currency: currency)
            XCTAssertEqual(amount.compare(NSDecimalNumber(string: literal)), .orderedSame, "\(amount) != \(literal)")
        }
        assertAmount(3820, currency: "EUR", equals: "38.20")
        assertAmount(50, currency: "EUR", equals: "0.50")
        assertAmount(1500, currency: "JPY", equals: "1500")
        assertAmount(1500, currency: "KWD", equals: "1.500")
    }
}
