package com.stevaris.app.core.common

/**
 * Optional, guidance-only connector-compatibility check between a saved
 * vehicle and a station's connector list. Ported 1:1 from
 * `Shared/ConnectorCompatibility.swift`. Never gates charging -- see
 * `StationDetailScreen`'s use of this.
 */
object ConnectorCompatibility {
    /**
     * True when the vehicle's connector type doesn't loosely match ANY of
     * the station's connectors. Deliberately a case-insensitive substring
     * match (not `==`) since OCPP connector "type" strings and this app's
     * `Type1`/`Type2` vocabulary aren't a formally shared enum --
     * under-flagging a real mismatch is far cheaper than a false
     * "incompatible" on a station whose catalog data is just formatted
     * slightly differently.
     */
    fun isMismatched(vehicleConnectorType: String?, stationConnectorTypes: List<String?>): Boolean {
        if (vehicleConnectorType.isNullOrEmpty() || stationConnectorTypes.isEmpty()) return false
        // A null station connector type counts as a trivial match (same as
        // the Swift `guard let type else { return true }` branch) -- under-
        // flagging is the deliberate bias here, see the doc comment above.
        return stationConnectorTypes.none { type ->
            type == null || type.contains(vehicleConnectorType, ignoreCase = true)
        }
    }
}
