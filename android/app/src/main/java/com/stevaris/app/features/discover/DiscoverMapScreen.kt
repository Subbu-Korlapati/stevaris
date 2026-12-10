package com.stevaris.app.features.discover

import android.Manifest
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.MyLocation
import androidx.compose.material.icons.filled.QrCodeScanner
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Snackbar
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.google.accompanist.permissions.ExperimentalPermissionsApi
import com.google.accompanist.permissions.isGranted
import com.google.accompanist.permissions.rememberMultiplePermissionsState
import com.google.android.gms.maps.CameraUpdateFactory
import com.google.android.gms.maps.model.BitmapDescriptorFactory
import com.google.android.gms.maps.model.CameraPosition
import com.google.android.gms.maps.model.LatLng
import com.google.maps.android.compose.CameraPositionState
import com.google.maps.android.compose.GoogleMap
import com.google.maps.android.compose.MapProperties
import com.google.maps.android.compose.MapUiSettings
import com.google.maps.android.compose.Marker
import com.google.maps.android.compose.MarkerState
import com.google.maps.android.compose.rememberCameraPositionState
import com.stevaris.app.core.common.ChargerIdentity
import com.stevaris.app.core.common.StationAvailability
import com.stevaris.app.core.designsystem.StevarisColors
import com.stevaris.app.core.designsystem.StevarisRadius
import com.stevaris.app.core.designsystem.StevarisSpacing
import com.stevaris.app.core.designsystem.color
import com.stevaris.app.core.location.Coordinate
import com.stevaris.app.core.designsystem.component.stevarisCard
import com.stevaris.app.core.discovery.MapPlace
import com.stevaris.app.core.network.dto.Station
import com.stevaris.app.core.session.ActiveSessionRef
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

/** Default camera position (Dublin) shown before a real location/station
 * fix lands -- matches `DiscoverMapView.swift`'s own hardcoded initial
 * `MKCoordinateRegion`. */
private val DEFAULT_CENTER = LatLng(53.3498, -6.2603)

/** Neighbourhood zoom. Same job as the iOS dashboard locate span: the
 * driver and the chargers around them, not a city-wide map. */
private const val NEARBY_ZOOM = 15f

private const val LOCATION_OFF_MESSAGE = "Location is off. Turn it on to see chargers near you."

/** Google Maps `Marker` only accepts a hue (0-360, [BitmapDescriptorFactory]'s
 * `HUE_*` constants), not an arbitrary Compose `Color` -- this is the
 * marker-pin analogue of `core/designsystem/StationAvailabilityUi.kt`'s
 * `color` property, kept map-specific here since `BitmapDescriptorFactory`
 * is a Maps SDK type, not a general design-system concern. */
private val StationAvailability.markerHue: Float
    get() = when (this) {
        StationAvailability.AVAILABLE, StationAvailability.PREPARING -> BitmapDescriptorFactory.HUE_GREEN
        StationAvailability.IN_USE, StationAvailability.FINISHING, StationAvailability.RESERVED ->
            BitmapDescriptorFactory.HUE_ORANGE
        StationAvailability.UNAVAILABLE -> BitmapDescriptorFactory.HUE_RED
        // Distinct from UNAVAILABLE's red: OFFLINE means "unreachable", not
        // "reporting itself broken" (see `StationAvailability.kt`'s OFFLINE
        // doc). No true grey hue exists for `BitmapDescriptorFactory`, so
        // azure is used here as the closest "neutral" tone, matching how
        // `StationAvailabilityUi.kt#color` keeps OFFLINE visually apart from
        // both UNAVAILABLE (danger) and UNKNOWN (its own grey shade).
        StationAvailability.OFFLINE -> BitmapDescriptorFactory.HUE_AZURE
        StationAvailability.UNKNOWN -> BitmapDescriptorFactory.HUE_VIOLET
    }

/**
 * Map + nearby-list discovery screen (`GET /v1/stations`) -- the Android
 * home is `DashboardHomeView`: pins, search, Available / My vehicle filters,
 * a live-session banner, recent chargers, and QR scan.
 */
