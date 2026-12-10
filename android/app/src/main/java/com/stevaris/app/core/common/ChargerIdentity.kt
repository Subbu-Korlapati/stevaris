package com.stevaris.app.core.common

/**
 * Client-side mirror of `app/domain/charger_identity.py`'s format check
 * (`^[A-Z][A-Z0-9]*_.+[PFC]$`, e.g. `STV_761206344P`) plus best-effort
 * extraction from a scanned QR payload. Ported 1:1 from
 * `Shared/ChargerIdentity.swift`.
 *
 * This is format-only, defense-in-depth validation for a fast "that doesn't
 * look right" message before ever calling the API -- `GET /v1/stations/{cp}`
 * (the backend, via `payment.charger_catalog`) remains the single source of
 * truth for whether an identity actually exists.
 */
object ChargerIdentity {
    private val pattern = Regex("^[A-Z][A-Z0-9]*_.+[PFC]$")

    fun looksValid(value: String): Boolean {
        if (value.isEmpty()) return false
        return pattern.matches(value)
    }

    data class Parsed(val chargePointIdentifier: String, val connectorId: Int?)

    /**
     * Extracts a (chargePointIdentifier, connectorId) pair from a scanned QR
     * payload. Supports two shapes:
     *  - a bare identifier, e.g. "STV_761206344P"
     *  - a URL whose path ends in `.../<identifier>` or
     *    `.../<identifier>/<connectorId>` (the ad-hoc QR web-checkout
     *    handoff shape)
     * Returns null if no path component looks like a valid identifier.
     */
    fun parse(scannedValue: String): Parsed? {
        val candidates: List<String> = runCatching {
            val uri = java.net.URI(scannedValue)
            if (uri.scheme != null && !uri.path.isNullOrEmpty()) {
                uri.path.split("/").filter { it.isNotEmpty() }
            } else {
                null
            }
        }.getOrNull() ?: listOf(scannedValue)

        candidates.forEachIndexed { index, component ->
            if (looksValid(component)) {
                val next = index + 1
                val connectorId = candidates.getOrNull(next)?.toIntOrNull()
                return Parsed(component, connectorId)
            }
        }
        return null
    }

    /**
     * Last letter of a payment identity: F fleet, P public, C commercial.
     * Display only. Visibility and price still come from the server.
     */
    enum class UnitKind(val tag: String, val title: String) {
        FLEET("F", "Fleet"),
        PUBLIC("P", "Public"),
        COMMERCIAL("C", "Commercial"),
        ;

        companion object {
            fun from(identifier: String): UnitKind? {
                if (!ChargerIdentity.looksValid(identifier)) return null
                val suffix = identifier.last().toString()
                return entries.firstOrNull { it.tag == suffix }
            }

            /** Server classification wins. A preserved native id still badges F when it is a fleet charger. */
            fun from(identifier: String, deploymentType: String?): UnitKind? {
                return when (deploymentType?.lowercase()) {
                    "fleet" -> FLEET
                    "public" -> PUBLIC
                    "commercial" -> COMMERCIAL
                    else -> from(identifier)
                }
            }
        }
    }
}
