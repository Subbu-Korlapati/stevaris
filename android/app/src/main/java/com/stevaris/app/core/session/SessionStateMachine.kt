package com.stevaris.app.core.session

/**
 * Pure derivation of "what should the screen say right now" from two
 * independent truths -- see `docs/DISCOVERY.md` §4's state diagram:
 *   - money: `payment_intents.status` (via `GET /v1/sessions/{id}`, polled)
 *   - energy: the OCPP connector/transaction state relayed on
 *     `WS /v1/sessions/{id}/live` (`LiveSessionSnapshot.state` on iOS)
 *
 * Direct port of `SessionStateMachine.swift` / `SessionUIState`.
 * [liveState] comes from `WS /v1/sessions/{id}/live` once a frame arrives.
 * A null [liveState] is the "no meter frame yet" case and stays valid.
 */
sealed class SessionUiState {
    /** Money authorized, remote-start dispatched, no `start_transaction`
     * bound yet (plan §4: `WaitingForHandshake`). */
    data object WaitingForHandshake : SessionUiState()

    /** Bound + OCPP reports actively delivering power (`ChargingConfirmed`). */
    data object ChargingConfirmed : SessionUiState()

    /** Bound, but OCPP reports SuspendedEV/SuspendedEVSE (`Paused`). */
    data object Paused : SessionUiState()

    /** Client asked to stop; still `active` server-side, stop not yet seen (`StopRequested`). */
    data object StopRequested : SessionUiState()

    /** `stop_transaction` landed but capture/settlement hasn't finalized yet (`Finalizing`). */
    data object Finalizing : SessionUiState()

    /** Full or partial capture succeeded -- session is done, money settled (`Captured`). */
    data class Captured(val partial: Boolean) : SessionUiState()

    /** Hold released before any energy flowed -- never charged. */
    data object Canceled : SessionUiState()

    /** Hold timed out with no handshake ever confirmed (`StartFailed`) --
     * distinct copy from [Canceled] because the user was actively waiting
     * on this one, not just walking away from an estimate. */
    data object StartFailed : SessionUiState()

    /** Capture failed against the PSP (e.g. the card on file was declined
     * at settlement time) -- energy was delivered but money wasn't taken. */
    data object Incomplete : SessionUiState()

    /** A previously-captured session was refunded (support/dispute flow). */
    data object Refunded : SessionUiState()

    /** Generic PSP/backend failure with no more specific bucket above. */
    data object Failed : SessionUiState()

    val isTerminal: Boolean
        get() = when (this) {
            WaitingForHandshake, ChargingConfirmed, Paused, StopRequested, Finalizing -> false
            is Captured, Canceled, StartFailed, Incomplete, Refunded, Failed -> true
        }
}

/** Display copy + suggested next action for a [SessionUiState], kept free
 * of Compose types so it stays unit-testable exactly like its Swift
 * counterpart, `SessionStateCopy`. */
data class SessionStateCopy(
    val title: String,
    val message: String,
    val action: Action?,
) {
    enum class Action {
        VIEW_RECEIPT,
        MANAGE_PAYMENT_METHODS,
        RETRY,

        /** No invoice exists for these outcomes (nothing was captured). */
        VIEW_PROOF,
    }
}

