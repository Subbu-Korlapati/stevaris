import XCTest
@testable import Stevaris

/// Covers `StationStartCTA.resolve` -- pure/`nonisolated`, so testable
/// without a live station fetch or `ActiveSessionStore`/`UserDefaults`.
/// Mirrors the backend's session-ownership exception
/// (`authorization_service._is_same_customers_recent_session`): the app's
/// own most recent session on this exact charger+connector should let the
/// SAME customer start another one immediately during the Finishing
/// wrap-up window, while every other case behaves exactly as before this
/// feature existed. "Preparing" is a separate, simpler story -- see the
/// dedicated section below -- it's never blocking at all, for anyone.
final class StationStartCTATests: XCTestCase {
    private let ownRef = ActiveSessionRef(intentId: "pi-1", chargePointIdentifier: "CP-1", connectorId: 1)

    // MARK: - No session-ownership signal at all (pre-existing behavior)

    func testNoResumableRefFallsBackToOrdinaryAvailableCTA() {
        let cta = StationStartCTA.resolve(resumableRef: nil, availability: .available)
        XCTAssertEqual(cta, .ordinary(blocked: false, blockedLabel: "Available now"))
        XCTAssertEqual(cta.label, "Start charging")
        XCTAssertFalse(cta.isBlocked)
    }

    func testNoResumableRefFallsBackToOrdinaryBlockedCTA() {
        for availability in [StationAvailability.inUse, .finishing, .reserved, .unavailable] {
            let cta = StationStartCTA.resolve(resumableRef: nil, availability: availability)
            XCTAssertTrue(cta.isBlocked, "availability \(availability) must stay blocked with no own session")
            XCTAssertEqual(cta.label, availability.label)
        }
    }

    // MARK: - Own session, genuinely still charging (not the wrap-up window)

    /// A driver resuming their own still-active charge must be routed back
    /// to it -- offering a second, brand-new session on top of a live one
    /// makes no sense (and the backend guard would refuse it anyway).
    func testOwnSessionWhileGenuinelyChargingRoutesToViewActiveSession() {
        let cta = StationStartCTA.resolve(resumableRef: ownRef, availability: .inUse)
        XCTAssertEqual(cta, .viewActiveSession(ownRef))
        XCTAssertEqual(cta.label, "View active session")
        XCTAssertFalse(cta.isBlocked)
    }

    /// Even if the raw status happens to read `.available`/`.unknown`
    /// (e.g. a stale/missing report) while this app still thinks it owns a
    /// session here, resuming the known session takes priority over
    /// starting a brand new, possibly-conflicting one.
    func testOwnSessionWithAvailableOrUnknownStatusRoutesToViewActiveSession() {
        for availability in [StationAvailability.available, .unknown] {
            let cta = StationStartCTA.resolve(resumableRef: ownRef, availability: availability)
            XCTAssertEqual(cta, .viewActiveSession(ownRef))
        }
    }

    func testOwnSessionWhileReservedOrUnavailableRoutesToViewActiveSession() {
        for availability in [StationAvailability.reserved, .unavailable] {
            let cta = StationStartCTA.resolve(resumableRef: ownRef, availability: availability)
            XCTAssertEqual(cta, .viewActiveSession(ownRef))
        }
    }

    // MARK: - Own session, Finishing wrap-up window (the ownership feature)

    /// The core ownership-exception behavior: the customer who just stopped
    /// (or is stopping) a session on this exact charger+connector can start
    /// a NEW one immediately while the connector still reports "Finishing"
    /// -- e.g. the cable is still plugged in and they want to charge again.
    func testOwnSessionDuringFinishingOffersStartAnotherSession() {
        let cta = StationStartCTA.resolve(resumableRef: ownRef, availability: .finishing)
        XCTAssertEqual(cta, .startAnotherSession)
        XCTAssertEqual(cta.label, "Start another session")
        XCTAssertFalse(cta.isBlocked, "the whole point is that this must NOT be disabled")
    }

    // MARK: - "Preparing" -- always unblocked, for anyone, regardless of ownership

    /// Regression test for the "just awaiting the Start button" report:
    /// Preparing means the connector is ready and waiting for a start
    /// command, so it's never blocking -- own session pointer or not, this
    /// takes the SAME `.viewActiveSession` path as `.available`/`.unknown`
    /// (see `testOwnSessionWithAvailableOrUnknownStatusRoutesToViewActiveSession`),
    /// NOT the ownership-specific `.startAnotherSession` reserved for a
    /// still-fresh Finishing report.
    func testOwnSessionDuringPreparingRoutesToViewActiveSessionLikeAvailable() {
        let cta = StationStartCTA.resolve(resumableRef: ownRef, availability: .preparing)
        XCTAssertEqual(cta, .viewActiveSession(ownRef))
        XCTAssertFalse(cta.isBlocked)
    }

