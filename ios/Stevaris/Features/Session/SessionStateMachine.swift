import Foundation

/// Pure derivation of "what should the screen say right now" from two
/// independent truths -- see the plan's §4 state diagram:
///   - money: `payment_intents.status` (via `GET /v1/sessions/{id}`, polled)
///   - energy: the OCPP connector/transaction state relayed on
///     `WS /v1/sessions/{id}/live` (`LiveSessionSnapshot.state`)
///
/// Neither alone is enough: `authorized`/`active` with no live state yet
/// could mean "still connecting" or (once the server's hold-timeout sweep
/// fires) is about to flip to `expired`; `active` with `state == "Charging"`
/// vs `"SuspendedEV"` is the only signal that distinguishes actually
/// delivering power from a paused session.
nonisolated public enum SessionUIState: Equatable, Sendable {
    /// Money authorized, remote-start dispatched, no `start_transaction`
    /// bound yet (plan §4: `WaitingForHandshake`).
    case waitingForHandshake
    /// Bound + OCPP reports actively delivering power (`ChargingConfirmed`).
    case chargingConfirmed
    /// Bound, but OCPP reports SuspendedEV/SuspendedEVSE (`Paused`).
    case paused
    /// Client asked to stop; still `active` server-side, stop not yet seen (`StopRequested`).
    case stopRequested
    /// `stop_transaction` landed but capture/settlement hasn't finalized yet (`Finalizing`).
    case finalizing
    /// Full or partial capture succeeded -- session is done, money settled (`Captured`).
    case captured(partial: Bool)
    /// Hold released before any energy flowed -- never charged.
    case canceled
    /// Hold timed out with no handshake ever confirmed (`StartFailed`) --
    /// distinct copy from `canceled` because the user was actively waiting
    /// on this one, not just walking away from an estimate.
    case startFailed
    /// Capture failed against the PSP (e.g. the card on file was declined
    /// at settlement time) -- energy was delivered but money wasn't taken.
    case incomplete
    /// A previously-captured session was refunded (support/dispute flow).
    case refunded
    /// Generic PSP/backend failure with no more specific bucket above.
    case failed

    public var isTerminal: Bool {
        switch self {
        case .waitingForHandshake, .chargingConfirmed, .paused, .stopRequested, .finalizing:
            return false
        case .captured, .canceled, .startFailed, .incomplete, .refunded, .failed:
            return true
        }
    }
}

/// Display copy + suggested next action for a `SessionUIState`, kept free of
/// SwiftUI/UIKit types so it can be unit-tested without importing SwiftUI.
nonisolated public struct SessionStateCopy: Equatable, Sendable {
    public let title: String
    public let message: String
    public let action: Action?

    nonisolated public enum Action: Equatable, Sendable {
        case viewReceipt
        case managePaymentMethods
        case retry
        /// No invoice exists for these outcomes (nothing was captured) --
        /// links to `SessionProofView` instead, so the driver can still see
        /// *why* (plan §6 Phase 2 `session-proof`).
        case viewProof
    }
}

nonisolated public enum SessionStateMachine {
    /// - Parameters:
    ///   - intentStatus: raw `payment_intents.status` (see
    ///     `app/domain/enums.py::PaymentIntentStatus`) from `SessionStatus.status`.
    ///   - transactionId: `SessionStatus.transactionId` -- non-nil once OCPP's
    ///     `start_transaction` has bound this intent.
    ///   - liveState: `LiveSessionSnapshot.state`, or `nil` before any WS
    ///     message has arrived for this session.
    ///   - stopRequested: true once the client has called `POST .../stop` and
    ///     is waiting for it to take effect (`SessionViewModel.stopRequested`).
    public static func resolve(
        intentStatus: String,
        transactionId: Int?,
        liveState: String?,
        stopRequested: Bool
    ) -> SessionUIState {
        switch intentStatus {
        case "captured":
            return .captured(partial: false)
        case "partially_captured":
            return .captured(partial: true)
        case "canceled":
            return .canceled
        case "expired":
            return .startFailed
        case "incomplete":
            return .incomplete
        case "failed":
            return .failed
        case "refunded":
            return .refunded
        default:
            break // "authorized" / "active" -- resolve from OCPP + client intent below.
        }

        if stopRequested {
            return liveState == "Finished" ? .finalizing : .stopRequested
        }
        guard transactionId != nil else {
            return .waitingForHandshake
        }
        switch liveState {
        case "SuspendedEV", "SuspendedEVSE":
            return .paused
        case "Finished":
            return .finalizing
        default:
            return .chargingConfirmed
        }
    }

    public static func copy(for state: SessionUIState) -> SessionStateCopy {
        switch state {
        case .waitingForHandshake:
            return SessionStateCopy(
                title: "Waiting for the charger",
                message: "Your payment is authorized and the charger has been asked to start. "
                    + "If nothing happens within a minute or two, check the cable is fully "
                    + "plugged in at both ends and that you scanned the connector you're "
                    + "actually parked at.",
                action: nil)
        case .chargingConfirmed:
            return SessionStateCopy(title: "Charging", message: "Power is flowing.", action: nil)
        case .paused:
            return SessionStateCopy(
                title: "Paused",
                message: "The vehicle or charger has paused delivery -- this is normal if your "
                    + "car is topped up or throttling charge speed. It will resume "
                    + "automatically; you don't need to do anything.",
                action: nil)
        case .stopRequested:
            return SessionStateCopy(
                title: "Stopping…",
                message: "We've asked the charger to stop. This can take up to a minute to confirm.",
                action: nil)
        case .finalizing:
            return SessionStateCopy(
                title: "Finishing up",
                message: "The charger has stopped. We're confirming the final energy delivered "
                    + "and settling payment -- this usually takes just a few seconds.",
                action: nil)
        case .captured(let partial):
            return SessionStateCopy(
                title: "Session complete",
                message: partial
                    ? "Charging finished. You were charged less than the original hold -- the "
                      + "difference was never taken from your card."
                    : "Charging finished and your payment was processed.",
                action: .viewReceipt)
        case .canceled:
            return SessionStateCopy(
                title: "Session canceled",
                message: "No energy was delivered, so you were not charged. The card hold has "
                    + "been released.",
                action: .viewProof)
        case .startFailed:
            return SessionStateCopy(
                title: "Charger didn't respond",
                message: "We waited for the charger to confirm it had started, but it never did. "
                    + "You were not charged and the hold has been released. Please try again, "
                    + "or try a different connector if this keeps happening.",
                action: .retry)
        case .incomplete:
            return SessionStateCopy(
                title: "Payment needs attention",
                message: "Charging happened, but we couldn't take payment with the card on file. "
                    + "Please update your payment method so we can complete this charge.",
                action: .managePaymentMethods)
        case .refunded:
            return SessionStateCopy(
                title: "Refunded",
                message: "This session was refunded to your original payment method.",
                action: .viewReceipt)
        case .failed:
            return SessionStateCopy(
                title: "Something went wrong",
                message: "We hit an unexpected error with this session. If you were charged and "
                    + "shouldn't have been, contact support and reference this session.",
                action: .viewProof)
        }
    }
}