@OptIn(ExperimentalPermissionsApi::class, ExperimentalMaterial3Api::class)
@Composable
fun DiscoverMapScreen(
    onStationClick: (String) -> Unit,
    onScanClick: () -> Unit,
    onResumeSession: (com.stevaris.app.core.session.ActiveSessionRef) -> Unit,
    viewModel: DiscoverViewModel = hiltViewModel(),
) {
    val uiState by viewModel.uiState.collectAsStateWithLifecycle()
    val chrome by viewModel.chrome.collectAsStateWithLifecycle()
    val locationPermissions = rememberMultiplePermissionsState(
        listOf(Manifest.permission.ACCESS_FINE_LOCATION, Manifest.permission.ACCESS_COARSE_LOCATION),
    )
    val cameraPositionState = rememberCameraPositionState {
        position = CameraPosition.fromLatLngZoom(DEFAULT_CENTER, 11f)
    }
    val snackbarHostState = remember { SnackbarHostState() }
    val scope = rememberCoroutineScope()
    var selectedPlace by remember { mutableStateOf<MapPlace?>(null) }
    var locating by remember { mutableStateOf(false) }
    var locateMessage by remember { mutableStateOf<String?>(null) }
    // Holds the Dublin camera's bbox load until the opening locate attempt
    // finishes, so the first charger page is the driver's neighbourhood.
    var acceptCameraLoads by remember { mutableStateOf(false) }

    LaunchedEffect(Unit) {
        try {
            if (!locationPermissions.allPermissionsGranted) {
                locationPermissions.launchMultiplePermissionRequest()
            }
            val coordinate = if (locationPermissions.allPermissionsGranted) {
                withTimeoutOrNull(8_000) { viewModel.currentLocation() }
            } else {
                null
            }
            if (coordinate == null) {
                viewModel.load()
            } else {
                val target = coordinate
                val finished = withTimeoutOrNull(8_000) {
                    cameraPositionState.moveToDriver(target)
                } != null
                if (!finished) viewModel.load()
            }
        } finally {
            acceptCameraLoads = true
        }
    }
    LaunchedEffect(cameraPositionState.isMoving, cameraPositionState.projection, acceptCameraLoads) {
        if (!acceptCameraLoads || cameraPositionState.isMoving) return@LaunchedEffect
        val bounds = cameraPositionState.projection?.visibleRegion?.latLngBounds ?: return@LaunchedEffect
        viewModel.loadVisibleArea(
            minLat = bounds.southwest.latitude,
            maxLat = bounds.northeast.latitude,
            minLng = bounds.southwest.longitude,
            maxLng = bounds.northeast.longitude,
        )
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Discover") },
                actions = {
                    IconButton(onClick = onScanClick) {
                        Icon(Icons.Filled.QrCodeScanner, contentDescription = "Scan charger")
                    }
                },
            )
        },
        snackbarHost = { SnackbarHost(snackbarHostState) },
    ) { padding ->
        Box(modifier = Modifier.fillMaxSize().padding(padding)) {
            val loaded = uiState as? DiscoverUiState.Loaded
            val query = chrome.searchText.trim().lowercase()
            val places = (loaded?.places ?: emptyList()).filter { place ->
                query.isEmpty() ||
                    place.displayTitle.lowercase().contains(query) ||
                    place.stations.any { station ->
                        station.chargePointIdentifier.lowercase().contains(query) ||
                            (station.address ?: "").lowercase().contains(query)
                    }
            }

            GoogleMap(
                modifier = Modifier.fillMaxSize(),
                cameraPositionState = cameraPositionState,
                properties = MapProperties(isMyLocationEnabled = locationPermissions.allPermissionsGranted),
                uiSettings = MapUiSettings(myLocationButtonEnabled = false),
            ) {
                places.forEach { place ->
                    Marker(
                        state = MarkerState(position = LatLng(place.latitude, place.longitude)),
                        title = place.displayTitle,
                        snippet = place.statusLine,
                        icon = BitmapDescriptorFactory.defaultMarker(place.pinAvailability.markerHue),
                        onClick = {
                            selectedPlace = place
                            true
                        },
                    )
                }
            }

            selectedPlace?.let { place ->
                ModalBottomSheet(onDismissRequest = { selectedPlace = null }) {
                    PlaceUnitsSheet(
                        place = place,
                        onUnitClick = { chargePointIdentifier ->
                            selectedPlace = null
                            onStationClick(chargePointIdentifier)
                        },
                    )
                }
            }

            DiscoverChromeBar(
                chrome = chrome,
                onSearchChange = viewModel::setSearchText,
                onToggleAvailable = viewModel::toggleAvailableOnly,
                onToggleVehicle = viewModel::toggleMatchMyVehicle,
                onResumeSession = onResumeSession,
                modifier = Modifier.align(Alignment.TopCenter),
            )

            Column(
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .fillMaxWidth()
                    .wrapContentHeight()
                    .padding(vertical = StevarisSpacing.sm),
            ) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = StevarisSpacing.md),
                    horizontalAlignment = Alignment.End,
                ) {
                    locateMessage?.let { message ->
                        Text(
                            message,
                            modifier = Modifier
                                .padding(bottom = StevarisSpacing.sm)
                                .widthIn(max = 220.dp)
                                .stevarisCard(),
                            style = MaterialTheme.typography.bodySmall,
                        )
                    }
                    LocateButton(locating = locating) {
                        scope.launch {
                            locateMessage = null
                            if (!locationPermissions.allPermissionsGranted) {
                                locationPermissions.launchMultiplePermissionRequest()
                            }
                            if (!locationPermissions.allPermissionsGranted) {
                                locateMessage = LOCATION_OFF_MESSAGE
                                return@launch
                            }
                            locating = true
                            val coordinate = withTimeoutOrNull(8_000) { viewModel.currentLocation() }
                            locating = false
                            if (coordinate == null) {
                                locateMessage = "Couldn't find your location yet."
                            } else {
                                cameraPositionState.moveToDriver(coordinate)
                            }
                        }
                    }
                }
                when (val state = uiState) {
                    is DiscoverUiState.Loading ->
                        Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                            CircularProgressIndicator()
                        }

                    is DiscoverUiState.Error ->
                        Snackbar(
                            modifier = Modifier.padding(horizontal = StevarisSpacing.md),
                            action = { TextButton(onClick = viewModel::load) { Text("Retry") } },
                        ) { Text(state.message) }

                    is DiscoverUiState.Loaded ->
                        if (places.isEmpty()) {
                            Box(
                                Modifier
                                    .fillMaxWidth()
                                    .padding(horizontal = StevarisSpacing.md),
                            ) {
                                Text(
                                    if (query.isEmpty()) "No chargers in this map area." else "No chargers match that search.",
                                    modifier = Modifier.stevarisCard(),
                                    style = MaterialTheme.typography.bodyMedium,
                                )
                            }
                        } else {
                            Column {
                                if (chrome.recentChargePoints.isNotEmpty()) {
                                    Text(
                                        "Recent",
                                        style = MaterialTheme.typography.labelSmall,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                                        modifier = Modifier.padding(horizontal = StevarisSpacing.md),
                                    )
                                    LazyRow(
                                        horizontalArrangement = Arrangement.spacedBy(StevarisSpacing.sm),
                                        contentPadding = PaddingValues(horizontal = StevarisSpacing.md, vertical = StevarisSpacing.xs),
                                    ) {
                                        items(chrome.recentChargePoints) { identifier ->
                                            TextButton(onClick = { onStationClick(identifier) }) {
                                                Text(titleFor(identifier, loaded?.places.orEmpty()))
                                            }
                                        }
                                    }
                                }
                                PlaceChipRow(places) { selectedPlace = it }
                                if (state.hasMore) {
                                    TextButton(
                                        onClick = viewModel::loadMore,
                                        modifier = Modifier.padding(horizontal = StevarisSpacing.md),
                                    ) { Text("More in this area") }
                                }
                            }
                        }
                }
            }
        }
    }
}

