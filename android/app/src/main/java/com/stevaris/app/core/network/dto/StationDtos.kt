package com.stevaris.app.core.network.dto

import com.stevaris.app.core.common.StationAvailability
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** `app/api/pagination.py::page_response()` -> `{"items": [...], "next_cursor": str|null}`. */
@Serializable
data class Page<T>(
    val items: List<T> = emptyList(),
    @SerialName("next_cursor") val nextCursor: String? = null,
)

/** `app/api/routes_discovery.py::_station()` per-connector entry. */
@Serializable
data class StationConnector(
    @SerialName("connector_id") val connectorId: Int? = null,
    val type: String? = null,
    @SerialName("max_power_kw") val maxPowerKw: Double? = null,
    val status: String = "unknown",
    @SerialName("status_at") val statusAt: String? = null,
)

/** Only present on `GET /v1/stations/{cp}` (station detail), absent on list rows. */
@Serializable
data class TariffSummary(
    val currency: String,
    @SerialName("price_per_kwh") val pricePerKwh: Double,
    @SerialName("session_fee_cents") val sessionFeeCents: Int,
)

/**
 * `payment.charger_catalog.opening_hours` (`app/api/schemas.py::OpeningHours`)
 * -- either `{"is_24_7": true}` or `{"is_24_7": false, "hours": {"mon":
 * "08:00-22:00", ...}}`. `hours` keys are lowercase 3-letter day codes
 * (mon..sun); absent/null means "unknown/not entered yet", distinct from
 * `is24x7 == false` with no hours. Ported 1:1 from
 * `Shared/APIModels.swift`'s `OpeningHours` for `ArrivalModeScreen`.
 */
@Serializable
data class OpeningHours(
    @SerialName("is_24_7") val is24x7: Boolean = false,
    val hours: Map<String, String>? = null,
) {
    /** Days in a stable display order, paired with their hours string --
     * `Map` has no guaranteed iteration order, same reason the Swift side
     * has its own `orderedHours` computed property. */
    val orderedHours: List<OpeningHoursEntry>
        get() = hours?.let { h -> dayOrder.mapNotNull { day -> h[day]?.let { OpeningHoursEntry(day, dayLabels.getValue(day), it) } } }
            ?: emptyList()

    companion object {
        val dayOrder = listOf("mon", "tue", "wed", "thu", "fri", "sat", "sun")
        val dayLabels = mapOf(
            "mon" to "Monday", "tue" to "Tuesday", "wed" to "Wednesday", "thu" to "Thursday",
            "fri" to "Friday", "sat" to "Saturday", "sun" to "Sunday",
        )
    }
}

data class OpeningHoursEntry(val day: String, val label: String, val value: String)

/**
 * `payment.sites` row nested onto a station -- Phase 4 (Discovery feature)
 * scope, ported ahead of time here since it's part of the same `Station`
 * response shape. See `Shared/APIModels.swift`'s `StationSite` for the
 * exact backend field list.
 */
@Serializable
data class StationSite(
    val id: String? = null,
    @SerialName("external_site_id") val externalSiteId: String? = null,
    val name: String? = null,
    @SerialName("photo_urls") val photoUrls: List<String> = emptyList(),
    val amenities: List<String> = emptyList(),
    @SerialName("opening_hours") val openingHours: OpeningHours? = null,
    @SerialName("access_notes") val accessNotes: String? = null,
    @SerialName("connectors_available") val connectorsAvailable: Int? = null,
    @SerialName("connectors_total") val connectorsTotal: Int? = null,
    @SerialName("geofence_radius_m") val geofenceRadiusM: Int? = null,
)

