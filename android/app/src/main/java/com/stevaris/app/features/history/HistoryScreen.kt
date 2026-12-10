package com.stevaris.app.features.history

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.History
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.stevaris.app.core.common.Money
import com.stevaris.app.core.designsystem.StevarisSpacing
import com.stevaris.app.core.designsystem.component.EmptyState
import com.stevaris.app.core.network.dto.ChargingHistoryItem

private val terminalStatuses = setOf(
    "captured", "partially_captured", "canceled", "expired", "incomplete", "failed", "refunded",
)
private val captureStatuses = setOf("captured", "partially_captured")

/**
 * Past charging sessions. A captured row opens the receipt. Every other
 * finished outcome opens session proof, because those sessions have no invoice.
 * Matches `HistoryView.swift`.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun HistoryScreen(
    onOpenReceipt: (String) -> Unit,
    onOpenProof: (String) -> Unit,
    viewModel: HistoryViewModel = hiltViewModel(),
) {
    val uiState by viewModel.uiState.collectAsStateWithLifecycle()

    Scaffold(topBar = { TopAppBar(title = { Text("Activity") }) }) { padding ->
        PullToRefreshBox(
            isRefreshing = uiState.isLoading && uiState.items.isNotEmpty(),
            onRefresh = viewModel::load,
            modifier = Modifier.fillMaxSize().padding(padding),
        ) {
            when {
                uiState.isLoading && uiState.items.isEmpty() ->
                    Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
                        CircularProgressIndicator()
                    }
                uiState.items.isEmpty() && uiState.errorMessage == null ->
                    EmptyState(title = "No sessions yet", icon = Icons.Filled.History)
                else -> LazyColumn(Modifier.fillMaxSize()) {
                    uiState.errorMessage?.let { message ->
                        item {
                            Text(
                                message,
                                color = MaterialTheme.colorScheme.error,
                                modifier = Modifier.padding(StevarisSpacing.md),
                            )
                        }
                    }
                    items(uiState.items, key = { it.paymentIntentId }) { item ->
                        HistoryRow(
                            item = item,
                            onClick = {
                                if (!terminalStatuses.contains(item.status)) return@HistoryRow
                                if (captureStatuses.contains(item.status)) onOpenReceipt(item.paymentIntentId)
                                else onOpenProof(item.paymentIntentId)
                            },
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun HistoryRow(item: ChargingHistoryItem, onClick: () -> Unit) {
    val enabled = terminalStatuses.contains(item.status)
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(enabled = enabled, onClick = onClick)
            .padding(horizontal = StevarisSpacing.lg, vertical = StevarisSpacing.md),
    ) {
        Text(item.chargePointIdentifier ?: "Unknown charger", style = MaterialTheme.typography.titleMedium)
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            Text(
                item.status.replace('_', ' ').replaceFirstChar { it.uppercase() },
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            if (item.amountCaptured != null && item.currency != null) {
                Text(Money.format(item.amountCaptured, item.currency), style = MaterialTheme.typography.bodySmall)
            }
        }
    }
}
