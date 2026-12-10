package com.stevaris.app.features.discover

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.HelpOutline
import androidx.compose.material.icons.filled.AccessTime
import androidx.compose.material.icons.automirrored.filled.Accessible
import androidx.compose.material.icons.filled.Cancel
import androidx.compose.material.icons.filled.Chair
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Lightbulb
import androidx.compose.material.icons.filled.LocalCafe
import androidx.compose.material.icons.filled.PhotoLibrary
import androidx.compose.material.icons.filled.ShoppingBag
import androidx.compose.material.icons.filled.Videocam
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material.icons.filled.Wc
import androidx.compose.material.icons.filled.Wifi
import androidx.compose.material3.AssistChip
import androidx.compose.material3.AssistChipDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.unit.dp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import coil.compose.AsyncImage
import com.stevaris.app.core.designsystem.StevarisColors
import com.stevaris.app.core.designsystem.StevarisRadius
import com.stevaris.app.core.designsystem.StevarisSpacing
import com.stevaris.app.core.designsystem.component.EmptyState
import com.stevaris.app.core.designsystem.component.ErrorState
import com.stevaris.app.core.designsystem.component.LoadingState
import com.stevaris.app.core.designsystem.component.stevarisCard
import com.stevaris.app.core.network.dto.OpeningHours
import com.stevaris.app.core.network.dto.Station

/** Maps `app/domain/enums.py::AmenityTag`'s fixed vocabulary to an icon +
 * display label -- ported 1:1 from `ArrivalModeView.swift`'s
 * `AmenityDisplay`. An unknown tag falls back to a generic label/icon
 * rather than crashing or vanishing silently. */
private object AmenityDisplay {
    private val byTag: Map<String, Pair<String, ImageVector>> = mapOf(
        "restroom" to ("Restroom" to Icons.Filled.Wc),
        "cafe" to ("Cafe" to Icons.Filled.LocalCafe),
        "shopping" to ("Shopping" to Icons.Filled.ShoppingBag),
        "wifi" to ("Wi-Fi" to Icons.Filled.Wifi),
        "covered" to ("Covered" to Icons.Filled.PhotoLibrary),
        "24_7" to ("Open 24/7" to Icons.Filled.AccessTime),
        "well_lit" to ("Well lit" to Icons.Filled.Lightbulb),
        "cctv" to ("CCTV" to Icons.Filled.Videocam),
        "seating" to ("Seating" to Icons.Filled.Chair),
        "accessible" to ("Accessible" to Icons.AutoMirrored.Filled.Accessible),
    )

    fun label(tag: String): String = byTag[tag]?.first ?: tag.replaceFirstChar { it.uppercase() }
    fun icon(tag: String): ImageVector = byTag[tag]?.second ?: Icons.Filled.PhotoLibrary
}