/** `GET /v1/stations` list item / `GET /v1/stations/{cp}` base shape. */
@Serializable
data class Station(
    @SerialName("charge_point_identifier") val chargePointIdentifier: String,
    @SerialName("deployment_type") val deploymentType: String? = null,
    @SerialName("stall_label") val stallLabel: String? = null,
    @SerialName("site_name") val siteName: String? = null,
    val address: String? = null,
    val latitude: Double? = null,
    val longitude: Double? = null,
    @SerialName("location_type") val locationType: String? = null,
    @SerialName("max_power_kw") val maxPowerKw: Double? = null,
    val connectors: List<StationConnector> = emptyList(),
    @SerialName("live_status") val liveStatus: String = "unknown",
    @SerialName("live_status_at") val liveStatusAt: String? = null,
    @SerialName("distance_km") val distanceKm: Double? = null,
    val tariff: TariffSummary? = null,
    @SerialName("photo_urls") val photoUrls: List<String> = emptyList(),
    val amenities: List<String> = emptyList(),
    @SerialName("opening_hours") val openingHours: OpeningHours? = null,
    @SerialName("access_notes") val accessNotes: String? = null,
    @SerialName("confidence_score") val confidenceScore: Double? = null,
    @SerialName("confidence_sample_size") val confidenceSampleSize: Int? = null,
    @SerialName("geofence_radius_m") val geofenceRadiusM: Int? = null,
    val site: StationSite? = null,

    // Connectivity (backend migration 0038) -- whether the charger is on the
    // network at all, which [liveStatus] alone could never express: OCPP has
    // no disconnect message, so a charger's last StatusNotification was
    // served indefinitely after it dropped off. `STV_761206344P` was
    // published as "Available" for ~24h that way. [liveStatus] above now
    // already reads "Offline" in that case; these are the explicit,
    // additive signals.
    //
    // Nullable/defaulted so an older cached response (or a pre-0038
    // backend) still decodes -- null means "not reported", handled
    // permissively by `StationAvailability.from(liveStatus, isOnline)`.
    @SerialName("is_online") val isOnline: Boolean? = null,
    /** null = the connectivity feed has never observed this charger (a
     * normal state, not an error); otherwise "online"/"offline". */
    @SerialName("connectivity_status") val connectivityStatus: String? = null,
    /** Last moment the platform could confirm this charger was alive. */
    @SerialName("last_seen_at") val lastSeenAt: String? = null,
    /** The backend's single verdict on "can a session start here right
     * now" (reachable AND not already occupied/faulted). Prefer this over
     * re-deriving the status vocabulary client-side -- that duplication is
     * how the app's gating drifted out of sync with the backend's before. */
    val operational: Boolean? = null,
    /** The raw OCPP status underneath an "Offline" [liveStatus], for
     * diagnostics/support surfaces only -- never for driver-facing gating. */
    @SerialName("raw_live_status") val rawLiveStatus: String? = null,
) {
    /** Resolved driver-facing availability, connectivity included. */
    val availability: StationAvailability
        get() = StationAvailability.from(liveStatus, isOnline)
}

/**
 * `GET /v1/sessions/{id}` (app/api/routes_payments.py::get_session) --
 * returns the raw `payment.payment_intents` row, decoded permissively
 * (many DB-only columns, e.g. `psp_provider_id`, are ignored). Direct port
 * of `APIModels.swift`'s `SessionStatus`. Also reused verbatim by
 * `GET /v1/sessions/active` (below), which returns the exact same shape.
 */
@Serializable
data class SessionStatus(
    val id: String,
    val status: String,
    @SerialName("charge_point_identifier") val chargePointIdentifier: String? = null,
    @SerialName("connector_id") val connectorId: Int? = null,
    @SerialName("amount_authorized") val amountAuthorized: Int? = null,
    @SerialName("amount_captured") val amountCaptured: Int? = null,
    val currency: String? = null,
    @SerialName("id_tag") val idTag: String? = null,
    @SerialName("correlation_id") val correlationId: String? = null,
    @SerialName("transaction_id") val transactionId: Int? = null,
    @SerialName("created_at") val createdAt: String? = null,
    @SerialName("authorized_at") val authorizedAt: String? = null,
    @SerialName("captured_at") val capturedAt: String? = null,
    @SerialName("expires_at") val expiresAt: String? = null,
)

/** `GET /v1/sessions/active`. */
@Serializable
data class ActiveSessionResponse(
    val active: Boolean = false,
    val session: SessionStatus? = null,
)
