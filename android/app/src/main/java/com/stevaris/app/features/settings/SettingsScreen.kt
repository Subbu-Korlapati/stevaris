package com.stevaris.app.features.settings

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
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
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.automirrored.filled.Logout
import androidx.compose.material.icons.filled.AccountCircle
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.stevaris.app.core.common.Money
import com.stevaris.app.core.designsystem.StevarisSpacing
import com.stevaris.app.core.designsystem.component.stevarisCard
import com.stevaris.app.core.network.dto.Profile

/**
 * Profile + security settings + lifetime stats + vehicles + sign out +
 * account deletion. Same section order as `SettingsView.swift`.
 */
@Composable
fun SettingsScreen(
    onChangePassword: () -> Unit = {},
    onUpdateEmail: () -> Unit = {},
    onUpdateMobile: () -> Unit = {},
    onVehicles: () -> Unit = {},
    viewModel: SettingsViewModel = hiltViewModel(),
) {
    val uiState by viewModel.uiState.collectAsStateWithLifecycle()

    // Re-fires every time this screen becomes visible again (not just on
    // first composition) -- matches `SettingsView.swift`'s `.onAppear`
    // (deliberately not `.task`), so returning from ChangePasswordScreen/
    // UpdateEmailScreen/UpdateMobileNumberScreen picks up whatever just
    // changed (e.g. the new phone number).
    LifecycleResumeEffect(Unit) {
        viewModel.loadProfile()
        onPauseOrDispose {}
    }

    Scaffold(topBar = { TopAppBar(title = { Text("Settings") }) }) { padding ->
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding)
                .padding(StevarisSpacing.lg)
                .verticalScroll(rememberScrollState()),
        ) {
            ProfileHeader(email = uiState.email, profile = uiState.profile)

            Spacer(Modifier.height(StevarisSpacing.lg))
            SectionLabel("Account")
            Column(modifier = Modifier.fillMaxWidth().stevarisCard()) {
                uiState.profile?.let { profile ->
                    InfoRow("Email", profile.email ?: uiState.email ?: "\u2014")
                    profile.fullName?.let { InfoRow("Name", it) }
                    InfoRow("Phone", profile.phone ?: "Not added")
                } ?: InfoRow("Email", uiState.email ?: "\u2014")
            }

            Spacer(Modifier.height(StevarisSpacing.lg))
            SectionLabel("Security")
            Column(modifier = Modifier.fillMaxWidth().stevarisCard()) {
                SettingsRow(label = "Change password", onClick = onChangePassword)
                Spacer(Modifier.height(StevarisSpacing.sm))
                SettingsRow(label = "Update email", onClick = onUpdateEmail)
                Spacer(Modifier.height(StevarisSpacing.sm))
                SettingsRow(
                    label = if (uiState.profile?.phone == null) "Add mobile number" else "Update mobile number",
                    onClick = onUpdateMobile,
                )
            }

            uiState.profile?.stats?.let { stats ->
                Spacer(Modifier.height(StevarisSpacing.lg))
                SectionLabel("Lifetime")
                Column(modifier = Modifier.fillMaxWidth().stevarisCard()) {
                    InfoRow("Sessions", stats.totalSessions.toString())
                    val spend = stats.sortedSpendByCurrency
                    if (spend.isEmpty()) {
                        InfoRow("Total spend", Money.format(0, "EUR"))
                    } else {
                        // One line per currency the customer has actually
                        // spent in -- charging in more than one market/
                        // currency is a real scenario post global-expansion,
                        // so there is no single meaningful summed total.
                        spend.forEach { (currency, minorUnits) ->
                            InfoRow(
                                if (spend.size > 1) "Total spend ($currency)" else "Total spend",
                                Money.format(minorUnits, currency),
                            )
                        }
                    }
                }
            }

            Spacer(Modifier.height(StevarisSpacing.lg))
            Column(modifier = Modifier.fillMaxWidth().stevarisCard()) {
                SettingsRow(label = "My vehicles", onClick = onVehicles)
            }
            Text(
                "Optional. Helps flag connector mismatches before you plug in.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(top = StevarisSpacing.xs),
            )

            Spacer(Modifier.height(StevarisSpacing.lg))
            Column(modifier = Modifier.fillMaxWidth().stevarisCard()) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable(onClick = viewModel::signOut)
                        .padding(vertical = StevarisSpacing.xs),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Icon(
                            Icons.AutoMirrored.Filled.Logout,
                            contentDescription = null,
                            tint = MaterialTheme.colorScheme.error,
                            modifier = Modifier.height(20.dp),
                        )
                        Spacer(Modifier.width(StevarisSpacing.sm))
                        Text("Log out", style = MaterialTheme.typography.bodyLarge, color = MaterialTheme.colorScheme.error)
                    }
                    if (uiState.isSigningOut) {
                        CircularProgressIndicator(modifier = Modifier.height(18.dp))
                    }
                }
            }

            Spacer(Modifier.height(StevarisSpacing.lg))
            SectionLabel("Danger Zone", color = MaterialTheme.colorScheme.error)
            Column(modifier = Modifier.fillMaxWidth().stevarisCard()) {
                SettingsRow(
                    label = "Delete account",
                    onClick = viewModel::requestDeleteAccount,
                    labelColor = MaterialTheme.colorScheme.error,
                )
            }

            uiState.deleteErrorMessage?.let { message ->
                Spacer(Modifier.height(StevarisSpacing.sm))
                Text(message, color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodyMedium)
            }

            Spacer(Modifier.height(StevarisSpacing.lg))
        }
    }

    if (uiState.showDeleteConfirmation) {
        AlertDialog(
            onDismissRequest = viewModel::dismissDeleteConfirmation,
            title = { Text("Delete account?") },
            text = { Text("This permanently deletes your account and can't be undone.") },
            confirmButton = {
                TextButton(onClick = viewModel::confirmDeleteAccount, enabled = !uiState.isDeletingAccount) {
                    Text("Delete", color = MaterialTheme.colorScheme.error)
                }
            },
            dismissButton = {
                TextButton(onClick = viewModel::dismissDeleteConfirmation, enabled = !uiState.isDeletingAccount) {
                    Text("Cancel")
                }
            },
        )
    }
}

