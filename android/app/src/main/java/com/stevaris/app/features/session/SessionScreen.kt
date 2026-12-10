package com.stevaris.app.features.session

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
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Slider
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.stevaris.app.core.common.Money
import com.stevaris.app.core.designsystem.StevarisColors
import com.stevaris.app.core.designsystem.StevarisSpacing
import com.stevaris.app.core.designsystem.component.PrimaryButton
import com.stevaris.app.core.designsystem.component.stevarisCard
import com.stevaris.app.core.network.dto.SessionStatus
import com.stevaris.app.core.payments.rememberPaymentSheetConfiguration
import com.stevaris.app.core.session.LiveSessionSnapshot
import com.stevaris.app.core.session.SessionStateCopy
import com.stevaris.app.core.session.SessionStateMachine
import com.stevaris.app.core.session.SessionUiState
import com.stripe.android.paymentsheet.PaymentSheetResult
import com.stripe.android.paymentsheet.rememberPaymentSheet
import androidx.compose.runtime.LaunchedEffect

/**
 * Pre-charge review ("estimate") through to the finished/failed outcome,
 * all in one screen switching on [SessionPhase] -- direct port of
 * `EstimateView.swift`, which likewise hosts `ActiveSessionView` inline
 * rather than as a separate push. `StationDetailScreen`'s primary CTA is
 * the only entry point.
 */
@Composable
fun SessionScreen(
    onBack: () -> Unit,
    onOpenReceipt: (String) -> Unit = {},
    onOpenProof: (String) -> Unit = {},
    onOpenWallet: () -> Unit = {},
    viewModel: SessionViewModel = hiltViewModel(),
    liveMetrics: LiveMetricsViewModel = hiltViewModel(),
) {
    val phase by viewModel.phase.collectAsStateWithLifecycle()
    val preferWallet by viewModel.preferWallet.collectAsStateWithLifecycle()
    val snapshot by liveMetrics.snapshot.collectAsStateWithLifecycle()
    val currentPhase = rememberUpdatedState(phase)
    val configuration = rememberPaymentSheetConfiguration()

    val paymentSheet = rememberPaymentSheet { result ->
        val confirming = currentPhase.value as? SessionPhase.RequiresPaymentConfirmation
        when (result) {
            is PaymentSheetResult.Completed -> confirming?.let { viewModel.paymentConfirmed(it.intentId) }
            is PaymentSheetResult.Canceled -> viewModel.markFailed("Payment was canceled.")
            is PaymentSheetResult.Failed -> viewModel.markFailed(result.error.message ?: "Payment failed.")
        }
    }

    LaunchedEffect(phase) {
        val confirming = phase as? SessionPhase.RequiresPaymentConfirmation
        if (confirming != null) {
            paymentSheet.presentWithPaymentIntent(confirming.clientSecret, configuration)
        }
    }

    LaunchedEffect(phase, snapshot?.state) {
        val status = phase.sessionStatusOrNull()
        if (status?.transactionId != null && !viewModel.resolvedState(status, snapshot?.state).isTerminal) {
            liveMetrics.connect(status.id)
        } else {
            liveMetrics.disconnect()
        }
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(sessionTitle(phase)) },
                navigationIcon = {
                    IconButton(onClick = onBack) {
                        Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Back")
                    }
                },
            )
        },
    ) { padding ->
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding)
                .padding(StevarisSpacing.lg)
                .verticalScroll(rememberScrollState()),
        ) {
            when (val current = phase) {
                SessionPhase.Estimating -> LoadingRow("Getting a quote\u2026")
                is SessionPhase.Reviewing -> ReviewContent(
                    estimate = current.estimate,
                    preferWallet = preferWallet,
                    onPreferWalletChange = viewModel::setPreferWallet,
                    onPayAndCharge = { estKwh -> viewModel.authorize(estKwh, preferWallet = preferWallet) },
                )
                SessionPhase.Authorizing -> LoadingRow("Placing hold\u2026")
                SessionPhase.Resuming -> LoadingRow("Reconnecting\u2026")
                is SessionPhase.RequiresPaymentConfirmation -> Column(
                    horizontalAlignment = Alignment.CenterHorizontally,
                    modifier = Modifier.fillMaxWidth().padding(top = StevarisSpacing.xl),
                ) {
                    Text("Confirm payment", style = MaterialTheme.typography.headlineSmall)
                    Text(
                        "A secure payment step is required to start this session.",
                        style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                    Spacer(Modifier.height(StevarisSpacing.md))
                    CircularProgressIndicator()
                }
                is SessionPhase.Active -> ActiveSessionContent(
                    status = current.status,
                    snapshot = snapshot,
                    resolvedState = viewModel.resolvedState(current.status, snapshot?.state),
                    onStop = { viewModel.stop(current.status.id) },
                    onRetry = { viewModel.loadEstimate() },
                    onOpenReceipt = { onOpenReceipt(current.status.id) },
                    onOpenProof = { onOpenProof(current.status.id) },
                    onOpenWallet = onOpenWallet,
                )
                is SessionPhase.Stopping -> ActiveSessionContent(
                    status = current.status,
                    snapshot = snapshot,
                    resolvedState = viewModel.resolvedState(current.status, snapshot?.state),
                    onStop = {},
                    onRetry = { viewModel.loadEstimate() },
                    onOpenReceipt = { onOpenReceipt(current.status.id) },
                    onOpenProof = { onOpenProof(current.status.id) },
                    onOpenWallet = onOpenWallet,
                )
                is SessionPhase.Finished -> ActiveSessionContent(
                    status = current.status,
                    snapshot = snapshot,
                    resolvedState = viewModel.resolvedState(current.status, snapshot?.state),
                    onStop = {},
                    onRetry = { viewModel.loadEstimate() },
                    onOpenReceipt = { onOpenReceipt(current.status.id) },
                    onOpenProof = { onOpenProof(current.status.id) },
                    onOpenWallet = onOpenWallet,
                )
                is SessionPhase.Failed -> Column(modifier = Modifier.fillMaxWidth()) {
                    Text(current.message, color = MaterialTheme.colorScheme.error)
                    Spacer(Modifier.height(StevarisSpacing.md))
                    PrimaryButton(text = "Try again", onClick = { viewModel.retry() })
                }
            }
        }
    }
}

