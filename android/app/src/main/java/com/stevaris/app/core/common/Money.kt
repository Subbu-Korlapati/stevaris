package com.stevaris.app.core.common

import java.math.BigDecimal
import java.math.RoundingMode
import java.text.NumberFormat
import java.util.Currency
import java.util.Locale
import kotlin.math.pow

/**
 * Client-side mirror of `app/domain/money.py`'s ISO-4217 minor-unit table.
 *
 * Ported 1:1 from `Shared/Money.swift`. The backend is the SOURCE OF TRUTH
 * for money math (this app never computes a charge amount itself -- every
 * price/hold/total comes from an API response already in minor units).
 * This exists purely to FORMAT a minor-units integer for display
 * consistently with the backend's own `money.format_amount`, and to stay
 * correct for zero-decimal (JPY) / three-decimal (KWD) currencies once a
 * non-EUR market goes live (see `app/domain/markets.py`).
 *
 * Keep this table's keys in sync with `_MINOR_UNIT_EXPONENTS` in
 * `app/domain/money.py` if that ever changes.
 */
object Money {
    private val zeroDecimalCurrencies = setOf(
        "BIF", "CLP", "DJF", "GNF", "ISK", "JPY", "KMF", "KRW", "PYG",
        "RWF", "UGX", "VND", "VUV", "XAF", "XOF", "XPF",
    )
    private val threeDecimalCurrencies = setOf(
        "BHD", "IQD", "JOD", "KWD", "LYD", "OMR", "TND",
    )

    fun minorUnitExponent(currency: String): Int {
        val code = currency.uppercase(Locale.ROOT)
        return when {
            zeroDecimalCurrencies.contains(code) -> 0
            threeDecimalCurrencies.contains(code) -> 3
            else -> 2
        }
    }

    /** e.g. `format(3820, "EUR") == "€38.20"`, `format(1500, "JPY") == "¥1,500"`. */
    fun format(minorUnits: Int, currency: String): String {
        val exponent = minorUnitExponent(currency)
        val majorValue = BigDecimal(minorUnits).movePointLeft(exponent)
        val code = currency.uppercase(Locale.ROOT)
        return try {
            val formatter = NumberFormat.getCurrencyInstance(Locale.getDefault()).apply {
                this.currency = Currency.getInstance(code)
                minimumFractionDigits = exponent
                maximumFractionDigits = exponent
            }
            formatter.format(majorValue)
        } catch (e: IllegalArgumentException) {
            // Unknown/unsupported ISO code for this JVM's Currency table --
            // fall back to a plain numeric label rather than crash, same
            // spirit as the iOS NumberFormatter fallback.
            "%,.${exponent}f %s".format(Locale.getDefault(), majorValue, code)
        }
    }

    fun majorUnits(minorUnits: Int, currency: String): Double =
        minorUnits / 10.0.pow(minorUnitExponent(currency))

    /**
     * Inverse of [majorUnits] -- for the rare display case where the API
     * hands back an already-major-unit value (e.g. a tariff's per-kWh price
     * quoted as a decimal) that still needs to go through [format]'s
     * minor-units signature. Rounds to the nearest minor unit rather than
     * truncating.
     *
     * Built from [Double.toString] (the shortest decimal literal that
     * round-trips to the given double), not `BigDecimal(Double)`'s exact
     * binary expansion -- this matches the "0.355 EUR rounds to 36 cents,
     * not 35" intent a human/test author means by that literal, avoiding a
     * class of binary-floating-point-adjacent surprises `BigDecimal(Double)`
     * would otherwise introduce right at the `x.xx5` rounding boundary.
     */
    fun minorUnitsFromMajor(value: Double, currency: String): Int =
        BigDecimal(value.toString())
            .movePointRight(minorUnitExponent(currency))
            .setScale(0, RoundingMode.HALF_UP)
            .toInt()
}
