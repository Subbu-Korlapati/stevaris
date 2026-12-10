package com.stevaris.app.features.discover

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.stevaris.app.core.discovery.MapPlace
import com.stevaris.app.core.discovery.MapSiteGrouping
import com.stevaris.app.core.discovery.StationsRepository
import com.stevaris.app.core.history.HistoryRepository
import com.stevaris.app.core.location.Coordinate
import com.stevaris.app.core.location.LocationProvider
import com.stevaris.app.core.network.ApiError
import com.stevaris.app.core.network.dto.Station
import com.stevaris.app.core.session.ActiveSessionRef
import com.stevaris.app.core.session.ActiveSessionStore
import com.stevaris.app.core.session.SessionRepository
import com.stevaris.app.core.vehicles.VehicleRepository
import com.stevaris.app.features.onboarding.userMessage
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import javax.inject.Inject
import kotlin.math.round

sealed class DiscoverUiState {
    data object Loading : DiscoverUiState()
    data class Loaded(val places: List<MapPlace>, val hasMore: Boolean = false) : DiscoverUiState()
    data class Error(val message: String) : DiscoverUiState()
}

/**
 * Filters and account context shown on top of the map. Matches
 * `DashboardViewModel`: available-only, the default vehicle's connector,
 * recent chargers, and a banner when a session is still open.
 */
data class DiscoverChrome(
    val availableOnly: Boolean = false,
    val matchMyVehicle: Boolean = false,
    val vehicleConnector: String? = null,
    val recentChargePoints: List<String> = emptyList(),
    val activeSession: ActiveSessionRef? = null,
    val searchText: String = "",
)

private data class MapBounds(val minLat: Double, val maxLat: Double, val minLng: Double, val maxLng: Double)

/**
 * Backs `DiscoverMapScreen`. The map asks for the visible rectangle
 * (`GET /v1/stations?bbox=`). Payment adds this driver's private fleet
 * chargers to that page when the session token is valid. The app renders
 * the rows it is given and does not filter public versus private.
 */