private fun SessionPhase.sessionStatusOrNull(): SessionStatus? = when (this) {
    is SessionPhase.Active -> status
    is SessionPhase.Stopping -> status
    is SessionPhase.Finished -> status
    else -> null
}

private fun sessionTitle(phase: SessionPhase): String = when (phase) {
    is SessionPhase.Active, is SessionPhase.Stopping, is SessionPhase.Finished, SessionPhase.Resuming ->
        "Active session"
    else -> "Review"
}

@Composable
private fun LoadingRow(label: String) {
    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        modifier = Modifier.fillMaxWidth().padding(top = StevarisSpacing.xl),
    ) {
        CircularProgressIndicator()
        Spacer(Modifier.height(StevarisSpacing.sm))
        Text(label, style = MaterialTheme.typography.bodyMedium)
    }
}

@Composable
private fun ReviewContent(
    estimate: com.stevaris.app.core.network.dto.EstimateResponse,
    preferWallet: Boolean,
    onPreferWalletChange: (Boolean) -> Unit,
    onPayAndCharge: (Double) -> Unit,
) {
    var estKwh by remember { mutableDoubleStateOf(20.0) }

    Column {
        Column(modifier = Modifier.fillMaxWidth().stevarisCard()) {
            Text("Estimated hold", style = MaterialTheme.typography.labelLarge)
            Text(estimate.pricePerKwhDisplay + "/kWh", style = MaterialTheme.typography.headlineSmall)
            if (estimate.isPeak) {
                Text(
                    "Peak pricing applies",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.tertiary,
                )
            }
        }
        Spacer(Modifier.height(StevarisSpacing.md))
        Slider(value = estKwh.toFloat(), onValueChange = { estKwh = it.toDouble() }, valueRange = 5f..100f, steps = 18)
        Text(
            "${estKwh.toInt()} kWh estimated",
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        Spacer(Modifier.height(StevarisSpacing.md))
        Text(
            "Pay with",
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        Spacer(Modifier.height(StevarisSpacing.xs))
        Row(horizontalArrangement = Arrangement.spacedBy(StevarisSpacing.sm)) {
            FilterChip(selected = !preferWallet, onClick = { onPreferWalletChange(false) }, label = { Text("Saved card") })
            FilterChip(selected = preferWallet, onClick = { onPreferWalletChange(true) }, label = { Text("Google Pay") })
        }
        Spacer(Modifier.height(StevarisSpacing.xs))
        Text(
            if (preferWallet) {
                "Pay & charge opens the payment sheet. Google Pay is on that sheet when this device can use it."
            } else {
                "Pay & charge uses your default saved card."
            },
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        Spacer(Modifier.height(StevarisSpacing.lg))
        PrimaryButton(text = "Pay & charge", onClick = { onPayAndCharge(estKwh) })
    }
}

/**
 * Renders whatever [SessionStateMachine.resolve] says the session is doing
 * right now. Money comes from the REST poll. Power, energy, and running cost
 * come from [snapshot], the same split as `ActiveSessionView.swift`.
 */
@Composable
private fun ActiveSessionContent(
    status: SessionStatus,
    snapshot: LiveSessionSnapshot?,
    resolvedState: SessionUiState,
    onStop: () -> Unit,
    onRetry: () -> Unit,
    onOpenReceipt: () -> Unit,
    onOpenProof: () -> Unit,
    onOpenWallet: () -> Unit,
) {
    val copy = SessionStateMachine.copy(resolvedState)
    val titleColor = when (resolvedState) {
        SessionUiState.ChargingConfirmed, is SessionUiState.Captured -> StevarisColors.StatusSuccess
        SessionUiState.StartFailed, SessionUiState.Incomplete, SessionUiState.Failed -> MaterialTheme.colorScheme.error
        else -> MaterialTheme.colorScheme.onSurface
    }

    Column(modifier = Modifier.fillMaxWidth().stevarisCard(), horizontalAlignment = Alignment.CenterHorizontally) {
        Text(copy.title, style = MaterialTheme.typography.headlineSmall, color = titleColor)
        Spacer(Modifier.height(StevarisSpacing.sm))

        when (resolvedState) {
            SessionUiState.WaitingForHandshake -> {
                Text("Payment authorized", color = StevarisColors.StatusSuccess)
                Text("Charger reserved", color = StevarisColors.StatusSuccess)
                Spacer(Modifier.height(StevarisSpacing.sm))
                CircularProgressIndicator()
                Spacer(Modifier.height(StevarisSpacing.sm))
                Text("Waiting for the charger to confirm\u2026", style = MaterialTheme.typography.bodyMedium)
            }
            SessionUiState.ChargingConfirmed, SessionUiState.Paused, SessionUiState.StopRequested, SessionUiState.Finalizing -> {
                if (snapshot != null) {
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceEvenly) {
                        Metric(snapshot.powerKw?.let { "%.1f kW".format(it) } ?: "\u2014", "Power")
                        Metric(snapshot.energyKwh?.let { "%.2f kWh".format(it) } ?: "\u2014", "Energy")
                    }
                    val cost = snapshot.runningCost
                    val currency = snapshot.currency ?: status.currency
                    if (cost != null && currency != null) {
                        Text(Money.format(cost, currency), style = MaterialTheme.typography.headlineMedium)
                        Text(
                            "Running cost",
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                } else {
                    status.amountAuthorized?.let { authorized ->
                        status.currency?.let { currency ->
                            Text("Hold placed", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            Text(Money.format(authorized, currency), style = MaterialTheme.typography.headlineMedium)
                        }
                    }
                    Text(
                        "Connecting to live meter\u2026",
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                if (resolvedState == SessionUiState.StopRequested || resolvedState == SessionUiState.Finalizing) {
                    Spacer(Modifier.height(StevarisSpacing.sm))
                    CircularProgressIndicator()
                }
            }
            else -> {
                if (resolvedState is SessionUiState.Captured) {
                    status.amountCaptured?.let { captured ->
                        status.currency?.let { currency ->
                            Text(Money.format(captured, currency), style = MaterialTheme.typography.headlineMedium)
                            Text(
                                "Charged",
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }
                }
            }
        }

        Spacer(Modifier.height(StevarisSpacing.sm))
        Text(
            copy.message,
            style = MaterialTheme.typography.bodySmall,
            color = if (resolvedState == SessionUiState.Paused) StevarisColors.StatusWarning else MaterialTheme.colorScheme.onSurfaceVariant,
        )
        Spacer(Modifier.height(StevarisSpacing.md))

        if (resolvedState == SessionUiState.WaitingForHandshake ||
            resolvedState == SessionUiState.ChargingConfirmed ||
            resolvedState == SessionUiState.Paused
        ) {
            PrimaryButton(text = "Stop charging", onClick = onStop, isDestructive = true)
        } else if (resolvedState.isTerminal) {
            when (copy.action) {
                SessionStateCopy.Action.VIEW_RECEIPT -> PrimaryButton(text = "View receipt", onClick = onOpenReceipt)
                SessionStateCopy.Action.VIEW_PROOF -> PrimaryButton(text = "View session proof", onClick = onOpenProof)
                SessionStateCopy.Action.MANAGE_PAYMENT_METHODS -> PrimaryButton(text = "Update payment method", onClick = onOpenWallet)
                SessionStateCopy.Action.RETRY -> PrimaryButton(text = "Try again", onClick = onRetry)
                null -> Unit
            }
        }
    }
}

@Composable
private fun Metric(value: String, label: String) {
    Column(horizontalAlignment = Alignment.CenterHorizontally) {
        Text(value, style = MaterialTheme.typography.headlineSmall)
        Text(label, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}
