import XCTest
@testable import Stevaris

final class ConnectorCompatibilityTests: XCTestCase {
    func testNoVehicleConnectorTypeIsNeverMismatched() {
        XCTAssertFalse(ConnectorCompatibility.isMismatched(
            vehicleConnectorType: nil, stationConnectorTypes: ["CCS"]
        ))
    }

    func testEmptyStationConnectorsIsNeverMismatched() {
        XCTAssertFalse(ConnectorCompatibility.isMismatched(
            vehicleConnectorType: "Type2", stationConnectorTypes: []
        ))
    }

    func testMatchingConnectorTypeIsNotMismatched() {
        XCTAssertFalse(ConnectorCompatibility.isMismatched(
            vehicleConnectorType: "Type2", stationConnectorTypes: ["Type2", "CCS"]
        ))
    }

    func testMatchIsCaseInsensitive() {
        XCTAssertFalse(ConnectorCompatibility.isMismatched(
            vehicleConnectorType: "type2", stationConnectorTypes: ["Type2"]
        ))
    }

    func testNoOverlapIsMismatched() {
        XCTAssertTrue(ConnectorCompatibility.isMismatched(
            vehicleConnectorType: "Type1", stationConnectorTypes: ["Type2", "CCS"]
        ))
    }

    func testUnknownStationConnectorTypeCountsAsMismatchCandidate() {
        // A connector with a nil `type` can't be confirmed compatible --
        // treat it like any other non-matching entry.
        XCTAssertTrue(ConnectorCompatibility.isMismatched(
            vehicleConnectorType: "Type2", stationConnectorTypes: [nil]
        ))
    }
}