@HiltViewModel
class DiscoverViewModel @Inject constructor(
    private val stationsRepository: StationsRepository,
    private val locationProvider: LocationProvider,
    private val historyRepository: HistoryRepository,
    private val vehicleRepository: VehicleRepository,
    private val sessionRepository: SessionRepository,
    private val activeSessionStore: ActiveSessionStore,
) : ViewModel() {

    private val _uiState = MutableStateFlow<DiscoverUiState>(DiscoverUiState.Loading)
    val uiState: StateFlow<DiscoverUiState> = _uiState.asStateFlow()

    private val _chrome = MutableStateFlow(DiscoverChrome())
    val chrome: StateFlow<DiscoverChrome> = _chrome.asStateFlow()

    private var loadJob: Job? = null
    private var requestGeneration = 0
    private var loadedBbox: String? = null
    private var lastBounds: MapBounds? = null
    private var loadedStations: List<Station> = emptyList()
    private var nextCursor: String? = null

    init {
        loadContext()
    }

    /**
     * Latest driver fix for the opening camera and the locate control.
     * Null when permission is missing or the provider has no fix yet.
     */
    suspend fun currentLocation(): Coordinate? = locationProvider.lastKnownLocation()

    fun setSearchText(value: String) {
        _chrome.update { it.copy(searchText = value) }
    }

    fun toggleAvailableOnly() {
        _chrome.update { it.copy(availableOnly = !it.availableOnly) }
        reloadCurrentArea()
    }

    fun toggleMatchMyVehicle() {
        if (_chrome.value.vehicleConnector == null) return
        _chrome.update { it.copy(matchMyVehicle = !it.matchMyVehicle) }
        reloadCurrentArea()
    }

    /** Account context. A failure here leaves the map usable. */
    fun loadContext() {
        viewModelScope.launch {
            val recent = runCatching {
                MapSiteGrouping.recentChargePoints(historyRepository.chargingHistory())
            }.getOrDefault(emptyList())
            val connector = runCatching {
                vehicleRepository.list().firstOrNull { it.isDefault }?.connectorType
            }.getOrNull()
            val session = runCatching { refreshActiveSession() }.getOrNull()
            _chrome.update {
                it.copy(
                    recentChargePoints = recent,
                    vehicleConnector = connector,
                    activeSession = session,
                    matchMyVehicle = if (connector == null) false else it.matchMyVehicle,
                )
            }
        }
    }

    /** Radius fallback used before the map has reported a visible region, and by Retry. */
    fun load() {
        loadJob?.cancel()
        val generation = ++requestGeneration
        if (_uiState.value !is DiscoverUiState.Loaded) {
            _uiState.value = DiscoverUiState.Loading
        }
        loadJob = viewModelScope.launch {
            try {
                val coordinate = locationProvider.lastKnownLocation()
                val chrome = _chrome.value
                val page = stationsRepository.nearbyStations(
                    lat = coordinate?.latitude,
                    lng = coordinate?.longitude,
                    connectorType = chrome.connectorFilter(),
                    availableOnly = chrome.availableOnly,
                )
                if (generation != requestGeneration) return@launch
                loadedBbox = null
                lastBounds = null
                publish(page.items, page.nextCursor)
            } catch (e: ApiError) {
                if (generation != requestGeneration) return@launch
                if (_uiState.value !is DiscoverUiState.Loaded) {
                    _uiState.value = DiscoverUiState.Error(e.userMessage())
                }
            }
        }
    }

    /**
     * `min_lat,max_lat,min_lng,max_lng`. Tiny pans that quantize to the same
     * box do not start another request.
     */
    fun loadVisibleArea(minLat: Double, maxLat: Double, minLng: Double, maxLng: Double) {
        if (minLat > maxLat || minLng > maxLng) return
        val bounds = MapBounds(minLat, maxLat, minLng, maxLng)
        lastBounds = bounds
        val bbox = listOf(minLat, maxLat, minLng, maxLng).joinToString(",") { quantize(it).toString() }
        if (bbox == loadedBbox && _uiState.value is DiscoverUiState.Loaded) return
        fetchBbox(bbox, resetting = true)
    }

    fun loadMore() {
        val bbox = loadedBbox ?: return
        if (nextCursor == null) return
        fetchBbox(bbox, resetting = false)
    }

    private fun reloadCurrentArea() {
        val bbox = loadedBbox
        if (bbox != null) {
            loadedBbox = null
            fetchBbox(bbox, resetting = true)
        } else {
            load()
        }
    }

    private fun fetchBbox(bbox: String, resetting: Boolean) {
        loadJob?.cancel()
        val generation = ++requestGeneration
        if (resetting && _uiState.value !is DiscoverUiState.Loaded) {
            _uiState.value = DiscoverUiState.Loading
        }
        val cursor = if (resetting) null else nextCursor
        loadJob = viewModelScope.launch {
            try {
                val chrome = _chrome.value
                val page = stationsRepository.stationsInBbox(
                    bbox = bbox,
                    connectorType = chrome.connectorFilter(),
                    availableOnly = chrome.availableOnly,
                    cursor = cursor,
                )
                if (generation != requestGeneration) return@launch
                loadedBbox = bbox
                val merged = if (resetting) page.items else loadedStations + page.items
                publish(merged, page.nextCursor)
            } catch (e: ApiError) {
                if (generation != requestGeneration) return@launch
                if (resetting && _uiState.value !is DiscoverUiState.Loaded) {
                    _uiState.value = DiscoverUiState.Error(
                        if (e.userMessage().equals("canceled", ignoreCase = true) ||
                            e.userMessage().equals("cancelled", ignoreCase = true)
                        ) {
                            "Couldn't load chargers in this area."
                        } else {
                            e.userMessage()
                        },
                    )
                }
            }
        }
    }

    private fun publish(stations: List<Station>, cursor: String?) {
        loadedStations = MapSiteGrouping.deduped(stations)
        nextCursor = cursor
        _uiState.value = DiscoverUiState.Loaded(
            places = MapSiteGrouping.pins(loadedStations),
            hasMore = cursor != null,
        )
    }

    private suspend fun refreshActiveSession(): ActiveSessionRef? {
        val response = sessionRepository.activeSession()
        val session = response.session
        val chargePoint = session?.chargePointIdentifier
        return if (response.active && session != null && chargePoint != null) {
            val ref = ActiveSessionRef(session.id, chargePoint, session.connectorId)
            activeSessionStore.save(ref)
            ref
        } else {
            activeSessionStore.clear()
            null
        }
    }

    private fun quantize(value: Double): Double = round(value * 500.0) / 500.0
}

private fun DiscoverChrome.connectorFilter(): String? =
    if (matchMyVehicle) vehicleConnector else null
