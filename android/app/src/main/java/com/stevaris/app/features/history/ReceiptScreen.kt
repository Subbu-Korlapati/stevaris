package com.stevaris.app.features.history

import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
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
import androidx.compose.ui.platform.LocalContext
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.stevaris.app.core.common.Money
import com.stevaris.app.core.designsystem.StevarisSpacing
import com.stevaris.app.core.designsystem.component.PrimaryButton
import com.stevaris.app.core.designsystem.component.SecondaryButton
import com.stevaris.app.core.designsystem.component.stevarisCard
import com.stevaris.app.core.network.dto.Invoice

@Composable
fun ReceiptScreen(
    onBack: () -> Unit,
    onOpenProof: (String) -> Unit,
    viewModel: ReceiptViewModel = hiltViewModel(),
) {
    val uiState by viewModel.uiState.collectAsStateWithLifecycle()
    val context = LocalContext.current

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Receipt") },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Back")
                    }
                },
            )
        },
    ) { padding ->
        Column(
            modifier = Modifier.fillMaxSize().padding(padding).padding(StevarisSpacing.lg),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            when (val state = uiState) {
                ReceiptUiState.Loading -> CircularProgressIndicator()
                is ReceiptUiState.Found -> ReceiptBody(
                    invoice = state.invoice,
                    onOpenHosted = { url ->
                        context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
                    },
                    onOpenProof = { onOpenProof(state.invoice.paymentIntentId ?: return@ReceiptBody) },
                )
                ReceiptUiState.Pending -> {
                    Text("Your receipt is still being generated.", color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Spacer(Modifier.height(StevarisSpacing.md))
                    PrimaryButton(text = "Check again", onClick = viewModel::load)
                }
                is ReceiptUiState.Failed -> {
                    Text(state.message, color = MaterialTheme.colorScheme.error)
                    Spacer(Modifier.height(StevarisSpacing.md))
                    PrimaryButton(text = "Try again", onClick = viewModel::load)
                }
            }
        }
    }
}

@Composable
private fun ReceiptBody(
    invoice: Invoice,
    onOpenHosted: (String) -> Unit,
    onOpenProof: () -> Unit,
) {
    val currency = invoice.currency ?: "EUR"
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
        Column(Modifier.fillMaxWidth().stevarisCard()) {
            invoice.invoiceNumber?.let {
                Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            invoice.amountGross?.let {
                Text(Money.format(it, currency), style = MaterialTheme.typography.headlineMedium)
            }
            Text("Total charged", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        Spacer(Modifier.height(StevarisSpacing.md))
        Column(Modifier.fillMaxWidth().stevarisCard(), verticalArrangement = Arrangement.spacedBy(StevarisSpacing.sm)) {
            invoice.energyKwh?.let { LineRow("Energy delivered", "%.2f kWh".format(it)) }
            invoice.amountNet?.let { LineRow("Subtotal", Money.format(it, currency)) }
            invoice.amountTax?.let { tax ->
                val rate = invoice.taxRateBp?.let { " (${"%.1f".format(it / 100.0)}%)" }.orEmpty()
                LineRow("VAT$rate", Money.format(tax, currency))
            }
            HorizontalDivider()
            invoice.amountGross?.let { LineRow("Total", Money.format(it, currency)) }
        }
        val hosted = invoice.hostedInvoiceUrl ?: invoice.invoicePdfUrl
        if (hosted != null) {
            Spacer(Modifier.height(StevarisSpacing.md))
            PrimaryButton(text = "View hosted receipt", onClick = { onOpenHosted(hosted) })
        }
        if (invoice.paymentIntentId != null) {
            Spacer(Modifier.height(StevarisSpacing.sm))
            SecondaryButton(text = "How this was calculated", onClick = onOpenProof)
        }
    }
}

@Composable
private fun LineRow(label: String, value: String) {
    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
        Text(label)
        Text(value)
    }
}