@Composable
private fun DiscoverChromeBar(
    chrome: DiscoverChrome,
    onSearchChange: (String) -> Unit,
    onToggleAvailable: () -> Unit,
    onToggleVehicle: () -> Unit,
    onResumeSession: (ActiveSessionRef) -> Unit,
    modifier: Modifier = Modifier,
) {
    Column(
        modifier = modifier
            .fillMaxWidth()
            .padding(StevarisSpacing.md),
        verticalArrangement = Arrangement.spacedBy(StevarisSpacing.sm),
    ) {
        OutlinedTextField(
            value = chrome.searchText,
            onValueChange = onSearchChange,
            modifier = Modifier.fillMaxWidth(),
            singleLine = true,
            label = { Text("Search place or charger") },
        )
        Row(horizontalArrangement = Arrangement.spacedBy(StevarisSpacing.sm)) {
            FilterChip(selected = chrome.availableOnly, onClick = onToggleAvailable, label = { Text("Available") })
            if (chrome.vehicleConnector != null) {
                FilterChip(selected = chrome.matchMyVehicle, onClick = onToggleVehicle, label = { Text("My vehicle") })
            }
        }
        chrome.activeSession?.let { session ->
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(StevarisRadius.control))
                    .background(StevarisColors.BrandPrimary)
                    .clickable { onResumeSession(session) }
                    .padding(StevarisSpacing.sm),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(Modifier.weight(1f)) {
                    Text("Charging now", color = Color.White, style = MaterialTheme.typography.titleMedium)
                    Text(session.chargePointIdentifier, color = Color.White, style = MaterialTheme.typography.bodySmall)
                }
                Text("›", color = Color.White, style = MaterialTheme.typography.headlineSmall)
            }
        }
    }
}