    /// The common case this was actually fixed for: NO local session
    /// pointer at all (any driver, any device) plus a "Preparing" connector
    /// (cable plugged in, nobody has hit Start yet) must offer a plain,
    /// unblocked "Start charging" -- not the disabled "Preparing" label the
    /// button used to show.
    func testPreparingWithNoOwnSessionIsUnblocked() {
        let cta = StationStartCTA.resolve(resumableRef: nil, availability: .preparing)
        XCTAssertFalse(cta.isBlocked)
        XCTAssertEqual(cta.label, "Start charging")
    }

    /// Unlike Finishing, Preparing's "unblocked" behavior does not depend
    /// on staleness at all -- even a freshly-reported Preparing status
    /// (seconds old) must stay unblocked, for any caller.
    func testPreparingStaysUnblockedRegardlessOfHowFreshTheReportIs() {
        let cta = StationStartCTA.resolve(resumableRef: nil, availability: .preparing, statusAt: minutesAgo(0.01))
        XCTAssertFalse(cta.isBlocked)
    }

    // MARK: - Staleness (mirrors the backend's own 10-minute allowance)

    private func minutesAgo(_ minutes: Double, from now: Date = Date()) -> String {
        let date = now.addingTimeInterval(-minutes * 60)
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    /// Regression test for the live bug this was written for: a charger
    /// stuck reporting "Finishing" for hours (a lost/never-sent follow-up
    /// StatusNotification) must NOT leave the button disabled forever --
    /// once the report is older than the staleness window, ANYONE (no
    /// resumable ref needed) gets an ordinary, unblocked "Start charging",
    /// exactly mirroring what the backend's own authorize guard would
    /// already accept.
    func testStaleFinishingWithNoOwnSessionUnblocksForAnyone() {
        let staleTimestamp = minutesAgo(180) // way past the 10-minute window
        let cta = StationStartCTA.resolve(resumableRef: nil, availability: .finishing, statusAt: staleTimestamp)
        XCTAssertFalse(cta.isBlocked)
        XCTAssertEqual(cta.label, "Start charging")
    }

    /// A FRESH report (well under the window) must still block a non-owning
    /// caller -- staleness is a real threshold, not an unconditional bypass.
    func testFreshFinishingWithNoOwnSessionStaysBlocked() {
        let freshTimestamp = minutesAgo(1)
        let cta = StationStartCTA.resolve(resumableRef: nil, availability: .finishing, statusAt: freshTimestamp)
        XCTAssertTrue(cta.isBlocked)
        XCTAssertEqual(cta.label, "Finishing up")
    }

    /// Missing/unparseable timestamp fails CLOSED -- never treated as
    /// stale, same posture as the backend's own staleness check.
    func testMissingOrUnparseableTimestampNeverCountsAsStale() {
        let candidates: [String?] = [nil, "", "not-a-timestamp"]
        for statusAt in candidates {
            let cta = StationStartCTA.resolve(resumableRef: nil, availability: .finishing, statusAt: statusAt)
            XCTAssertTrue(cta.isBlocked, "statusAt \(String(describing: statusAt)) must not be treated as stale")
        }
    }

    /// Non-transient statuses (a genuinely active charge, or a
    /// safety/hardware state) never get the Finishing-only staleness
    /// allowance either, exactly matching the backend's
    /// `_TRANSIENT_BLOCKING_STATUSES` scope (Preparing isn't tested here --
    /// it's unblocked unconditionally regardless of staleness, covered
    /// separately above).
    func testStalenessNeverAppliesOutsideFinishing() {
        let staleTimestamp = minutesAgo(180)
        for availability in [StationAvailability.inUse, .reserved, .unavailable] {
            let cta = StationStartCTA.resolve(resumableRef: nil, availability: availability, statusAt: staleTimestamp)
            XCTAssertTrue(cta.isBlocked, "\(availability) must stay blocked regardless of status age")
        }
    }

    /// Staleness is checked BEFORE ownership -- once genuinely stale, even
    /// this app's own resumable ref just gets the same plain "Start
    /// charging" as anyone else, not the "Start another session" wording
    /// meant for the fresh, ownership-specific window.
    func testStaleFinishingWithOwnSessionStillJustUnblocksOrdinarily() {
        let staleTimestamp = minutesAgo(180)
        let cta = StationStartCTA.resolve(resumableRef: ownRef, availability: .finishing, statusAt: staleTimestamp)
        XCTAssertEqual(cta, .ordinary(blocked: false, blockedLabel: StationAvailability.finishing.label))
    }
}
