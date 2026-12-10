package com.stevaris.app.features.discover

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Bolt
import androidx.compose.material.icons.filled.Cable
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.filled.Navigation
import androidx.compose.material.icons.filled.PhotoLibrary
import androidx.compose.material.icons.filled.Speed
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedIconButton
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import coil.compose.AsyncImage
import com.stevaris.app.core.common.Money
import com.stevaris.app.core.common.StationAvailability
import com.stevaris.app.core.common.StationStartCTA
import com.stevaris.app.core.designsystem.StevarisColors
import com.stevaris.app.core.designsystem.StevarisRadius
import com.stevaris.app.core.designsystem.StevarisSpacing
import com.stevaris.app.core.designsystem.color
import com.stevaris.app.core.designsystem.component.ErrorState
import com.stevaris.app.core.designsystem.component.LoadingState
import com.stevaris.app.core.designsystem.component.PrimaryButton
import com.stevaris.app.core.designsystem.component.stevarisCard
import com.stevaris.app.core.network.dto.Station
import com.stevaris.app.core.network.dto.StationConnector
import com.stevaris.app.core.network.dto.TariffSummary

/**
 * `GET /v1/stations/{cp}` detail screen -- direct analogue of
 * `StationDetailView.swift`. Arrival Mode (photos/amenities/opening-hours/
 * access-notes/Confidence Score) is a separate push (`ArrivalModeScreen`)
 * rather than inlined here, same reasoning as iOS: keeps this screen
 * focused on "can I charge here, and how much."
 *
 * The primary CTA routes into `SessionScreen` (estimate -> authorize ->
 * active -> stop), either fresh (`Ordinary`/`StartAnotherSession`) or
 * reattaching to this app's own still-open session on this connector
 * (`ViewActiveSession`, via [onStartSession]'s `resumeIntentId`).
 */
@Composable
fun StationDetailScreen(
    onArrivalModeClick: (String) -> Unit,
    onStartSession: (chargePointIdentifier: String, connectorId: Int?, resumeIntentId: String?) -> Unit,
    onBack: () -> Unit,
    viewModel: StationDetailViewModel = hiltViewModel(),
) {
    val uiState by viewModel.uiState.collectAsStateWithLifecycle()
    val cta by viewModel.cta.collectAsStateWithLifecycle()
    val selectedConnectorId by viewModel.selectedConnectorId.collectAsStateWithLifecycle()
    val mismatchMessage by viewModel.mismatchMessage.collectAsStateWithLifecycle()
    val snackbarHostState = remember { SnackbarHostState() }
    var showNavigationDialog by remember { mutableStateOf(false) }
    val context = LocalContext.current

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Station") },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Back")
                    }
                },
            )
        },
        snackbarHost = { SnackbarHost(snackbarHostState) },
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
                val availability = StationAvailability.from(station.liveStatus)

                Column(
                    modifier = Modifier
                        .padding(padding)
                        .verticalScroll(rememberScrollState())
                        .padding(StevarisSpacing.lg),
                ) {
                    Text(
                        station.stallLabel?.trim().orEmpty().ifEmpty { station.siteName ?: station.chargePointIdentifier },
                        style = MaterialTheme.typography.headlineMedium,
                    )
                    station.address?.let {
                        Text(it, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    Spacer(Modifier.height(StevarisSpacing.sm))

                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(StevarisSpacing.md),
                    ) {
                        StatChip(icon = Icons.Filled.Bolt, label = availability.label, tint = availability.color)
                        station.maxPowerKw?.let {
                            StatChip(icon = Icons.Filled.Speed, label = "${it.toInt()} kW")
                        }
                        val count = station.connectors.size
                        StatChip(icon = Icons.Filled.Cable, label = "$count connector${if (count == 1) "" else "s"}")
                    }

                    mismatchMessage?.let { message ->
                        Spacer(Modifier.height(StevarisSpacing.sm))
                        Text(message, style = MaterialTheme.typography.bodySmall, color = StevarisColors.StatusWarning)
                    }

                    if (station.connectors.size > 1) {
                        Spacer(Modifier.height(StevarisSpacing.md))
                        Text("Choose a connector", style = MaterialTheme.typography.headlineSmall)
                        LazyRow(
                            horizontalArrangement = Arrangement.spacedBy(StevarisSpacing.sm),
                            contentPadding = PaddingValues(vertical = StevarisSpacing.sm),
                        ) {
                            items(station.connectors, key = { it.connectorId ?: -1 }) { connector ->
                                val effectiveSelectedId = selectedConnectorId ?: station.connectors.firstOrNull()?.connectorId
                                ConnectorChip(
                                    connector = connector,
                                    availability = viewModel.connectorAvailability(connector, station),
                                    isSelected = connector.connectorId == effectiveSelectedId,
                                    onClick = { connector.connectorId?.let(viewModel::selectConnector) },
                                )
                            }
                        }
                    }

                    if (viewModel.hasArrivalModeContent(station)) {
                        Spacer(Modifier.height(StevarisSpacing.md))
                        ArrivalModeEntryCard(station, onClick = { onArrivalModeClick(station.chargePointIdentifier) })
                    }

                    station.tariff?.let { tariff ->
                        Spacer(Modifier.height(StevarisSpacing.md))
                        TariffCard(tariff)
                    }

                    Spacer(Modifier.height(StevarisSpacing.lg))
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(StevarisSpacing.sm),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        val effectiveSelectedId = selectedConnectorId ?: station.connectors.firstOrNull()?.connectorId
                        Box(modifier = Modifier.weight(1f)) {
                            PrimaryButton(
                                text = cta?.label ?: "Start charging",
                                enabled = cta?.isBlocked != true,
                                onClick = {
                                    when (val resolvedCta = cta) {
                                        is StationStartCTA.ViewActiveSession -> onStartSession(
                                            station.chargePointIdentifier,
                                            resolvedCta.ref.connectorId ?: effectiveSelectedId,
                                            resolvedCta.ref.intentId,
                                        )
                                        is StationStartCTA.StartAnotherSession, is StationStartCTA.Ordinary ->
                                            onStartSession(station.chargePointIdentifier, effectiveSelectedId, null)
                                        null -> Unit
                                    }
                                },
                            )
                        }
                        // Belt & suspenders alongside the payment backend's own
                        // `_ensure_charger_available` guard -- a charger that's
                        // already occupied/reserved/faulted, and not this app's
                        // own session to reclaim, must never even look tappable.
                        OutlinedIconButton(
                            onClick = { showNavigationDialog = true },
                            enabled = station.latitude != null && station.longitude != null,
                        ) {
                            Icon(Icons.Filled.Navigation, contentDescription = "Navigate")
                        }
                    }
                }

                if (showNavigationDialog) {
                    AlertDialog(
                        onDismissRequest = { showNavigationDialog = false },
                        title = { Text("${availability.label} \u2014 open in Maps?") },
                        text = { Text("This will hand off to your device's default maps app for directions.") },
                        confirmButton = {
                            TextButton(onClick = {
                                showNavigationDialog = false
                                openInMaps(context, station)
                            }) { Text("Open Maps") }
                        },
                        dismissButton = {
                            TextButton(onClick = { showNavigationDialog = false }) { Text("Cancel") }
                        },
                    )
                }
            }
        }
    }
}