/**
 * "Arrival Mode" -- the richer, photo-forward view of a station a driver
 * sees while approaching a charger: photos, amenities, opening hours,
 * access notes, and the system-computed Confidence Score. Direct analogue
 * of `ArrivalModeView.swift`. Unlike iOS, this re-fetches the station by
 * charge point identifier rather than being handed an already-loaded
 * `Station` -- see [ArrivalModeViewModel]'s doc comment for why.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun ArrivalModeScreen(
    onBack: () -> Unit,
    viewModel: ArrivalModeViewModel = hiltViewModel(),
) {
    val uiState by viewModel.uiState.collectAsStateWithLifecycle()

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Arrival info") },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Back")
                    }
                },
            )
        },
    ) { padding ->
        when (val state = uiState) {
            is StationLoadState.Loading -> LoadingState(modifier = Modifier.padding(padding))
            is StationLoadState.Error -> ErrorState(
                message = state.message,
                onRetry = viewModel::load,
                modifier = Modifier.padding(padding),
            )

            is StationLoadState.Loaded -> {
                val station = state.station
                Column(
                    modifier = Modifier
                        .padding(padding)
                        .verticalScroll(rememberScrollState())
                        .padding(StevarisSpacing.lg),
                ) {
                    if (station.photoUrls.isNotEmpty()) {
                        PhotoCarousel(station.photoUrls)
                        Spacer(Modifier.height(StevarisSpacing.md))
                    }

                    Text(station.siteName ?: station.chargePointIdentifier, style = MaterialTheme.typography.headlineMedium)
                    station.address?.let {
                        Text(it, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    Spacer(Modifier.height(StevarisSpacing.md))

                    ConfidenceBadge(station)

                    if (station.amenities.isNotEmpty()) {
                        Spacer(Modifier.height(StevarisSpacing.md))
                        Text("Amenities", style = MaterialTheme.typography.headlineSmall)
                        Spacer(Modifier.height(StevarisSpacing.sm))
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            station.amenities.forEach { tag ->
                                AssistChip(
                                    onClick = {},
                                    label = { Text(AmenityDisplay.label(tag)) },
                                    leadingIcon = {
                                        Icon(AmenityDisplay.icon(tag), contentDescription = null, modifier = Modifier.size(16.dp))
                                    },
                                    colors = AssistChipDefaults.assistChipColors(containerColor = MaterialTheme.colorScheme.surfaceVariant),
                                )
                            }
                        }
                    }

                    station.openingHours?.let { hours ->
                        Spacer(Modifier.height(StevarisSpacing.md))
                        OpeningHoursSection(hours)
                    }

                    if (!station.accessNotes.isNullOrEmpty()) {
                        Spacer(Modifier.height(StevarisSpacing.md))
                        Column(modifier = Modifier.fillMaxWidth().stevarisCard()) {
                            Text("Getting there", style = MaterialTheme.typography.headlineSmall)
                            Text(station.accessNotes, style = MaterialTheme.typography.bodyMedium)
                        }
                    }

                    val noArrivalContent = station.photoUrls.isEmpty() && station.amenities.isEmpty() &&
                        station.openingHours == null && station.accessNotes.isNullOrEmpty() &&
                        station.confidenceScore == null
                    if (noArrivalContent) {
                        EmptyState(title = "No arrival details yet", modifier = Modifier.height(220.dp))
                    }
                }
            }
        }
    }
}

@Composable
private fun PhotoCarousel(photoUrls: List<String>) {
    val pagerState = rememberPagerState(pageCount = { photoUrls.size })
    HorizontalPager(state = pagerState, modifier = Modifier.fillMaxWidth().height(220.dp)) { page ->
        AsyncImage(
            model = photoUrls[page],
            contentDescription = null,
            contentScale = ContentScale.Crop,
            modifier = Modifier
                .fillMaxSize()
                .clip(RoundedCornerShape(StevarisRadius.card)),
        )
    }
}

/** Confidence Score is SYSTEM-computed (never operator-set) -- see
 * `app/services/catalog_confidence_service.py`. `null` means "not enough
 * data yet", rendered as a neutral state rather than a low score, since
 * low sample size and low reliability are very different signals to a
 * driver. Ported 1:1 from `ArrivalModeView.swift`'s `confidenceBadge`. */
@Composable
private fun ConfidenceBadge(station: Station) {
    val score = station.confidenceScore
    val (icon, tint) = when {
        score == null -> Icons.AutoMirrored.Filled.HelpOutline to MaterialTheme.colorScheme.onSurfaceVariant
        score >= 90 -> Icons.Filled.CheckCircle to StevarisColors.StatusSuccess
        score >= 70 -> Icons.Filled.Warning to StevarisColors.StatusWarning
        else -> Icons.Filled.Cancel to StevarisColors.StatusDanger
    }
    val title = score?.let { "${it.toInt()}% reliable" } ?: "Not enough data yet"

    Row(modifier = Modifier.fillMaxWidth().stevarisCard(), verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, contentDescription = null, tint = tint)
        Spacer(Modifier.width(StevarisSpacing.sm))
        Column {
            Text(title, style = MaterialTheme.typography.headlineSmall)
            val sampleSize = station.confidenceSampleSize
            if (sampleSize != null && sampleSize > 0) {
                Text(
                    "Based on $sampleSize recent charge attempt${if (sampleSize == 1) "" else "s"}",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
    }
}

@Composable
private fun OpeningHoursSection(hours: OpeningHours) {
    Column(modifier = Modifier.fillMaxWidth().stevarisCard()) {
        Text("Opening hours", style = MaterialTheme.typography.headlineSmall)
        Spacer(Modifier.height(StevarisSpacing.sm))
        when {
            hours.is24x7 -> Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(Icons.Filled.AccessTime, contentDescription = null, modifier = Modifier.size(16.dp))
                Spacer(Modifier.width(4.dp))
                Text("Open 24/7")
            }

            hours.orderedHours.isEmpty() -> Text("Hours not available", color = MaterialTheme.colorScheme.onSurfaceVariant)

            else -> Column {
                hours.orderedHours.forEach { entry ->
                    Row(modifier = Modifier.padding(vertical = 2.dp)) {
                        Text(entry.label, modifier = Modifier.width(90.dp), style = MaterialTheme.typography.bodySmall)
                        Text(entry.value, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
            }
        }
    }
}
