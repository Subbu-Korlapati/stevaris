package com.stevaris.app.core.common

/**
 * Maps `Station.liveStatus`/OCPP `ChargePointStatus` (`ocpp_cpo_dev`'s
 * StatusNotification vocabulary -- "Available", "Preparing", "Charging",
 * "SuspendedEV", "SuspendedEVSE", "Finishing", "Reserved", "Unavailable",
 * "Faulted") to a driver-facing label, in ONE place. Ported 1:1 from
 * `Shared/StationAvailability.swift`; deliberately zero Android/Compose
 * imports (see `docs/ARCHITECTURE.md` §2/§11) so it stays unit-testable
 * without Robolectric/instrumentation -- a Compose `Color` mapping for
 * this enum lives separately at
 * `core/designsystem/StationAvailabilityUi.kt`, used only by UI code.
 *
 * Case-insensitive matching against the REAL OCPP vocabulary is
 * deliberate: naive lowercase literals like `"available"`/`"occupied"`
 * never actually occur in a real backend response (the real values are
 * capitalized OCPP status strings, and there is no `"occupied"` OCPP
 * status at all) -- see `StationAvailabilityTest` for the regression case
 * this locks in.
 */
enum class StationAvailability {
    AVAILABLE,
    PREPARING,
    IN_USE,

    /** OCPP "Finishing" -- the transaction has already stopped but the
     * connector is still occupied (e.g. the EV hasn't been unplugged yet).
     * Deliberately its OWN case rather than folded into [PREPARING]: the
     * two sit at opposite ends of a session (about to start vs. just
     * ended), and a driver navigating to a charger mid-Finishing should
     * not be told "Preparing" as if a NEW session is about to begin. */
    FINISHING,

    /** OCPP "Reserved" -- held for someone else, not a walk-up-and-charge
     * case either, so it gets its own label rather than reusing
     * [PREPARING]'s (which would wrongly imply it's about to free up on
     * its own). */
    RESERVED,
    UNAVAILABLE,

    /** NOT an OCPP `ChargePointStatus` -- the backend synthesises
     * `live_status: "Offline"` when the charger is off the network
     * (`payment.charger_catalog.connectivity_status`, migration 0038).
     *
     * Its own case rather than folded into [UNAVAILABLE], because the two
     * mean different things to a driver deciding whether to drive there:
     * OCPP Unavailable/Faulted is a charger that is present and reporting
     * itself out of service, while [OFFLINE] is one we cannot reach at all.
     *
     * Exists because the backend previously had NO way to express this:
     * OCPP has no disconnect message, so `live_status` froze on whatever a
     * charger last reported -- `STV_761206344P` was served as "Available
     * now" for ~24h after it dropped off the network. */
    OFFLINE,
    UNKNOWN;

    /** Short, driver-facing label -- e.g. for the pre-navigation
     * confirmation dialog (`StationDetailScreen`) or a map pin's caption. */
    val label: String
        get() = when (this) {
            AVAILABLE -> "Available now"
            PREPARING -> "Preparing"
            IN_USE -> "In use"
            FINISHING -> "Finishing up"
            RESERVED -> "Reserved"
            UNAVAILABLE -> "Unavailable"
            OFFLINE -> "Offline"
            UNKNOWN -> "Status unknown"
        }

    /** Secondary, explanatory line for the states where [label] alone would
     * leave a driver guessing what to do -- [OFFLINE] in particular reads
     * as a defect ("is the app broken?") without it. */
    val detail: String?
        get() = when (this) {
            OFFLINE -> "This charger isn't connected to the network right now, " +
                "so a session can't be started."
            UNAVAILABLE -> "This charger has reported itself out of service."
            else -> null
        }

    /**
     * Whether it's reasonable to invite a driver to START a NEW session on
     * this charger right now (`StationDetailScreen`'s "Start charging"
     * CTA). [IN_USE]/[FINISHING]/[RESERVED]/[UNAVAILABLE] mean the
     * connector is already occupied/reserved/faulted by *someone* --
     * tapping through would only place a real Stripe hold that the
     * charger is essentially certain to reject a moment later (the
     * payment backend enforces the same rule server-side, in
     * `authorization_service._ensure_charger_available`, as defense in
     * depth -- this is purely about not showing a misleading CTA in the
     * meantime).
     *
     * [PREPARING] is deliberately treated as ALLOWED, same as
     * [AVAILABLE]: per the OCPP vocabulary, Preparing means the connector
     * is READY and waiting for a StartTransaction trigger (e.g. the cable
     * is plugged in but no idTag has been presented yet) -- exactly the
     * state our own "tap Start" flow is meant to act on, not a sign
     * someone else has already claimed it (that's what [RESERVED] is
     * for). Mirrors the backend's own `_BLOCKING_LIVE_STATUSES`, which
     * excludes "preparing" for the same reason.
     *
     * [UNKNOWN] is likewise treated as allowed: no live status yet (brand
     * new charger, or a StatusNotification simply hasn't landed) should
     * not itself block a charge -- the backend guard is the actual source
     * of truth and is equally permissive for the same reason.
     *
     * [OFFLINE] is BLOCKED, and unlike [FINISHING] it gets no staleness or
     * session-ownership escape hatch. Those exist to un-stick a charger
     * that is present but under-reporting, where letting the driver try
     * anyway is a reasonable bet. A charger that isn't connected can't be
     * started by trying harder -- it would only place a real Stripe hold
     * against a guaranteed-failed start, which the backend now refuses
     * with a 409.
     */
    val allowsNewSession: Boolean
        get() = when (this) {
            AVAILABLE, UNKNOWN, PREPARING -> true
            IN_USE, FINISHING, RESERVED, UNAVAILABLE, OFFLINE -> false
        }

    companion object {
        fun from(liveStatus: String?): StationAvailability =
            when ((liveStatus ?: "").lowercase()) {
                "available" -> AVAILABLE
                "preparing" -> PREPARING
                "charging", "suspendedev", "suspendedevse" -> IN_USE
                "finishing" -> FINISHING
                "reserved" -> RESERVED
                "unavailable", "faulted" -> UNAVAILABLE
                "offline" -> OFFLINE
                else -> UNKNOWN
            }

        /**
         * Resolve from a station's full connectivity block rather than the
         * status label alone, preferring the explicit `is_online` flag when
         * the backend sends one.
         *
         * `live_status` already carries `"Offline"` for an unreachable
         * charger, so this agrees with [from] in every normal case. It
         * matters when a response comes from an older backend that hasn't
         * been updated to subordinate `live_status` to connectivity but does
         * expose `is_online` -- the flag is then the only correct signal,
         * and a naive read of `live_status` would show the stale
         * "Available now".
         */
        fun from(liveStatus: String?, isOnline: Boolean?): StationAvailability =
            if (isOnline == false) OFFLINE else from(liveStatus)
    }
}