@Composable
private fun StatChip(icon: androidx.compose.ui.graphics.vector.ImageVector, label: String, tint: androidx.compose.ui.graphics.Color = MaterialTheme.colorScheme.onSurface) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Icon(icon, contentDescription = null, tint = tint, modifier = Modifier.size(16.dp))
        Spacer(Modifier.width(4.dp))
        Text(label, style = MaterialTheme.typography.labelMedium, color = tint)
    }
}

@Composable
private fun ConnectorChip(
    connector: StationConnector,
    availability: StationAvailability,
    isSelected: Boolean,
    onClick: () -> Unit,
) {
    Column(
        modifier = Modifier
            .width(110.dp)
            .clickable(onClick = onClick)
            .stevarisCard(),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(connector.type ?: "Connector", style = MaterialTheme.typography.labelMedium)
        Text(availability.label, style = MaterialTheme.typography.labelSmall, color = availability.color)
        connector.maxPowerKw?.let {
            Text("${it.toInt()} kW", style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        if (isSelected) {
            Spacer(Modifier.height(2.dp))
            Text("Selected", style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.primary)
        }
    }
}

@Composable
private fun ArrivalModeEntryCard(station: Station, onClick: () -> Unit) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick)
            .stevarisCard(),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        val firstPhoto = station.photoUrls.firstOrNull()
        if (firstPhoto != null) {
            AsyncImage(
                model = firstPhoto,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier
                    .size(56.dp)
                    .clip(RoundedCornerShape(StevarisRadius.control)),
            )
        } else {
            Box(
                modifier = Modifier
                    .size(56.dp)
                    .clip(RoundedCornerShape(StevarisRadius.control)),
                contentAlignment = Alignment.Center,
            ) {
                Icon(Icons.Filled.PhotoLibrary, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
        Spacer(Modifier.width(StevarisSpacing.sm))
        Column(modifier = Modifier.weight(1f)) {
            Text("Arrival info", style = MaterialTheme.typography.headlineSmall)
            val subtitle = station.confidenceScore?.let { score ->
                "${score.toInt()}% reliable \u00b7 photos, amenities & hours"
            } ?: "Photos, amenities & hours"
            Text(subtitle, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        Icon(Icons.Filled.ChevronRight, contentDescription = null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
private fun TariffCard(tariff: TariffSummary) {
    Column(modifier = Modifier.fillMaxWidth().stevarisCard()) {
        Text("Pricing", style = MaterialTheme.typography.headlineSmall)
        val perKwhMinorUnits = Money.minorUnitsFromMajor(tariff.pricePerKwh, tariff.currency)
        Text("${Money.format(perKwhMinorUnits, tariff.currency)}/kWh")
        if (tariff.sessionFeeCents > 0) {
            Text(
                "+ ${Money.format(tariff.sessionFeeCents, tariff.currency)} session fee",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}

/** Hands off to the device's default maps app via the platform `geo:`
 * intent -- Android resolves this against every installed maps app (no
 * per-app URL scheme dance like iOS's Apple Maps/`comgooglemaps://`
 * needed), falling back to a browser Google Maps URL on the rare device
 * with no maps app installed at all (e.g. a bare emulator image). */
private fun openInMaps(context: android.content.Context, station: Station) {
    val lat = station.latitude ?: return
    val lng = station.longitude ?: return
    val label = Uri.encode(station.siteName ?: station.chargePointIdentifier)
    val geoIntent = Intent(Intent.ACTION_VIEW, Uri.parse("geo:$lat,$lng?q=$lat,$lng($label)"))
    if (geoIntent.resolveActivity(context.packageManager) != null) {
        context.startActivity(geoIntent)
    } else {
        context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://maps.google.com/?q=$lat,$lng")))
    }
}
