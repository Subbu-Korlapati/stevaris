package com.stevaris.app.core.common

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Direct port of `StevarisTests/MoneyFormattingTests.swift` -- mirrors
 * `tests/test_money.py`'s currency-exponent cases so this client-side
 * display formatter never silently drifts from `app/domain/money.py`'s
 * table.
 */
class MoneyTest {

    @Test
    fun `default exponent is two for EUR`() {
        assertEquals(2, Money.minorUnitExponent("EUR"))
    }

    @Test
    fun `zero-decimal currency exponent`() {
        assertEquals(0, Money.minorUnitExponent("JPY"))
        assertEquals(1500.0, Money.majorUnits(1500, "JPY"), 0.0)
    }

    @Test
    fun `three-decimal currency exponent`() {
        assertEquals(3, Money.minorUnitExponent("KWD"))
        assertEquals(1.5, Money.majorUnits(1500, "KWD"), 0.0)
    }

    @Test
    fun `EUR major units matches cents division`() {
        assertEquals(38.20, Money.majorUnits(3820, "EUR"), 0.001)
    }

    @Test
    fun `format includes major-unit digits for EUR`() {
        val formatted = Money.format(3820, "EUR")
        assertTrue("expected major-unit digits in $formatted", formatted.contains("38"))
    }

    @Test
    fun `minorUnitsFromMajor round-trips through majorUnits`() {
        // Mirrors a tariff's price-per-kWh (already major-unit, e.g. 0.35
        // EUR/kWh from price_per_kwh_e4 / 10000.0).
        assertEquals(35, Money.minorUnitsFromMajor(0.35, "EUR"))
        assertEquals(0.35, Money.majorUnits(35, "EUR"), 0.0001)
    }

    @Test
    fun `minorUnitsFromMajor respects zero-decimal currency`() {
        assertEquals(1500, Money.minorUnitsFromMajor(1500.0, "JPY"))
    }

    @Test
    fun `minorUnitsFromMajor rounds rather than truncates`() {
        // 0.355 EUR -> 35.5 cents, should round to 36 not truncate to 35.
        assertEquals(36, Money.minorUnitsFromMajor(0.355, "EUR"))
    }
}
