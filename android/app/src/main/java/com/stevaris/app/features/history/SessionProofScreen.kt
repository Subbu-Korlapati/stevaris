package com.stevaris.app.features.history

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.History
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.stevaris.app.core.common.Money
import com.stevaris.app.core.designsystem.StevarisColors
import com.stevaris.app.core.designsystem.StevarisSpacing
import com.stevaris.app.core.designsystem.component.EmptyState
import com.stevaris.app.core.designsystem.component.PrimaryButton
import com.stevaris.app.core.designsystem.component.stevarisCard
import com.stevaris.app.core.network.dto.SessionProof
import com.stevaris.app.core.network.dto.SessionProofEntry

@Composable
fun SessionProofScreen(
    onBack: () -> Unit,
    viewModel: SessionProofViewModel = hiltViewModel(),
) {
    val uiState by viewModel.uiState.collectAsStateWithLifecycle()

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Session proof") },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Back")
                    }
                },
            )
        },
    ) { padding ->
        Column(Modifier.fillMaxSize().padding(padding).padding(StevarisSpacing.lg).verticalScroll(rememberScrollState())) {
            val proof = uiState.proof
            when {
                proof != null -> {
                    ProofSummary(proof)
                    Spacer(Modifier.height(StevarisSpacing.lg))
                    if (proof.timeline.isEmpty()) {
                        EmptyState(title = "No timeline yet", icon = Icons.Filled.History)
                    } else {
                        proof.timeline.forEach { entry ->
                            ProofRow(entry, proof.currency)
                            Spacer(Modifier.height(StevarisSpacing.sm))
                        }
                    }
                }
                uiState.isLoading -> CircularProgressIndicator()
                uiState.errorMessage != null -> {
                    Text(uiState.errorMessage!!, color = MaterialTheme.colorScheme.error)
                    Spacer(Modifier.height(StevarisSpacing.md))
                    PrimaryButton(text = "Try again", onClick = viewModel::load)
                }
            }
        }
    }
}

@Composable
private fun ProofSummary(proof: SessionProof) {
    Column(Modifier.fillMaxWidth().stevarisCard()) {
        Text(proof.chargePointIdentifier ?: "Charger", style = MaterialTheme.typography.titleMedium)
        Text(
            proof.status.replace('_', ' ').replaceFirstChar { it.uppercase() },
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        val currency = proof.currency
        if (currency != null && proof.amountCaptured != null) {
            Text(Money.format(proof.amountCaptured, currency), style = MaterialTheme.typography.headlineSmall)
        }
    }
}

@Composable
private fun ProofRow(entry: SessionProofEntry, currency: String?) {
    Row(Modifier.fillMaxWidth().stevarisCard()) {
        Icon(Icons.Filled.History, contentDescription = null, tint = colorFor(entry.action))
        Spacer(Modifier.width(StevarisSpacing.sm))
        Column {
            Text(entry.label, style = MaterialTheme.typography.titleSmall)
            Text(entry.description, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            if (entry.amount != null && currency != null) {
                Text(Money.format(entry.amount, currency), style = MaterialTheme.typography.bodySmall)
            }
        }
    }
}

private fun colorFor(action: String): Color = when (action) {
    "capture" -> StevarisColors.StatusSuccess
    "incomplete", "hold_failed" -> StevarisColors.StatusDanger
    "void", "hold_canceled", "refund" -> StevarisColors.StatusWarning
    else -> StevarisColors.BrandPrimary
}
