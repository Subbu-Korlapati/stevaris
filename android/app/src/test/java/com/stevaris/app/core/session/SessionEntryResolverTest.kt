package com.stevaris.app.core.session

import com.stevaris.app.core.network.ApiError
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.IOException

/**
 * Port of the iOS cases in `SessionEntryResolverTests.swift`. A recreated
 * session screen (tab switch disposes the Discover back stack) must resume
 * the stored session instead of loading a new quote.
 */
class SessionEntryResolverTest {
    private val stored = ActiveSessionRef("pi-1", "STV_CP1P", 1)

    @Test
    fun `polling the same session keeps the live screen`() {
        val entry = SessionEntryResolver.resolve(
            SessionEntryResolver.PhaseKind.Active, "STV_CP1P", 1, stored, "pi-1", true,
        )
        assertEquals(SessionEntry.Keep, entry)
    }

    @Test
    fun `fresh screen with a stored session resumes`() {
        val entry = SessionEntryResolver.resolve(
            SessionEntryResolver.PhaseKind.Estimating, "STV_CP1P", 1, stored, null, false,
        )
        assertEquals(SessionEntry.Resume, entry)
    }

    @Test
    fun `quote is replaced when a session is already stored`() {
        val entry = SessionEntryResolver.resolve(
            SessionEntryResolver.PhaseKind.Reviewing, "STV_CP1P", 1, stored, null, false,
        )
        assertEquals(SessionEntry.Resume, entry)
    }

    @Test
    fun `quote with no session stays put`() {
        val entry = SessionEntryResolver.resolve(
            SessionEntryResolver.PhaseKind.Reviewing, "STV_CP1P", 1, null, null, false,
        )
        assertEquals(SessionEntry.Keep, entry)
    }

    @Test
    fun `first visit loads an estimate`() {
        val entry = SessionEntryResolver.resolve(
            SessionEntryResolver.PhaseKind.Estimating, "STV_CP1P", 1, null, null, false,
        )
        assertEquals(SessionEntry.LoadEstimate, entry)
    }

    @Test
    fun `dead poll reattaches`() {
        val entry = SessionEntryResolver.resolve(
            SessionEntryResolver.PhaseKind.Active, "STV_CP1P", 1, stored, "pi-1", false,
        )
        assertEquals(SessionEntry.Resume, entry)
    }

    @Test
    fun `different charger does not steal the stored session`() {
        val entry = SessionEntryResolver.resolve(
            SessionEntryResolver.PhaseKind.Estimating, "OTHER", 1, stored, null, false,
        )
        assertEquals(SessionEntry.LoadEstimate, entry)
    }

    @Test
    fun `transport canceled is not a session failure`() {
        assertTrue(ApiError.Transport(IOException("Canceled")).isBenignCancellation())
        assertTrue(ApiError.Transport(IOException("cancelled")).isBenignCancellation())
    }

    @Test
    fun `a dropped connection is not a failed charge`() {
        assertTrue(ApiError.Transport(IOException("connection reset")).isTransientConnection())
        assertTrue(ApiError.Transport(IOException("timeout")).isTransientConnection())
        assertFalse(ApiError.Transport(IOException("Canceled")).isTransientConnection())
        assertFalse(ApiError.Api(500, "unavailable", "The network connection was lost.", null).isTransientConnection())
    }

    @Test
    fun `api message cancelled is a real error`() {
        assertFalse(ApiError.Api(409, "conflict", "cancelled", null).isBenignCancellation())
        assertFalse(ApiError.Transport(IOException("timeout")).isBenignCancellation())
    }
}
