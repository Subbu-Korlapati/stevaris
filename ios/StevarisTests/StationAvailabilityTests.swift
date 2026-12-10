import XCTest
@testable import Stevaris

/// Covers `StationAvailability`'s mapping of `Station.liveStatus` (the real
/// OCPP `ChargePointStatus` vocabulary) to a driver-facing label -- this is
/// pure/`nonisolated`, so testable without a live station fetch. Fixes/
/// locks in the bug this type replaced: the old inline switches matched
/// lowercase `"available"`/`"occupied"`, neither of which is a real OCPP
/// status string, so every station silently fell through to "unknown".
final class StationAvailabilityTests: XCTestCase {
    func testAvailableMapsToAvailableNow() {
        XCTAssertEqual(StationAvailability(liveStatus: "Available").label, "Available now")
    }

    func testMatchingIsCaseInsensitive() {
        XCTAssertEqual(StationAvailability(liveStatus: "AVAILABLE").label, "Available now")
        XCTAssertEqual(StationAvailability(liveStatus: "available").label, "Available now")
    }

    func testChargingAndSuspendedMapToInUse() {
        for status in ["Charging", "SuspendedEV", "SuspendedEVSE"] {
            XCTAssertEqual(StationAvailability(liveStatus: status).label, "In use", "status: \(status)")
        }
    }

    func testPreparingMapsToPreparing() {
        XCTAssertEqual(StationAvailability(liveStatus: "Preparing").label, "Preparing")
    }

    /// Regression test: "Finishing" (session stopped, connector still
    /// occupied) must NOT collapse into "Preparing" (about to start a new
    /// session) -- those are opposite ends of a session and were
    /// previously, incorrectly, folded into the same label.
    func testFinishingMapsToItsOwnDistinctLabel() {
        let availability = StationAvailability(liveStatus: "Finishing")
        XCTAssertEqual(availability.label, "Finishing up")
        XCTAssertNotEqual(availability.label, StationAvailability(liveStatus: "Preparing").label)
    }

    /// "Reserved" (held for someone else) is also its own case for the same
    /// reason -- it doesn't mean "about to free up on its own" either.
    func testReservedMapsToItsOwnDistinctLabel() {
        let availability = StationAvailability(liveStatus: "Reserved")
        XCTAssertEqual(availability.label, "Reserved")
        XCTAssertNotEqual(availability.label, StationAvailability(liveStatus: "Preparing").label)
    }

    func testFaultedAndUnavailableMapToUnavailable() {
        for status in ["Faulted", "Unavailable"] {
            XCTAssertEqual(StationAvailability(liveStatus: status).label, "Unavailable", "status: \(status)")
        }
    }

    func testUnrecognizedOrMissingStatusMapsToUnknown() {
        XCTAssertEqual(StationAvailability(liveStatus: "SomethingNew").label, "Status unknown")
        XCTAssertEqual(StationAvailability(liveStatus: nil).label, "Status unknown")
    }

    // The old bug, locked in as a regression test: neither of these
    // lowercase strings is a real OCPP status, so a naive `switch status`
    // would have silently fallen through to "unknown" for BOTH -- the
    // case-insensitive match against the real vocabulary must not do that.
    func testLowercaseLegacyStringsStillResolveViaCaseInsensitiveMatch() {
        XCTAssertEqual(StationAvailability(liveStatus: "available").label, "Available now")
        XCTAssertNotEqual(StationAvailability(liveStatus: "occupied").label, "In use",
                          "\"occupied\" was never a real OCPP status -- it must resolve to unknown, not silently match \"in use\"")
    }

    // MARK: - allowsNewSession (StationDetailView's "Start charging" CTA gate)

    /// Regression test for the bug where `StationDetailView` showed an
    /// enabled "Start charging" CTA even while the charger was already
    /// mid-session -- every status that means "occupied/reserved/faulted by
    /// someone else" must refuse to invite a new session. "Preparing" is
    /// deliberately NOT in this list -- see the dedicated test below.
    func testOnlyGenuinelyOccupiedStatusesBlockNewSession() {
        for status in ["Charging", "SuspendedEV", "SuspendedEVSE",
                       "Finishing", "Reserved", "Faulted", "Unavailable"] {
            XCTAssertFalse(StationAvailability(liveStatus: status).allowsNewSession,
                           "status \(status) must block a new session")
        }
        XCTAssertTrue(StationAvailability(liveStatus: "Available").allowsNewSession)
        XCTAssertTrue(StationAvailability(liveStatus: nil).allowsNewSession)
        XCTAssertTrue(StationAvailability(liveStatus: "SomethingNew").allowsNewSession)
    }

    /// Regression test for the "just awaiting the Start button" report:
    /// "Preparing" means the connector is READY and waiting for a
    /// StartTransaction trigger (e.g. cable plugged in, no idTag presented
    /// yet) -- it must allow a new session exactly like "Available" does,
    /// not block it. Mirrors the backend's own `_BLOCKING_LIVE_STATUSES`,
    /// which excludes "preparing" for the identical reason.
    func testPreparingAllowsNewSession() {
        XCTAssertTrue(StationAvailability(liveStatus: "Preparing").allowsNewSession)
    }

    // MARK: - Offline (STV_761206344P, 2026-09-09)
    //
    // The charger had been off the network for ~24h while the backend still
    // served its last StatusNotification ("Available"), because OCPP has no
    // disconnect message -- so the map showed a green "Available now" pin
    // with an enabled "Start charging" button. The backend now synthesises
    // `live_status: "Offline"` (migration 0038); these lock in the client's
    // half of that fix.

    func testOfflineMapsToItsOwnDistinctLabel() {
        let availability = StationAvailability(liveStatus: "Offline")
        XCTAssertEqual(availability, .offline)
        XCTAssertEqual(availability.label, "Offline")
        // Must NOT be confused with a charger that is present and reporting
        // itself out of service -- different situation, different advice.
        XCTAssertNotEqual(availability.label, StationAvailability(liveStatus: "Unavailable").label)
        // And above all, it must no longer read as available.
        XCTAssertNotEqual(availability.label, StationAvailability(liveStatus: "Available").label)
    }

    func testOfflineBlocksNewSession() {
        XCTAssertFalse(StationAvailability(liveStatus: "Offline").allowsNewSession)
    }

    func testOfflineCarriesAnExplanatoryDetailLine() {
        XCTAssertTrue(StationAvailability(liveStatus: "Offline").detail?
            .contains("isn't connected") ?? false)
        XCTAssertNil(StationAvailability(liveStatus: "Available").detail)
    }

    /// `is_online == false` must win even when `live_status` still carries a
    /// stale "Available" -- the case where the response came from a backend
    /// that exposes the flag but hasn't been updated to subordinate
    /// `live_status` to connectivity.
    func testIsOnlineFlagOverridesAStaleAvailableStatus() {
        let availability = StationAvailability(liveStatus: "Available", isOnline: false)
        XCTAssertEqual(availability, .offline)
        XCTAssertFalse(availability.allowsNewSession)
    }

    func testIsOnlineFlagAbsentOrTrueFallsBackToTheStatusLabel() {
        XCTAssertEqual(StationAvailability(liveStatus: "Available", isOnline: nil), .available)
        XCTAssertEqual(StationAvailability(liveStatus: "Available", isOnline: true), .available)
        XCTAssertEqual(StationAvailability(liveStatus: "Charging", isOnline: true), .inUse)
    }
}
