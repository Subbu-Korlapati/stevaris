package com.stevaris.app.core.discovery

import com.stevaris.app.core.common.ChargerIdentity
import com.stevaris.app.core.common.StationAvailability
import com.stevaris.app.core.network.dto.ChargingHistoryItem
import com.stevaris.app.core.network.dto.Station
import kotlin.math.round

/**
 * One map place. Chargers that share a place name and sit on the same spot
 * are one pin, even when some catalog rows were never given a site id.
 * Nesta Self Storage is that case: two fleet units and one public unit
 * share the name and coordinates, but only the public unit has a site id.
 * Ported from `MapSiteGrouping.swift`.
 */
data class MapPlace(
    val id: String,
    val title: String,
    val latitude: Double,
    val longitude: Double,
    val stations: List<Station>,
) {
    val displayTitle: String
        get() {
            val named = stations.firstNotNullOfOrNull { station ->
                val trimmed = (station.site?.name ?: station.siteName)?.trim().orEmpty()
                trimmed.ifEmpty { null }
            }
            if (named != null) return named
            val address = stations.firstNotNullOfOrNull { station ->
                station.address?.trim()?.takeIf { it.isNotEmpty() }
            }
            return address?.substringBefore(",") ?: "Charging point"
        }

    val statusLine: String
        get() = if (stations.size <= 1) {
            stations.firstOrNull()?.availability?.label ?: "Status unknown"
        } else {
            "$freeCount of ${stations.size} available"
        }

    val pinAvailability: StationAvailability
        get() = if (stations.any { it.availability == StationAvailability.AVAILABLE || it.availability == StationAvailability.PREPARING }) {
            StationAvailability.AVAILABLE
        } else {
            stations.firstOrNull()?.availability ?: StationAvailability.UNKNOWN
        }

    val nearestDistanceKm: Double?
        get() = stations.mapNotNull { it.distanceKm }.minOrNull()

    private val freeCount: Int
        get() = stations.count {
            it.availability == StationAvailability.AVAILABLE || it.availability == StationAvailability.PREPARING
        }
}

object MapSiteGrouping {
    fun pins(stations: List<Station>): List<MapPlace> {
        val located = stations.filter { it.latitude != null && it.longitude != null }
        return located.groupBy { groupKey(it) }.mapNotNull { (key, members) ->
            val latitudes = members.mapNotNull { it.latitude }
            val longitudes = members.mapNotNull { it.longitude }
            if (latitudes.isEmpty() || longitudes.isEmpty()) return@mapNotNull null
            MapPlace(
                id = key,
                title = members.firstNotNullOfOrNull { placeName(it) } ?: "Charging point",
                latitude = latitudes.average(),
                longitude = longitudes.average(),
                stations = members.sortedWith(
                    compareBy<Station> { ChargerIdentity.UnitKind.from(it.chargePointIdentifier)?.tag ?: "Z" }
                        .thenBy { it.chargePointIdentifier },
                ),
            )
        }.sortedBy { it.nearestDistanceKm ?: Double.MAX_VALUE }
    }

    fun deduped(stations: List<Station>): List<Station> {
        val seen = LinkedHashSet<String>()
        return stations.filter { seen.add(it.chargePointIdentifier) }
    }

    /** Newest history first. One row per charger, capped. Same rule as `MapSiteGrouping.recentChargePoints`. */
    fun recentChargePoints(
        items: List<ChargingHistoryItem>,
        limit: Int = 3,
    ): List<String> {
        val seen = LinkedHashSet<String>()
        val ordered = ArrayList<String>(limit)
        for (item in items) {
            val identifier = item.chargePointIdentifier ?: continue
            if (!seen.add(identifier)) continue
            ordered += identifier
            if (ordered.size == limit) break
        }
        return ordered
    }

    private fun groupKey(station: Station): String {
        val name = placeName(station)
        val lat = station.latitude
        val lng = station.longitude
        if (name != null && lat != null && lng != null) {
            val qLat = round(lat * 1000.0) / 1000.0
            val qLng = round(lng * 1000.0) / 1000.0
            return "place:${name.lowercase()}|$qLat|$qLng"
        }
        val siteId = station.site?.id
        if (!siteId.isNullOrEmpty()) return "site:$siteId"
        return "charger:${station.chargePointIdentifier}"
    }

    private fun placeName(station: Station): String? {
        val raw = station.site?.name ?: station.siteName
        val trimmed = raw?.trim().orEmpty()
        return trimmed.ifEmpty { null }
    }
}
