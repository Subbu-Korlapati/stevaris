import XCTest
@testable import Stevaris

/// Mirrors app/domain/charger_identity.py's PAYMENT_ID_PATTERN
/// (`^[A-Z][A-Z0-9]*_.+[PFC]$`) plus the QR-payload extraction ScanChargerView
/// relies on before ever calling the API.
final class ChargerIdentityTests: XCTestCase {
    func testLooksValidAcceptsRealExamples() {
        XCTAssertTrue(ChargerIdentity.looksValid("STV_761206344P"))
        XCTAssertTrue(ChargerIdentity.looksValid("STV_CP1P"))
        XCTAssertTrue(ChargerIdentity.looksValid("ABC123_stationF"))
    }

    func testLooksValidRejectsMalformedValues() {
        XCTAssertFalse(ChargerIdentity.looksValid(""))
        XCTAssertFalse(ChargerIdentity.looksValid("no-underscore-or-suffix"))
        XCTAssertFalse(ChargerIdentity.looksValid("abc_lowercaseprefix1P")) // must start [A-Z]
        XCTAssertFalse(ChargerIdentity.looksValid("STV_missing-suffix"))    // must end P/F/C
    }

    func testParseAcceptsABareIdentifier() {
        let parsed = ChargerIdentity.parse(scannedValue: "STV_CP1P")
        XCTAssertEqual(parsed?.chargePointIdentifier, "STV_CP1P")
        XCTAssertNil(parsed?.connectorId)
    }

    func testParseExtractsIdentifierAndConnectorFromAURL() {
        let parsed = ChargerIdentity.parse(scannedValue: "https://pay.stevaris.app/adhoc/STV_CP1P/1")
        XCTAssertEqual(parsed?.chargePointIdentifier, "STV_CP1P")
        XCTAssertEqual(parsed?.connectorId, 1)
    }

    func testParseExtractsIdentifierFromAURLWithNoConnectorSuffix() {
        let parsed = ChargerIdentity.parse(scannedValue: "https://pay.stevaris.app/stations/STV_CP1P")
        XCTAssertEqual(parsed?.chargePointIdentifier, "STV_CP1P")
        XCTAssertNil(parsed?.connectorId)
    }

    func testParseReturnsNilForGarbage() {
        XCTAssertNil(ChargerIdentity.parse(scannedValue: "not a charger code at all"))
        XCTAssertNil(ChargerIdentity.parse(scannedValue: "https://example.com/totally/unrelated"))
    }
}
