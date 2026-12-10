import XCTest
@testable import Stevaris

/// Exercises every branch of the plan's §4 state diagram against the exact
/// `payment_intents.status` strings the backend emits (app/domain/enums.py)
/// and the exact OCPP status strings `handle_status_notification` relays
/// (app/services/settlement_service.py).
final class SessionStateMachineTests: XCTestCase {
    func testAuthorizedWithNoTransactionIsWaitingForHandshake() {
        let state = SessionStateMachine.resolve(
            intentStatus: "authorized", transactionId: nil, liveState: nil, stopRequested: false)
        XCTAssertEqual(state, .waitingForHandshake)
        XCTAssertFalse(state.isTerminal)
    }

    func testActiveWithChargingLiveStateIsChargingConfirmed() {
        let state = SessionStateMachine.resolve(
            intentStatus: "active", transactionId: 9001, liveState: "Charging", stopRequested: false)
        XCTAssertEqual(state, .chargingConfirmed)
    }

    func testActiveWithNoLiveStateYetIsStillChargingConfirmed() {
        // Bound (transaction_id set) but the WS hasn't delivered a meter
        // value yet -- treated as charging, not a separate "unknown" bucket,
        // since `bind_transaction` itself only fires once OCPP confirms.
        let state = SessionStateMachine.resolve(
            intentStatus: "active", transactionId: 9001, liveState: nil, stopRequested: false)
        XCTAssertEqual(state, .chargingConfirmed)
    }

    func testSuspendedEVMapsToPaused() {
        let state = SessionStateMachine.resolve(
            intentStatus: "active", transactionId: 9001, liveState: "SuspendedEV", stopRequested: false)
        XCTAssertEqual(state, .paused)
    }

    func testSuspendedEVSEMapsToPaused() {
        let state = SessionStateMachine.resolve(
            intentStatus: "active", transactionId: 9001, liveState: "SuspendedEVSE", stopRequested: false)
        XCTAssertEqual(state, .paused)
    }

    func testStopRequestedBeforeStopTransactionSeen() {
        let state = SessionStateMachine.resolve(
            intentStatus: "active", transactionId: 9001, liveState: "Charging", stopRequested: true)
        XCTAssertEqual(state, .stopRequested)
    }

    func testStopRequestedOnceLiveStateReportsFinishedIsFinalizing() {
        let state = SessionStateMachine.resolve(
            intentStatus: "active", transactionId: 9001, liveState: "Finished", stopRequested: true)
        XCTAssertEqual(state, .finalizing)
    }

    func testCapturedIsTerminalAndNotPartial() {
        let state = SessionStateMachine.resolve(
            intentStatus: "captured", transactionId: 9001, liveState: nil, stopRequested: false)
        XCTAssertEqual(state, .captured(partial: false))
        XCTAssertTrue(state.isTerminal)
        XCTAssertEqual(SessionStateMachine.copy(for: state).action, .viewReceipt)
    }

    func testPartiallyCapturedIsTerminalAndPartial() {
        let state = SessionStateMachine.resolve(
            intentStatus: "partially_captured", transactionId: 9001, liveState: nil, stopRequested: false)
        XCTAssertEqual(state, .captured(partial: true))
    }

    func testExpiredWithNoHandshakeIsStartFailedNotCanceled() {
        // Distinct copy from a plain cancel: the user was actively waiting
        // on this one when the server's hold-timeout sweep released it.
        let state = SessionStateMachine.resolve(
            intentStatus: "expired", transactionId: nil, liveState: nil, stopRequested: false)
        XCTAssertEqual(state, .startFailed)
        XCTAssertEqual(SessionStateMachine.copy(for: state).action, .retry)
    }

    func testIncompleteMapsToPaymentNeedsAttention() {
        let state = SessionStateMachine.resolve(
            intentStatus: "incomplete", transactionId: 9001, liveState: nil, stopRequested: false)
        XCTAssertEqual(state, .incomplete)
        XCTAssertEqual(SessionStateMachine.copy(for: state).action, .managePaymentMethods)
    }

    func testCanceledLinksToSessionProofAndIsTerminal() {
        // No invoice exists for a canceled (no-energy) session -- Session
        // Proof is how the driver sees *why* nothing was charged.
        let state = SessionStateMachine.resolve(
            intentStatus: "canceled", transactionId: nil, liveState: nil, stopRequested: false)
        XCTAssertEqual(state, .canceled)
        XCTAssertTrue(state.isTerminal)
        XCTAssertEqual(SessionStateMachine.copy(for: state).action, .viewProof)
    }

    func testRefundedMapsToViewReceipt() {
        let state = SessionStateMachine.resolve(
            intentStatus: "refunded", transactionId: 9001, liveState: nil, stopRequested: false)
        XCTAssertEqual(state, .refunded)
        XCTAssertEqual(SessionStateMachine.copy(for: state).action, .viewReceipt)
    }

    func testFailedIsTerminalAndLinksToSessionProof() {
        let state = SessionStateMachine.resolve(
            intentStatus: "failed", transactionId: nil, liveState: nil, stopRequested: false)
        XCTAssertEqual(state, .failed)
        XCTAssertTrue(state.isTerminal)
        XCTAssertEqual(SessionStateMachine.copy(for: state).action, .viewProof)
    }

    func testTerminalStatusWinsEvenIfStopWasRequested() {
        // Once the backend has already settled the intent, the client's own
        // `stopRequested` flag (set optimistically before the server
        // confirmed) must never override that -- terminal money truth wins.
        let state = SessionStateMachine.resolve(
            intentStatus: "captured", transactionId: 9001, liveState: "Finished", stopRequested: true)
        XCTAssertEqual(state, .captured(partial: false))
    }
}
