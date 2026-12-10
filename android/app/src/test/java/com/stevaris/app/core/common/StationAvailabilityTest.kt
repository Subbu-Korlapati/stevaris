package com.stevaris.app.core.common

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Covers [StationAvailability]'s mapping of `Station.liveStatus` (the real
 * OCPP `ChargePointStatus` vocabulary) to a driver-facing label -- 1:1
 * port of `StevarisTests/StationAvailabilityTests.swift`'s cases. Fixes/
 * locks in the bug this type replaced: naive lowercase literals like
 * `"available"`/`"occupied"` never actually occur in a real backend
 * response, so a naive switch would have silently fallen through to
 * "unknown" for both.
 */
class StationAvailabilityTest {

    @Test
    fun `available maps to Available now`() {
        assertEquals("Available now", StationAvailability.from("Available").label)
    }

    @Test
    fun `matching is case insensitive`() {
        assertEquals("Available now", StationAvailability.from("AVAILABLE").label)
        assertEquals("Available now", StationAvailability.from("available").label)
    }

    @Test
    fun `charging and suspended map to In use`() {
        for (status in listOf("Charging", "SuspendedEV", "SuspendedEVSE")) {
            assertEquals("status: $status", "In use", StationAvailability.from(status).label)
        }
    }

    @Test
    fun `preparing maps to Preparing`() {
        assertEquals("Preparing", StationAvailability.from("Preparing").label)
    }

    /** Regression test: "Finishing" (session stopped, connector still
     * occupied) must NOT collapse into "Preparing" (about to start a new
     * session) -- those are opposite ends of a session. */
    @Test
    fun `finishing maps to its own distinct label`() {
        val availability = StationAvailability.from("Finishing")
        assertEquals("Finishing up", availability.label)
        assertNotEquals(availability.label, StationAvailability.from("Preparing").label)
    }

    /** "Reserved" (held for someone else) is also its own case for the
     * same reason -- it doesn't mean "about to free up on its own"
     * either. */
    @Test
    fun `reserved maps to its own distinct label`() {
        val availability = StationAvailability.from("Reserved")
        assertEquals("Reserved", availability.label)
        assertNotEquals(availability.label, StationAvailability.from("Preparing").label)
    }

    @Test
    fun `faulted and unavailable map to Unavailable`() {
        for (status in listOf("Faulted", "Unavailable")) {
            assertEquals("status: $status", "Unavailable", StationAvailability.from(status).label)
        }
    }

    @Test
    fun `unrecognized or missing status maps to unknown`() {
        assertEquals("Status unknown", StationAvailability.from("SomethingNew").label)
        assertEquals("Status unknown", StationAvailability.from(null).label)
    }

    // The old bug, locked in as a regression test: neither of these
    // lowercase strings is a real OCPP status, so a naive `when (status)`
    // would have silently fallen through to "unknown" for BOTH -- the
    // case-insensitive match against the real vocabulary must not do that.
    @Test
    fun `lowercase legacy strings still resolve via case insensitive match`() {
        assertEquals("Available now", StationAvailability.from("available").label)
        assertNotEquals(
            "\"occupied\" was never a real OCPP status -- it must resolve to unknown, not silently match \"in use\"",
            "In use",
            StationAvailability.from("occupied").label,
        )
    }

    // MARK: - allowsNewSession (StationDetailScreen's "Start charging" CTA gate)

    /** Regression test for the bug where the CTA showed enabled even
     * while the charger was already mid-session -- every status that
     * means "occupied/reserved/faulted by someone else" must refuse to
     * invite a new session. "Preparing" is deliberately NOT in this
     * list. */
    @Test
    fun `only genuinely occupied statuses block new session`() {
        for (status in listOf("Charging", "SuspendedEV", "SuspendedEVSE", "Finishing", "Reserved", "Faulted", "Unavailable")) {
            assertFalse("status $status must block a new session", StationAvailability.from(status).allowsNewSession)
        }
        assertTrue(StationAvailability.from("Available").allowsNewSession)
        assertTrue(StationAvailability.from(null).allowsNewSession)
        assertTrue(StationAvailability.from("SomethingNew").allowsNewSession)
    }

    /** Regression test for the "just awaiting the Start button" report:
     * "Preparing" means the connector is READY and waiting for a
     * StartTransaction trigger -- it must allow a new session exactly
     * like "Available" does. */
    @Test
    fun `preparing allows new session`() {
        assertTrue(StationAvailability.from("Preparing").allowsNewSession)
    }

    // MARK: - OFFLINE (STV_761206344P, 2026-09-09)
    //
    // The charger had been off the network for ~24h while the backend still
    // served its last StatusNotification ("Available"), because OCPP has no
    // disconnect message. The app showed a green "Available now" pin with an
    // enabled "Start charging" button. The backend now synthesises
    // `live_status: "Offline"` (migration 0038) and these lock in the
    // client's half of that fix.

    @Test
    fun `offline maps to its own distinct label`() {
        val availability = StationAvailability.from("Offline")
        assertEquals(StationAvailability.OFFLINE, availability)
        assertEquals("Offline", availability.label)
        // Must NOT be confused with a charger that is present and reporting
        // itself out of service -- different situation, different advice.
        assertNotEquals(availability.label, StationAvailability.from("Unavailable").label)
        // And above all it must not still read as available.
        assertNotEquals(availability.label, StationAvailability.from("Available").label)
    }

    @Test
    fun `offline blocks a new session`() {
        assertFalse(StationAvailability.from("Offline").allowsNewSession)
    }

    @Test
    fun `offline carries an explanatory detail line`() {
        assertTrue(StationAvailability.from("Offline").detail!!.contains("isn't connected"))
        assertEquals(null, StationAvailability.from("Available").detail)
    }

    /** `is_online = false` must win even when `live_status` still carries a
     * stale "Available" -- the case where the response came from a backend
     * that exposes the flag but hasn't been updated to subordinate
     * `live_status` to connectivity. */
    @Test
    fun `is online flag overrides a stale available status`() {
        val availability = StationAvailability.from("Available", isOnline = false)
        assertEquals(StationAvailability.OFFLINE, availability)
        assertFalse(availability.allowsNewSession)
    }

    @Test
    fun `is online flag absent or true falls back to the status label`() {
        assertEquals(StationAvailability.AVAILABLE, StationAvailability.from("Available", null))
        assertEquals(StationAvailability.AVAILABLE, StationAvailability.from("Available", true))
        assertEquals(StationAvailability.IN_USE, StationAvailability.from("Charging", true))
    }
}
