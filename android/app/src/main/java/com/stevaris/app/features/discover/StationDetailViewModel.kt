package com.stevaris.app.features.discover

import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.stevaris.app.core.common.ConnectorCompatibility
import com.stevaris.app.core.common.StationAvailability
import com.stevaris.app.core.common.StationStartCTA
import com.stevaris.app.core.discovery.StationsRepository
import com.stevaris.app.core.vehicles.VehicleRepository
import com.stevaris.app.core.network.ApiError
import com.stevaris.app.core.network.dto.Station
import com.stevaris.app.core.network.dto.StationConnector
import com.stevaris.app.core.session.ActiveSessionRef
import com.stevaris.app.core.session.ActiveSessionStore
import com.stevaris.app.features.onboarding.userMessage
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import javax.inject.Inject

/**
 * Backs `StationDetailScreen` -- direct analogue of
 * `StationDetailViewModel.swift` (station fetch) plus the connector-
 * selection/CTA-resolution logic that lives inline in
 * `StationDetailView.swift`'s `body` there. Kept as reactive [StateFlow]s
 * (combined via [cta]) rather than recomputed inline in the Composable, to
 * match this app's "ViewModel exposes state, screen only renders it"
 * convention (`docs/ARCHITECTURE.md` §2).
 *
 * The default-vehicle connector-mismatch hint matches
 * `StationDetailView.swift`. It never blocks the start button.
 */
@HiltViewModel
class StationDetailViewModel @Inject constructor(
    savedStateHandle: SavedStateHandle,
    private val stationsRepository: StationsRepository,
    private val vehicleRepository: VehicleRepository,
    private val activeSessionStore: ActiveSessionStore,
) : ViewModel() {

    val chargePointIdentifier: String = checkNotNull(savedStateHandle["chargePointIdentifier"])

    private val _uiState = MutableStateFlow<StationLoadState>(StationLoadState.Loading)
    val uiState: StateFlow<StationLoadState> = _uiState.asStateFlow()

    private val _selectedConnectorId = MutableStateFlow<Int?>(null)
    val selectedConnectorId: StateFlow<Int?> = _selectedConnectorId.asStateFlow()

    /** Guidance only. Null when there is no default vehicle or the connector fits. */
    private val _mismatchMessage = MutableStateFlow<String?>(null)
    val mismatchMessage: StateFlow<String?> = _mismatchMessage.asStateFlow()

    /** This app's own resume pointer, loaded once (best-effort, see
     * [ActiveSessionStore]'s doc comment) -- Session lifecycle
     * (`docs/ROADMAP.md` Phase 4 slice 4) is what actually populates this
     * via `save()`; nothing does yet, so this resolves to `null` until
     * that slice lands, which is the correct, honest state for a build
     * with no session flow wired up. */
    private val _resumableRef = MutableStateFlow<ActiveSessionRef?>(null)

    /** The primary button's label/enabled state, `null` while the station
     * itself hasn't loaded yet. See [StationStartCTA] for the full
     * resolution rules. */
    val cta: StateFlow<StationStartCTA?> = combine(uiState, selectedConnectorId, _resumableRef) { state, connectorId, ref ->
        val station = (state as? StationLoadState.Loaded)?.station ?: return@combine null
        val connector = resolveSelectedConnector(station, connectorId)
        val availability = connectorAvailability(connector, station)
        val statusAt = connectorAvailabilityTimestamp(connector, station)
        val scopedRef = ref?.takeIf { it.chargePointIdentifier == chargePointIdentifier }
            ?.takeIf { it.connectorId == null || connector?.connectorId == null || it.connectorId == connector.connectorId }
        StationStartCTA.resolve(resumableRef = scopedRef, availability = availability, statusAt = statusAt)
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), null)

    init {
        load()
        viewModelScope.launch { _resumableRef.value = activeSessionStore.current() }
    }

    fun load() {
        _uiState.value = StationLoadState.Loading
        viewModelScope.launch {
            try {
                val station = stationsRepository.station(chargePointIdentifier)
                _uiState.value = StationLoadState.Loaded(station)
                _mismatchMessage.value = mismatchFor(station)
            } catch (e: ApiError) {
                _uiState.value = StationLoadState.Error(e.userMessage())
            }
        }
    }

    private suspend fun mismatchFor(station: Station): String? {
        val vehicle = runCatching { vehicleRepository.list() }.getOrNull()
            ?.firstOrNull { it.isDefault }
            ?: return null
        val mismatched = ConnectorCompatibility.isMismatched(
            vehicleConnectorType = vehicle.connectorType,
            stationConnectorTypes = station.connectors.map { it.type },
        )
        if (!mismatched) return null
        val connector = vehicle.connectorType ?: "vehicle"
        return "This station's connectors may not match your $connector's connector. Double-check before you drive over."
    }

    /** Only meaningful once the station has more than one connector. */
    fun selectConnector(id: Int) {
        _selectedConnectorId.value = id
    }

    /** The connector to render/act on -- the driver's explicit pick if
     * one has been made, else the first connector (unchanged
     * single-connector behaviour, and a sane default for a
     * multi-connector station the driver hasn't picked from yet). */
    fun selectedConnector(station: Station): StationConnector? =
        resolveSelectedConnector(station, selectedConnectorId.value)

    private fun resolveSelectedConnector(station: Station, connectorId: Int?): StationConnector? =
        connectorId?.let { id -> station.connectors.firstOrNull { it.connectorId == id } }
            ?: station.connectors.firstOrNull()

    /** A connector's OWN live status (`payment.connector_status`) wins
     * whenever it's actually known; only falls back to the coarser
     * charge-point-level `station.liveStatus` when that connector has
     * never reported one of its own (`"unknown"`, the backend's default
     * for an unreported connector). This is what lets a multi-connector
     * station's OTHER, genuinely free connectors stay startable even
     * while one is busy. */
    fun connectorAvailability(connector: StationConnector?, station: Station): StationAvailability {
        val status = connector?.status
        return if (status != null && status.lowercase() != "unknown") {
            StationAvailability.from(status)
        } else {
            StationAvailability.from(station.liveStatus)
        }
    }

    /** The timestamp behind WHICHEVER availability [connectorAvailability]
     * just resolved -- always fetched from the SAME source so
     * [StationStartCTA]'s staleness check judges the age of the exact
     * status string it's acting on. */
    fun connectorAvailabilityTimestamp(connector: StationConnector?, station: Station): String? {
        val status = connector?.status
        return if (status != null && status.lowercase() != "unknown") connector.statusAt else station.liveStatusAt
    }

    /** Only rendered for a genuinely multi-connector station -- a single
     * connector has nothing to pick between. */
    fun hasArrivalModeContent(station: Station): Boolean =
        station.photoUrls.isNotEmpty() || station.amenities.isNotEmpty() ||
            station.openingHours != null || !station.accessNotes.isNullOrEmpty() ||
            station.confidenceScore != null
}
