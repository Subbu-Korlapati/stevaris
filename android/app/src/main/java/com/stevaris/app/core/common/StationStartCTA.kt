package com.stevaris.app.core.common

import com.stevaris.app.core.session.ActiveSessionRef
import java.time.Duration
import java.time.Instant
import java.time.format.DateTimeParseException

/**
 * What `StationDetailScreen`'s primary button should show/do, given the
 * SELECTED connector's live status (and its own reported age), and
 * whatever session THIS app most recently ran on this exact
 * charger+connector ([ActiveSessionStore][com.stevaris.app.core.session.ActiveSessionStore]),
 * if any. Ported 1:1 from `Shared/StationStartCTA.swift` -- see that
 * file's doc comment for the full backend-mirroring rationale
 * (`authorization_service._is_stale_transient_status` /
 * `_is_same_customers_recent_session`). Deliberately zero Android imports
 * (besides the plain [ActiveSessionRef] data class) so it stays
 * unit-testable exactly like its Swift counterpart -- see
 * `StationStartCTATest`.
 */
sealed class StationStartCTA {
    /** Own session, but genuinely still charging (or otherwise not in the
     * Finishing wrap-up window) -- go back to it, don't offer a second one
     * on top of an active charge. */
    data class ViewActiveSession(val ref: ActiveSessionRef) : StationStartCTA()

    /** Own session is in the (still-fresh) Finishing wrap-up window --
     * start a NEW session on this same connector instead of viewing the
     * old one. */
    data object StartAnotherSession : StationStartCTA()

    /** No session ownership in play here -- the ordinary, pre-existing
     * "Start charging"/blocked-with-status-label behavior. This is also
     * where Preparing always ends up (`blocked = false`, same as
     * Available), and where a Finishing report goes once it's stale,
     * regardless of whose session it was. */
    data class Ordinary(val blocked: Boolean, val blockedLabel: String) : StationStartCTA()

    val label: String
        get() = when (this) {
            is ViewActiveSession -> "View active session"
            StartAnotherSession -> "Start another session"
            is Ordinary -> if (blocked) blockedLabel else "Start charging"
        }

    val isBlocked: Boolean
        get() = (this as? Ordinary)?.blocked ?: false

    companion object {
        /** MUST be kept in sync with the backend's own
         * `Settings.connector_status_stale_after_minutes` (`app/config.py`,
         * env `CONNECTOR_STATUS_STALE_MINUTES`, default 10) -- this is a
         * client-side UX mirror of that server-side allowance, not a
         * second source of truth; the backend guard is what actually
         * decides whether an authorize call succeeds either way. */
        private const val STALE_AFTER_MINUTES = 10L

        /**
         * @param resumableRef This app's own `ActiveSessionStore` pointer,
         *   already filtered to this exact charger+connector by the
         *   caller -- `null` means no session-ownership signal applies
         *   here at all.
         * @param availability The SELECTED connector's own resolved
         *   availability.
         * @param statusAt That SAME connector's own reported-at timestamp
         *   -- `null`/unparseable fails CLOSED (treated as NOT stale, i.e.
         *   still blocking), same posture as the backend's own
         *   `_is_stale_transient_status`.
         */
        fun resolve(
            resumableRef: ActiveSessionRef?,
            availability: StationAvailability,
            statusAt: String? = null,
            now: Instant = Instant.now(),
        ): StationStartCTA {
            // "Preparing" is deliberately NOT transient here -- it already
            // `allowsNewSession` unconditionally, so it falls straight
            // into the Ordinary/ViewActiveSession branches below exactly
            // like Available/Unknown do, with no staleness or ownership
            // check needed.
            val isTransient = availability == StationAvailability.FINISHING

            if (isTransient && isStale(statusAt, now)) {
                return Ordinary(blocked = false, blockedLabel = availability.label)
            }
            val ref = resumableRef
                ?: return Ordinary(blocked = !availability.allowsNewSession, blockedLabel = availability.label)
            return if (isTransient) StartAnotherSession else ViewActiveSession(ref)
        }

        /** Fails CLOSED (never stale) on a missing/unparseable timestamp --
         * mirrors `authorization_service._is_stale_transient_status`'s own
         * posture: staleness is an extra ALLOWANCE on top of the normal
         * block, not something a malformed value should be able to
         * bypass. */
        internal fun isStale(statusAt: String?, now: Instant): Boolean {
            val date = parseDate(statusAt) ?: return false
            return Duration.between(date, now).seconds > STALE_AFTER_MINUTES * 60
        }

        private fun parseDate(value: String?): Instant? {
            if (value.isNullOrEmpty()) return null
            return try {
                Instant.parse(value)
            } catch (e: DateTimeParseException) {
                null
            }
        }
    }
}
