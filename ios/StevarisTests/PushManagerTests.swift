import XCTest
@testable import Stevaris

/// `PushManager` itself is `@MainActor` and talks to real UIKit/ActivityKit
/// APIs (`UIApplication`, `Activity<...>`) that don't run under `xctest` on
/// a simulator-less CI, so this only exercises the two PURE pieces: the
/// device-token hex encoding (`PushManager.hexString`) and the
/// `ChargingActivityAttributes.ContentState` Codable contract that
/// `app/services/push_service.py`'s `_update_live_activity` payloads must
/// keep matching (see that file's and `Shared/LiveActivityAttributes.swift`'s
/// doc comments).
final class PushManagerTests: XCTestCase {
    func testHexStringLowercasesAndZeroPads() {
        let data = Data([0x00, 0x0A, 0xFF, 0x1B])
        XCTAssertEqual(PushManager.hexString(from: data), "000aff1b")
    }

    func testHexStringEmptyData() {
        XCTAssertEqual(PushManager.hexString(from: Data()), "")
    }

    func testContentStateEncodesBackendFieldNames() throws {
        // Exact shape of push_service.py::notify_charging_confirmed's
        // content_state.
        let state = ChargingActivityAttributes.ContentState(
            status: "charging", energyKwh: 0.0, powerKw: nil, costMinorUnits: 0, currency: "EUR"
        )
        let encoded = try JSONEncoder().encode(state)
        let object = try JSONSerialization.jsonObject(with: encoded) as? [String: Any]
        XCTAssertEqual(object?["status"] as? String, "charging")
        XCTAssertEqual(object?["energy_kwh"] as? Double, 0.0)
        XCTAssertEqual(object?["cost_minor_units"] as? Int, 0)
        XCTAssertEqual(object?["currency"] as? String, "EUR")
        XCTAssertTrue(object?.keys.contains("power_kw") ?? false, "nil optionals still encode explicitly, matching the backend's JSON nulls")
    }

    func testContentStateDecodesBackendPausedShape() throws {
        // Mirrors push_service.py::notify_session_paused's content_state.
        let json = """
        {
            "status": "paused",
            "energy_kwh": 4.25,
            "power_kw": 0.0,
            "cost_minor_units": 850,
            "currency": "EUR"
        }
        """
        let state = try JSONDecoder().decode(ChargingActivityAttributes.ContentState.self, from: Data(json.utf8))
        XCTAssertEqual(state.status, "paused")
        XCTAssertEqual(state.energyKwh, 4.25)
        XCTAssertEqual(state.powerKw, 0.0)
        XCTAssertEqual(state.costMinorUnits, 850)
        XCTAssertEqual(state.currency, "EUR")
    }

    func testContentStateDecodesIncompleteShapeWithNulls() throws {
        // Mirrors push_service.py::notify_incomplete's content_state, where
        // energy/power/cost are all explicitly null.
        let json = """
        {
            "status": "incomplete",
            "energy_kwh": null,
            "power_kw": 0.0,
            "cost_minor_units": null,
            "currency": "EUR"
        }
        """
        let state = try JSONDecoder().decode(ChargingActivityAttributes.ContentState.self, from: Data(json.utf8))
        XCTAssertEqual(state.status, "incomplete")
        XCTAssertNil(state.energyKwh)
        XCTAssertNil(state.costMinorUnits)
    }
}
