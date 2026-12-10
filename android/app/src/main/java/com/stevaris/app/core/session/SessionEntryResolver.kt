package com.stevaris.app.core.session

import com.stevaris.app.core.network.ApiError

/**
 * What to do when the session screen is created again — direct port of
 * `SessionEntryResolver.swift`. Switching tabs disposes the Discover
 * back stack, so a new [com.stevaris.app.features.session.SessionViewModel]
 * was calling `loadEstimate()` and staying on Pay & charge even though a
 * session was already authorized. "View active session" was the only path
 * that passed `resumeIntentId`.
 */
enum class SessionEntry {
    LoadEstimate,
    Resume,
    Keep,
}

object SessionEntryResolver {
    enum class PhaseKind {
        Estimating,
        Reviewing,
        Authorizing,
        ConfirmingPayment,
        Resuming,
        Active,
        Stopping,
        Finished,
        Failed,
    }

    fun resolve(
        phase: PhaseKind,
        chargePointIdentifier: String,
        connectorId: Int?,
        stored: ActiveSessionRef?,
        pollingIntentId: String?,
        pollLoopRunning: Boolean,
    ): SessionEntry {
        when (phase) {
            PhaseKind.Authorizing, PhaseKind.ConfirmingPayment, PhaseKind.Finished -> return SessionEntry.Keep
            else -> Unit
        }
        val storedId = stored?.takeIf { matches(it, chargePointIdentifier, connectorId) }?.intentId
        if (storedId != null) {
            if (pollLoopRunning && pollingIntentId == storedId) return SessionEntry.Keep
            return SessionEntry.Resume
        }
        return if (phase == PhaseKind.Estimating || phase == PhaseKind.Resuming) {
            SessionEntry.LoadEstimate
        } else {
            SessionEntry.Keep
        }
    }

    fun matches(ref: ActiveSessionRef, chargePointIdentifier: String, connectorId: Int?): Boolean =
        ref.chargePointIdentifier == chargePointIdentifier &&
            (ref.connectorId == null || connectorId == null || ref.connectorId == connectorId)
}

/** OkHttp reports an aborted call as `IOException("Canceled")`, which
 * [com.stevaris.app.core.network.apiCall] wraps as [ApiError.Transport].
 * That is not a payment-intent status. A real API message that happens to
 * say "cancelled" stays an [ApiError.Api] and is not matched here. */
fun ApiError.isBenignCancellation(): Boolean {
    val transport = this as? ApiError.Transport ?: return false
    val message = transport.error.message?.trim().orEmpty()
    return message.equals("canceled", ignoreCase = true) || message.equals("cancelled", ignoreCase = true)
}

/** A dropped phone request. The charging screen stays up and the status
 * poll tries again. A server error envelope is not this case. */
fun ApiError.isTransientConnection(): Boolean = this is ApiError.Transport && !isBenignCancellation()
