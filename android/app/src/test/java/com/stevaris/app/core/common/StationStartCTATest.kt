package com.stevaris.app.core.common

import com.stevaris.app.core.session.ActiveSessionRef
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.Instant
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit

/**
 * Covers [StationStartCTA.resolve] -- pure, so testable without a live
 * station fetch or [com.stevaris.app.core.session.ActiveSessionStore]. 1:1
 * port of `StevarisTests/StationStartCTATests.swift`'s cases, including
 * the backend session-ownership exception
 * (`authorization_service._is_same_customers_recent_session`): the app's
 * own most recent session on this exact charger+connector should let the
 * SAME customer start another one immediately during the Finishing
 * wrap-up window, while every other case behaves exactly as before this
 * feature existed. "Preparing" is a separate, simpler story -- it's never
 * blocking at all, for anyone.
 */
class StationStartCTATest {
    private val ownRef = ActiveSessionRef(intentId = "pi-1", chargePointIdentifier = "CP-1", connectorId = 1)

    private fun minutesAgo(minutes: Double, from: Instant = Instant.now()): String =
        DateTimeFormatter.ISO_INSTANT.format(from.minus((minutes * 60_000).toLong(), ChronoUnit.MILLIS))

    // MARK: - No session-ownership signal at all (pre-existing behavior)

    @Test
    fun `no resumable ref falls back to ordinary available cta`() {
        val cta = StationStartCTA.resolve(resumableRef = null, availability = StationAvailability.AVAILABLE)
        assertEquals(StationStartCTA.Ordinary(blocked = false, blockedLabel = "Available now"), cta)
        assertEquals("Start charging", cta.label)
        assertFalse(cta.isBlocked)
    }

    @Test
    fun `no resumable ref falls back to ordinary blocked cta`() {
        for (availability in listOf(StationAvailability.IN_USE, StationAvailability.FINISHING, StationAvailability.RESERVED, StationAvailability.UNAVAILABLE)) {
            val cta = StationStartCTA.resolve(resumableRef = null, availability = availability)
            assertTrue("availability $availability must stay blocked with no own session", cta.isBlocked)
            assertEquals(availability.label, cta.label)
        }
    }

    // MARK: - Own session, genuinely still charging (not the wrap-up window)

    /** A driver resuming their own still-active charge must be routed
     * back to it -- offering a second, brand-new session on top of a
     * live one makes no sense (and the backend guard would refuse it
     * anyway). */
    @Test
    fun `own session while genuinely charging routes to view active session`() {
        val cta = StationStartCTA.resolve(resumableRef = ownRef, availability = StationAvailability.IN_USE)
        assertEquals(StationStartCTA.ViewActiveSession(ownRef), cta)
        assertEquals("View active session", cta.label)
        assertFalse(cta.isBlocked)
    }

    /** Even if the raw status happens to read available/unknown (e.g. a
     * stale/missing report) while this app still thinks it owns a session
     * here, resuming the known session takes priority over starting a
     * brand new, possibly-conflicting one. */
    @Test
    fun `own session with available or unknown status routes to view active session`() {
        for (availability in listOf(StationAvailability.AVAILABLE, StationAvailability.UNKNOWN)) {
            val cta = StationStartCTA.resolve(resumableRef = ownRef, availability = availability)
            assertEquals(StationStartCTA.ViewActiveSession(ownRef), cta)
        }
    }

    @Test
    fun `own session while reserved or unavailable routes to view active session`() {
        for (availability in listOf(StationAvailability.RESERVED, StationAvailability.UNAVAILABLE)) {
            val cta = StationStartCTA.resolve(resumableRef = ownRef, availability = availability)
            assertEquals(StationStartCTA.ViewActiveSession(ownRef), cta)
        }
    }

    // MARK: - Own session, Finishing wrap-up window (the ownership feature)

    /** The core ownership-exception behavior: the customer who just
     * stopped (or is stopping) a session on this exact charger+connector
     * can start a NEW one immediately while the connector still reports
     * "Finishing" -- e.g. the cable is still plugged in and they want to
     * charge again. */
    @Test
    fun `own session during finishing offers start another session`() {
        val cta = StationStartCTA.resolve(resumableRef = ownRef, availability = StationAvailability.FINISHING)
        assertEquals(StationStartCTA.StartAnotherSession, cta)
        assertEquals("Start another session", cta.label)
        assertFalse("the whole point is that this must NOT be disabled", cta.isBlocked)
    }

    // MARK: - "Preparing" -- always unblocked, for anyone, regardless of ownership

