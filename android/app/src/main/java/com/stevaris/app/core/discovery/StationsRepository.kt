package com.stevaris.app.core.discovery

import com.stevaris.app.core.network.ApiService
import com.stevaris.app.core.network.apiCall
import com.stevaris.app.core.network.dto.Page
import com.stevaris.app.core.network.dto.Station
import kotlinx.serialization.json.Json
import javax.inject.Inject
import javax.inject.Singleton

/**
 * Minimal read-only wrapper over the two Discovery endpoints ported in
 * this Phase 3 slice (`GET /v1/stations`, `GET /v1/stations/{cp}`) --
 * the direct analogue of the discovery-related calls in `PaymentAPI.swift`.
 * [com.stevaris.app.features.discover.DiscoverScreen] is a list-only
 * placeholder for now; the map, connector picker, and
 * `StationStartCTA` decision engine are Phase 4 scope (see
 * `docs/ROADMAP.md`).
 */
@Singleton
class StationsRepository @Inject constructor(
    private val apiService: ApiService,
    private val json: Json,
) {
    suspend fun nearbyStations(
        lat: Double? = null,
        lng: Double? = null,
        radiusKm: Double? = null,
        connectorType: String? = null,
        availableOnly: Boolean = false,
        cursor: String? = null,
        limit: Int = 20,
    ): Page<Station> = apiCall(json) {
        apiService.stations(
            lat = lat,
            lng = lng,
            radiusKm = radiusKm,
            connectorType = connectorType,
            availableOnly = if (availableOnly) true else null,
            cursor = cursor,
            limit = limit,
        )
    }

    /** Map bounds, `min_lat,max_lat,min_lng,max_lng`. Same call the iOS dashboard uses. */
    suspend fun stationsInBbox(
        bbox: String,
        connectorType: String? = null,
        availableOnly: Boolean = false,
        cursor: String? = null,
        limit: Int = 50,
    ): Page<Station> = apiCall(json) {
        apiService.stations(
            bbox = bbox,
            connectorType = connectorType,
            availableOnly = if (availableOnly) true else null,
            cursor = cursor,
            limit = limit,
        )
    }

    suspend fun station(chargePointIdentifier: String): Station =
        apiCall(json) { apiService.station(chargePointIdentifier) }
}