object SessionStateMachine {
    /**
     * @param intentStatus raw `payment_intents.status` (see
     *   `app/domain/enums.py::PaymentIntentStatus`) from `SessionStatus.status`.
     * @param transactionId `SessionStatus.transactionId` -- non-null once
     *   OCPP's `start_transaction` has bound this intent.
     * @param liveState `LiveSessionSnapshot.state`, or `null` before any WS
     *   message has arrived for this session.
     * @param stopRequested true once the client has called `POST .../stop`
     *   and is waiting for it to take effect ([SessionViewModel.stopRequested]).
     */
    fun resolve(
        intentStatus: String,
        transactionId: Int?,
        liveState: String?,
        stopRequested: Boolean,
    ): SessionUiState {
        when (intentStatus) {
            "captured" -> return SessionUiState.Captured(partial = false)
            "partially_captured" -> return SessionUiState.Captured(partial = true)
            "canceled" -> return SessionUiState.Canceled
            "expired" -> return SessionUiState.StartFailed
            "incomplete" -> return SessionUiState.Incomplete
            "failed" -> return SessionUiState.Failed
            "refunded" -> return SessionUiState.Refunded
            else -> Unit // "authorized" / "active" -- resolve from OCPP + client intent below.
        }

        if (stopRequested) {
            return if (liveState == "Finished") SessionUiState.Finalizing else SessionUiState.StopRequested
        }
        if (transactionId == null) {
            return SessionUiState.WaitingForHandshake
        }
        return when (liveState) {
            "SuspendedEV", "SuspendedEVSE" -> SessionUiState.Paused
            "Finished" -> SessionUiState.Finalizing
            else -> SessionUiState.ChargingConfirmed
        }
    }

    fun copy(state: SessionUiState): SessionStateCopy = when (state) {
        SessionUiState.WaitingForHandshake -> SessionStateCopy(
            title = "Waiting for the charger",
            message = "Your payment is authorized and the charger has been asked to start. " +
                "If nothing happens within a minute or two, check the cable is fully " +
                "plugged in at both ends and that you scanned the connector you're " +
                "actually parked at.",
            action = null,
        )
        SessionUiState.ChargingConfirmed -> SessionStateCopy(
            title = "Charging", message = "Power is flowing.", action = null,
        )
        SessionUiState.Paused -> SessionStateCopy(
            title = "Paused",
            message = "The vehicle or charger has paused delivery -- this is normal if your " +
                "car is topped up or throttling charge speed. It will resume " +
                "automatically; you don't need to do anything.",
            action = null,
        )
        SessionUiState.StopRequested -> SessionStateCopy(
            title = "Stopping\u2026",
            message = "We've asked the charger to stop. This can take up to a minute to confirm.",
            action = null,
        )
        SessionUiState.Finalizing -> SessionStateCopy(
            title = "Finishing up",
            message = "The charger has stopped. We're confirming the final energy delivered " +
                "and settling payment -- this usually takes just a few seconds.",
            action = null,
        )
        is SessionUiState.Captured -> SessionStateCopy(
            title = "Session complete",
            message = if (state.partial) {
                "Charging finished. You were charged less than the original hold -- the " +
                    "difference was never taken from your card."
            } else {
                "Charging finished and your payment was processed."
            },
            action = SessionStateCopy.Action.VIEW_RECEIPT,
        )
        SessionUiState.Canceled -> SessionStateCopy(
            title = "Session canceled",
            message = "No energy was delivered, so you were not charged. The card hold has " +
                "been released.",
            action = SessionStateCopy.Action.VIEW_PROOF,
        )
        SessionUiState.StartFailed -> SessionStateCopy(
            title = "Charger didn't respond",
            message = "We waited for the charger to confirm it had started, but it never did. " +
                "You were not charged and the hold has been released. Please try again, " +
                "or try a different connector if this keeps happening.",
            action = SessionStateCopy.Action.RETRY,
        )
        SessionUiState.Incomplete -> SessionStateCopy(
            title = "Payment needs attention",
            message = "Charging happened, but we couldn't take payment with the card on file. " +
                "Please update your payment method so we can complete this charge.",
            action = SessionStateCopy.Action.MANAGE_PAYMENT_METHODS,
        )
        SessionUiState.Refunded -> SessionStateCopy(
            title = "Refunded",
            message = "This session was refunded to your original payment method.",
            action = SessionStateCopy.Action.VIEW_RECEIPT,
        )
        SessionUiState.Failed -> SessionStateCopy(
            title = "Something went wrong",
            message = "We hit an unexpected error with this session. If you were charged and " +
                "shouldn't have been, contact support and reference this session.",
            action = SessionStateCopy.Action.VIEW_PROOF,
        )
    }
}
