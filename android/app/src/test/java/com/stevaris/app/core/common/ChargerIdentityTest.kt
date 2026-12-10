package com.stevaris.app.core.common

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Direct port of `StevarisTests/ChargerIdentityTests.swift` -- mirrors
 * `app/domain/charger_identity.py`'s `PAYMENT_ID_PATTERN`
 * (`^[A-Z][A-Z0-9]*_.+[PFC]$`) plus the QR-payload extraction
 * `ChargerResolveViewModel`/its Android equivalent relies on before ever
 * calling the API.
 */
class ChargerIdentityTest {

    @Test
    fun `looksValid accepts real examples`() {
        assertTrue(ChargerIdentity.looksValid("STV_761206344P"))
        assertTrue(ChargerIdentity.looksValid("STV_CP1P"))
        assertTrue(ChargerIdentity.looksValid("ABC123_stationF"))
    }

    @Test
    fun `looksValid rejects malformed values`() {
        assertFalse(ChargerIdentity.looksValid(""))
        assertFalse(ChargerIdentity.looksValid("no-underscore-or-suffix"))
        assertFalse(ChargerIdentity.looksValid("abc_lowercaseprefix1P")) // must start [A-Z]
        assertFalse(ChargerIdentity.looksValid("STV_missing-suffix")) // must end P/F/C
    }

    @Test
    fun `parse accepts a bare identifier`() {
        val parsed = ChargerIdentity.parse("STV_CP1P")
        assertEquals("STV_CP1P", parsed?.chargePointIdentifier)
        assertNull(parsed?.connectorId)
    }

    @Test
    fun `parse extracts identifier and connector from a URL`() {
        val parsed = ChargerIdentity.parse("https://pay.stevaris.app/adhoc/STV_CP1P/1")
        assertEquals("STV_CP1P", parsed?.chargePointIdentifier)
        assertEquals(1, parsed?.connectorId)
    }

    @Test
    fun `parse extracts identifier from a URL with no connector suffix`() {
        val parsed = ChargerIdentity.parse("https://pay.stevaris.app/stations/STV_CP1P")
        assertEquals("STV_CP1P", parsed?.chargePointIdentifier)
        assertNull(parsed?.connectorId)
    }

    @Test
    fun `parse returns null for garbage`() {
        assertNull(ChargerIdentity.parse("not a charger code at all"))
        assertNull(ChargerIdentity.parse("https://example.com/totally/unrelated"))
    }
}
