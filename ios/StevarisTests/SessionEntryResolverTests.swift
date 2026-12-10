import XCTest
@testable import Stevaris

/// Locks the two active-session navigation bugs:
/// a tab change must not reload the quote over a live session, and a fresh
/// screen (notification, or the view being recreated) must resume that
/// session instead of showing Pay & charge until "View active session".
final class SessionEntryResolverTests: XCTestCase {
    private let stored = ActiveSessionRef(intentId: "pi-1", chargePointIdentifier: "STV_CP1P", connectorId: 1)

    func testTabReturnWhilePollingKeepsTheLiveScreen() {
        let entry = SessionEntryResolver.resolve(
            phase: .active, chargePointIdentifier: "STV_CP1P", connectorId: 1,
            stored: stored, pollingIntentId: "pi-1", pollLoopRunning: true)
        XCTAssertEqual(entry, .keep)
    }

    func testFreshScreenWithStoredSessionResumesInsteadOfQuoting() {
        let entry = SessionEntryResolver.resolve(
            phase: .estimating, chargePointIdentifier: "STV_CP1P", connectorId: 1,
            stored: stored, pollingIntentId: nil, pollLoopRunning: false)
        XCTAssertEqual(entry, .resume(intentId: "pi-1"))
    }

    func testQuoteOnScreenIsReplacedWhenASessionIsAlreadyStored() {
        let entry = SessionEntryResolver.resolve(
            phase: .reviewing, chargePointIdentifier: "STV_CP1P", connectorId: 1,
            stored: stored, pollingIntentId: nil, pollLoopRunning: false)
        XCTAssertEqual(entry, .resume(intentId: "pi-1"))
    }

    func testReviewingQuoteStaysPutAcrossATabChange() {
        let entry = SessionEntryResolver.resolve(
            phase: .reviewing, chargePointIdentifier: "STV_CP1P", connectorId: 1,
            stored: nil, pollingIntentId: nil, pollLoopRunning: false)
        XCTAssertEqual(entry, .keep)
    }

    func testFirstVisitLoadsAnEstimate() {
        let entry = SessionEntryResolver.resolve(
            phase: .estimating, chargePointIdentifier: "STV_CP1P", connectorId: 1,
            stored: nil, pollingIntentId: nil, pollLoopRunning: false)
        XCTAssertEqual(entry, .loadEstimate)
    }

    func testPaymentSheetIsNotReset() {
        let entry = SessionEntryResolver.resolve(
            phase: .confirmingPayment, chargePointIdentifier: "STV_CP1P", connectorId: 1,
            stored: stored, pollingIntentId: nil, pollLoopRunning: false)
        XCTAssertEqual(entry, .keep)
    }

    func testDeadPollReattachesWithoutANewQuote() {
        let entry = SessionEntryResolver.resolve(
            phase: .active, chargePointIdentifier: "STV_CP1P", connectorId: 1,
            stored: stored, pollingIntentId: "pi-1", pollLoopRunning: false)
        XCTAssertEqual(entry, .resume(intentId: "pi-1"))
    }

    func testDifferentChargerDoesNotStealTheStoredSession() {
        let entry = SessionEntryResolver.resolve(
            phase: .estimating, chargePointIdentifier: "OTHER", connectorId: 1,
            stored: stored, pollingIntentId: nil, pollLoopRunning: false)
        XCTAssertEqual(entry, .loadEstimate)
    }

    func testCancelledTransportIsNotASessionStatus() {
        let error = APIError.transport(URLError(.cancelled))
        XCTAssertTrue(error.isRequestCancellation)
        XCTAssertTrue(URLError(.cancelled).isRequestCancellation)
        XCTAssertTrue(CancellationError().isRequestCancellation)
    }

    func testNetworkConnectionLostDoesNotCountAsAFailedCharge() {
        let lost = APIError.transport(URLError(.networkConnectionLost))
        XCTAssertTrue(lost.isTransientConnection)
        XCTAssertFalse(lost.isRequestCancellation)
        XCTAssertTrue(APIError.transport(URLError(.timedOut)).isTransientConnection)
        let server = APIError.api(status: 409, code: "conflict", message: "The network connection was lost.", details: nil)
        XCTAssertFalse(server.isTransientConnection)
    }

    func testApiMessageCancelledIsARealError() {
        let error = APIError.api(status: 409, code: "conflict", message: "cancelled", details: nil)
        XCTAssertFalse(error.isRequestCancellation)
        XCTAssertFalse(APIError.transport(URLError(.timedOut)).isRequestCancellation)
    }

    func testSessionLinkRoundTrip() throws {
        let url = try XCTUnwrap(SessionLink.url(intentId: "pi-1", chargePointIdentifier: "STV_CP1P", connectorId: 1))
        let parsed = try XCTUnwrap(SessionLink.parse(url: url))
        XCTAssertEqual(parsed.intentId, "pi-1")
        XCTAssertEqual(parsed.chargePointIdentifier, "STV_CP1P")
        XCTAssertEqual(parsed.connectorId, 1)
    }

    func testAuthCallbackIsNotASessionLink() throws {
        let url = try XCTUnwrap(URL(string: "stevaris://auth-callback#access_token=abc&refresh_token=def"))
        XCTAssertNil(SessionLink.parse(url: url))
    }

    func testAlertUserInfoOpensTheSameSession() throws {
        let parsed = try XCTUnwrap(SessionLink.parse(userInfo: [
            "payment_intent_id": "pi-1",
            "charge_point_identifier": "STV_CP1P",
            "connector_id": 1,
        ]))
        XCTAssertEqual(parsed.intentId, "pi-1")
        XCTAssertEqual(parsed.chargePointIdentifier, "STV_CP1P")
        XCTAssertEqual(parsed.connectorId, 1)
        let ref = ActiveSessionRef(intentId: "pi-1", chargePointIdentifier: "STV_CP1P", connectorId: 1)
        // Store wins when it is this intent, including a connector the alert omitted.
        let fromStore = OpenSessionResolution.ref(for: parsed, stored: ref)
        XCTAssertEqual(fromStore, ref)
    }
}
