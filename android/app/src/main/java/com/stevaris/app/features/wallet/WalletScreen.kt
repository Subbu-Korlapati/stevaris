package com.stevaris.app.features.wallet

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CreditCard
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.stevaris.app.core.designsystem.StevarisSpacing
import com.stevaris.app.core.designsystem.component.LoadingState
import com.stevaris.app.core.designsystem.component.stevarisCard
import com.stevaris.app.core.network.dto.PaymentMethodDTO
import com.stevaris.app.core.payments.rememberPaymentSheetConfiguration
import com.stripe.android.paymentsheet.rememberPaymentSheet

/**
 * Payment method management (`GET/POST/DELETE /v1/methods`,
 * `POST /v1/methods/{id}/default`, `POST /v1/methods/{id}/replace`) plus
 * the wallet-vs-saved-card preference `SessionScreen`'s checkout reads --
 * direct port of `WalletView.swift`. Adding/replacing a card presents
 * Stripe's PaymentSheet against a fresh SetupIntent
 * (`POST /v1/methods/setup-intent`) -- see [WalletViewModel.startAddCard]/
 * `startReplace` and [PendingCardFlow].
 */
@Composable
fun WalletScreen(viewModel: WalletViewModel = hiltViewModel()) {
    val uiState by viewModel.uiState.collectAsStateWithLifecycle()
    val snackbarHostState = remember { SnackbarHostState() }
    val configuration = rememberPaymentSheetConfiguration()

    val paymentSheet = rememberPaymentSheet { result ->
        uiState.pendingCardFlow?.let { flow -> viewModel.handleCardSheetResult(result, flow) }
    }

    LaunchedEffect(uiState.pendingCardFlow) {
        uiState.pendingCardFlow?.let { flow ->
            paymentSheet.presentWithSetupIntent(flow.clientSecret, configuration)
        }
    }

    LaunchedEffect(uiState.errorMessage) {
        uiState.errorMessage?.let { snackbarHostState.showSnackbar(it) }
    }

    Scaffold(
        topBar = { TopAppBar(title = { Text("Wallet") }) },
        snackbarHost = { SnackbarHost(snackbarHostState) },
        floatingActionButton = {
            FloatingActionButton(onClick = viewModel::startAddCard) {
                if (uiState.isPreparingCardSheet) {
                    CircularProgressIndicator(modifier = Modifier.size(20.dp), strokeWidth = 2.dp)
                } else {
                    Icon(Icons.Filled.CreditCard, contentDescription = "Add a card")
                }
            }
        },
    ) { padding ->
        if (uiState.isLoading && uiState.methods.isEmpty()) {
            LoadingState(modifier = Modifier.padding(padding))
        } else {
            // The preference has to stay on screen when there are no cards.
            // Replacing this whole scaffold with "No saved cards" hid Google
            // Pay from a new account, which is the same failure App Review
            // hit on iOS. The add-card button remains the floating action.
            LazyColumn(
                modifier = Modifier.fillMaxSize().padding(padding),
                contentPadding = androidx.compose.foundation.layout.PaddingValues(StevarisSpacing.lg),
                verticalArrangement = Arrangement.spacedBy(StevarisSpacing.sm),
            ) {
                item {
                    PreferredMethodSection(
                        preferWallet = uiState.preferWallet,
                        onPreferWalletChange = viewModel::setPreferWallet,
                    )
                }
                item {
                    Text(
                        "Saved cards",
                        style = MaterialTheme.typography.labelLarge,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                if (uiState.methods.isEmpty()) {
                    item {
                        Text(
                            "No saved cards yet. Use the card button to add one. Google Pay is offered in the payment sheet when you start a session.",
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                } else {
                    items(uiState.methods, key = { it.id }) { method ->
                        MethodRow(
                            method = method,
                            isBusy = uiState.isPreparingCardSheet,
                            onSetDefault = { viewModel.setDefault(method) },
                            onReplace = { viewModel.startReplace(method) },
                            onDelete = { viewModel.delete(method) },
                        )
                    }
                }
            }
        }
    }
}

/** "Which payment method should Stripe try first the next time I start a
 * session" -- direct port of `WalletView.swift`'s `preferredMethodSection`,
 * Google Pay standing in for Apple Pay as this platform's "wallet" option. */
@Composable
private fun PreferredMethodSection(
    preferWallet: Boolean,
    onPreferWalletChange: (Boolean) -> Unit,
) {
    Column(modifier = Modifier.fillMaxWidth().stevarisCard()) {
        Text("Preferred payment method", style = MaterialTheme.typography.labelLarge)
        Spacer(Modifier.height(StevarisSpacing.sm))
        Row(horizontalArrangement = Arrangement.spacedBy(StevarisSpacing.sm)) {
            FilterChip(
                selected = !preferWallet,
                onClick = { onPreferWalletChange(false) },
                label = { Text("Saved card") },
            )
            FilterChip(
                selected = preferWallet,
                onClick = { onPreferWalletChange(true) },
                label = { Text("Google Pay") },
            )
        }
        Spacer(Modifier.height(StevarisSpacing.xs))
        Text(
            if (preferWallet) {
                "Starting a session opens the payment sheet, where Google Pay is shown when this device can use it. Saved card is still available there."
            } else {
                "Sessions are charged to your default saved card, with no extra confirmation step."
            },
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}

@Composable
private fun MethodRow(
    method: PaymentMethodDTO,
    isBusy: Boolean,
    onSetDefault: () -> Unit,
    onReplace: () -> Unit,
    onDelete: () -> Unit,
) {
    Row(
        modifier = Modifier.fillMaxWidth().stevarisCard(),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(Icons.Filled.CreditCard, contentDescription = null)
        Spacer(Modifier.width(StevarisSpacing.sm))
        Column(modifier = Modifier.weight(1f)) {
            Text("${(method.brand ?: "Card").replaceFirstChar { it.uppercase() }} \u2022\u2022\u2022\u2022 ${method.last4 ?: ""}")
            if (method.expMonth != null && method.expYear != null) {
                // Standard card convention "MM/YY" (e.g. "03/29"), matching
                // the iOS app's WalletView -- Kotlin string templates don't
                // apply locale grouping to Ints the way SwiftUI's `Text`
                // interpolation does, so this was never garbled the same
                // way ("2,029"), just inconsistent with card conventions.
                val mm = method.expMonth.toString().padStart(2, '0')
                val yy = (method.expYear % 100).toString().padStart(2, '0')
                Text(
                    "Expires $mm/$yy",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
        Column(horizontalAlignment = Alignment.End) {
            if (method.isDefault) {
                Text("Default", style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.primary)
            } else {
                TextButton(onClick = onSetDefault) { Text("Set as default", style = MaterialTheme.typography.labelSmall) }
            }
            Row {
                TextButton(onClick = onReplace, enabled = !isBusy) { Text("Replace", style = MaterialTheme.typography.labelSmall) }
                TextButton(onClick = onDelete) { Text("Remove", style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.error) }
            }
        }
    }
}