private fun titleFor(identifier: String, places: List<MapPlace>): String {
    val station = places.flatMap { it.stations }.firstOrNull { it.chargePointIdentifier == identifier }
    return station?.site?.name ?: station?.siteName ?: identifier
}

/** Animates onto the driver. Suspends until the map is on screen and the move finishes. */
private suspend fun CameraPositionState.moveToDriver(coordinate: Coordinate) {
    animate(
        CameraUpdateFactory.newLatLngZoom(
            LatLng(coordinate.latitude, coordinate.longitude),
            NEARBY_ZOOM,
        ),
        450,
    )
}

@Composable
private fun LocateButton(locating: Boolean, onClick: () -> Unit) {
    Box(
        modifier = Modifier
            .padding(bottom = StevarisSpacing.sm)
            .size(48.dp)
            .shadow(6.dp, CircleShape)
            .clip(CircleShape)
            .background(StevarisColors.BrandSecondary)
            .clickable(onClick = onClick)
            .semantics {
                role = Role.Button
                contentDescription = "My location"
            },
        contentAlignment = Alignment.Center,
    ) {
        if (locating) {
            CircularProgressIndicator(
                modifier = Modifier.size(22.dp),
                color = Color.White,
                strokeWidth = 2.dp,
            )
        } else {
            Icon(
                Icons.Filled.MyLocation,
                contentDescription = null,
                tint = Color.White,
            )
        }
    }
}

@Composable
private fun PlaceChipRow(places: List<MapPlace>, onPlaceClick: (MapPlace) -> Unit) {
    LazyRow(
        horizontalArrangement = Arrangement.spacedBy(StevarisSpacing.sm),
        contentPadding = PaddingValues(horizontal = StevarisSpacing.md),
    ) {
        items(places, key = { it.id }) { place ->
            PlaceSummaryChip(place = place, onClick = { onPlaceClick(place) })
        }
    }
}

@Composable
private fun PlaceSummaryChip(place: MapPlace, onClick: () -> Unit) {
    Column(
        modifier = Modifier
            .width(180.dp)
            .clickable(onClick = onClick)
            .stevarisCard(),
    ) {
        Text(
            place.displayTitle,
            style = MaterialTheme.typography.headlineSmall,
            maxLines = 2,
        )
        Text(
            place.statusLine,
            style = MaterialTheme.typography.labelSmall,
            color = place.pinAvailability.color,
        )
        place.nearestDistanceKm?.let { distance ->
            Text(
                "%.1f km away".format(distance),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}

@Composable
private fun PlaceUnitsSheet(place: MapPlace, onUnitClick: (String) -> Unit) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(bottom = StevarisSpacing.lg),
    ) {
        Text(
            place.displayTitle,
            style = MaterialTheme.typography.headlineSmall,
            modifier = Modifier.padding(horizontal = StevarisSpacing.md, vertical = StevarisSpacing.sm),
        )
        place.stations.forEach { station ->
            UnitRow(station = station, onClick = { onUnitClick(station.chargePointIdentifier) })
        }
    }
}

@Composable
private fun UnitRow(station: Station, onClick: () -> Unit) {
    val kind = ChargerIdentity.UnitKind.from(station.chargePointIdentifier, station.deploymentType)
    val stall = station.stallLabel?.trim().orEmpty().ifEmpty { kind?.title ?: "Charger" }
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick)
            .padding(horizontal = StevarisSpacing.md, vertical = StevarisSpacing.sm),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(StevarisSpacing.sm),
    ) {
        Text(
            kind?.tag ?: "–",
            style = MaterialTheme.typography.labelLarge,
            modifier = Modifier
                .clip(RoundedCornerShape(6.dp))
                .background(MaterialTheme.colorScheme.surfaceVariant)
                .padding(horizontal = 10.dp, vertical = 6.dp),
        )
        Column(modifier = Modifier.weight(1f)) {
            Text(stall, style = MaterialTheme.typography.titleMedium)
            Text(
                station.availability.label,
                style = MaterialTheme.typography.labelSmall,
                color = station.availability.color,
            )
            Text(
                station.chargePointIdentifier,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            station.maxPowerKw?.let { power ->
                Text(
                    "${power.toInt()} kW",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
    }
}