    /** Regression test for the "just awaiting the Start button" report:
     * Preparing means the connector is ready and waiting for a start
     * command, so it's never blocking -- own session pointer or not, this
     * takes the SAME view-active-session path as available/unknown, NOT
     * the ownership-specific start-another-session reserved for a
     * still-fresh Finishing report. */
    @Test
    fun `own session during preparing routes to view active session like available`() {
        val cta = StationStartCTA.resolve(resumableRef = ownRef, availability = StationAvailability.PREPARING)
        assertEquals(StationStartCTA.ViewActiveSession(ownRef), cta)
        assertFalse(cta.isBlocked)
    }

    /** The common case this was actually fixed for: NO local session
     * pointer at all (any driver, any device) plus a "Preparing"
     * connector (cable plugged in, nobody has hit Start yet) must offer a
     * plain, unblocked "Start charging". */
    @Test
    fun `preparing with no own session is unblocked`() {
        val cta = StationStartCTA.resolve(resumableRef = null, availability = StationAvailability.PREPARING)
        assertFalse(cta.isBlocked)
        assertEquals("Start charging", cta.label)
    }

    /** Unlike Finishing, Preparing's "unblocked" behavior does not depend
     * on staleness at all -- even a freshly-reported Preparing status
     * (seconds old) must stay unblocked, for any caller. */
    @Test
    fun `preparing stays unblocked regardless of how fresh the report is`() {
        val cta = StationStartCTA.resolve(
            resumableRef = null,
            availability = StationAvailability.PREPARING,
            statusAt = minutesAgo(0.01),
        )
        assertFalse(cta.isBlocked)
    }

    // MARK: - Staleness (mirrors the backend's own 10-minute allowance)

    /** Regression test for the live bug this was written for: a charger
     * stuck reporting "Finishing" for hours (a lost/never-sent follow-up
     * StatusNotification) must NOT leave the button disabled forever --
     * once the report is older than the staleness window, ANYONE (no
     * resumable ref needed) gets an ordinary, unblocked "Start charging",
     * exactly mirroring what the backend's own authorize guard would
     * already accept. */
    @Test
    fun `stale finishing with no own session unblocks for anyone`() {
        val staleTimestamp = minutesAgo(180.0) // way past the 10-minute window
        val cta = StationStartCTA.resolve(resumableRef = null, availability = StationAvailability.FINISHING, statusAt = staleTimestamp)
        assertFalse(cta.isBlocked)
        assertEquals("Start charging", cta.label)
    }

    /** A FRESH report (well under the window) must still block a
     * non-owning caller -- staleness is a real threshold, not an
     * unconditional bypass. */
    @Test
    fun `fresh finishing with no own session stays blocked`() {
        val freshTimestamp = minutesAgo(1.0)
        val cta = StationStartCTA.resolve(resumableRef = null, availability = StationAvailability.FINISHING, statusAt = freshTimestamp)
        assertTrue(cta.isBlocked)
        assertEquals("Finishing up", cta.label)
    }

    /** Missing/unparseable timestamp fails CLOSED -- never treated as
     * stale, same posture as the backend's own staleness check. */
    @Test
    fun `missing or unparseable timestamp never counts as stale`() {
        for (statusAt in listOf(null, "", "not-a-timestamp")) {
            val cta = StationStartCTA.resolve(resumableRef = null, availability = StationAvailability.FINISHING, statusAt = statusAt)
            assertTrue("statusAt $statusAt must not be treated as stale", cta.isBlocked)
        }
    }

    /** Non-transient statuses (a genuinely active charge, or a
     * safety/hardware state) never get the Finishing-only staleness
     * allowance either, exactly matching the backend's
     * `_TRANSIENT_BLOCKING_STATUSES` scope (Preparing isn't tested here --
     * it's unblocked unconditionally regardless of staleness, covered
     * separately above). */
    @Test
    fun `staleness never applies outside finishing`() {
        val staleTimestamp = minutesAgo(180.0)
        for (availability in listOf(StationAvailability.IN_USE, StationAvailability.RESERVED, StationAvailability.UNAVAILABLE)) {
            val cta = StationStartCTA.resolve(resumableRef = null, availability = availability, statusAt = staleTimestamp)
            assertTrue("$availability must stay blocked regardless of status age", cta.isBlocked)
        }
    }

    /** Staleness is checked BEFORE ownership -- once genuinely stale,
     * even this app's own resumable ref just gets the same plain "Start
     * charging" as anyone else, not the "Start another session" wording
     * meant for the fresh, ownership-specific window. */
    @Test
    fun `stale finishing with own session still just unblocks ordinarily`() {
        val staleTimestamp = minutesAgo(180.0)
        val cta = StationStartCTA.resolve(resumableRef = ownRef, availability = StationAvailability.FINISHING, statusAt = staleTimestamp)
        assertEquals(StationStartCTA.Ordinary(blocked = false, blockedLabel = StationAvailability.FINISHING.label), cta)
    }
}