@Composable
private fun ProfileHeader(email: String?, profile: Profile?) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .stevarisCard(),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Icon(
            Icons.Filled.AccountCircle,
            contentDescription = null,
            modifier = Modifier.height(56.dp),
            tint = MaterialTheme.colorScheme.primary,
        )
        Spacer(Modifier.height(StevarisSpacing.sm))
        Text(profile?.fullName ?: email ?: "Signed in", style = MaterialTheme.typography.headlineSmall)
    }
}

@Composable
private fun SectionLabel(text: String, color: androidx.compose.ui.graphics.Color = MaterialTheme.colorScheme.onSurfaceVariant) {
    Text(text, style = MaterialTheme.typography.labelLarge, color = color)
    Spacer(Modifier.height(StevarisSpacing.xs))
}

@Composable
private fun InfoRow(label: String, value: String) {
    Row(
        modifier = Modifier.fillMaxWidth().padding(vertical = StevarisSpacing.xs),
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        Text(label, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(value, style = MaterialTheme.typography.bodyMedium)
    }
}

@Composable
private fun SettingsRow(
    label: String,
    onClick: () -> Unit,
    labelColor: androidx.compose.ui.graphics.Color = MaterialTheme.colorScheme.onSurface,
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick)
            .padding(vertical = StevarisSpacing.xs),
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        Text(label, style = MaterialTheme.typography.bodyLarge, color = labelColor)
        Icon(
            Icons.AutoMirrored.Filled.KeyboardArrowRight,
            contentDescription = null,
            tint = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}
