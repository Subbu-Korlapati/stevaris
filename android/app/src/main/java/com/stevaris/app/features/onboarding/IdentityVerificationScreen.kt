package com.stevaris.app.features.onboarding

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Tab
import androidx.compose.material3.TabRow
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.KeyboardType
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.stevaris.app.core.designsystem.StevarisSpacing
import com.stevaris.app.core.designsystem.component.CountryPhoneField
import com.stevaris.app.core.designsystem.component.PrimaryButton

/**
 * Direct port of `IdentityVerificationView.swift`: a mandatory gate shown
 * for [com.stevaris.app.core.auth.AuthState.PendingIdentityVerification],
 * two channels (email auto-sent at signup, mobile opt-in with a country
 * picker), 60s resend cooldown.
 */
@Composable
fun IdentityVerificationScreen(
    email: String?,
    viewModel: IdentityVerificationViewModel = hiltViewModel(),
) {
    val uiState by viewModel.uiState.collectAsStateWithLifecycle()

    Scaffold { padding ->
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding)
                .padding(StevarisSpacing.lg),
        ) {
            Text("Verify your identity", style = MaterialTheme.typography.titleLarge)
            Spacer(Modifier.height(StevarisSpacing.xs))
            Text(
                "This is a one-time check to keep charging sessions secure.",
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Spacer(Modifier.height(StevarisSpacing.md))

            val selectedTabIndex = if (uiState.channel == OtpChannel.EMAIL) 0 else 1
            TabRow(selectedTabIndex = selectedTabIndex) {
                Tab(
                    selected = selectedTabIndex == 0,
                    onClick = { viewModel.selectChannel(OtpChannel.EMAIL) },
                    text = { Text("Email") },
                )
                Tab(
                    selected = selectedTabIndex == 1,
                    onClick = { viewModel.selectChannel(OtpChannel.MOBILE) },
                    text = { Text("Mobile") },
                )
            }
            Spacer(Modifier.height(StevarisSpacing.md))

            if (uiState.channel == OtpChannel.EMAIL) {
                Text(
                    email?.let { "We sent a code to $it." } ?: "We sent a code to your email.",
                    style = MaterialTheme.typography.bodyMedium,
                )
            } else {
                CountryPhoneField(
                    selectedCountry = uiState.selectedCountry,
                    phoneNumber = uiState.phoneNumber,
                    onCountrySelected = viewModel::selectCountry,
                    onPhoneNumberChange = viewModel::onPhoneNumberChange,
                )
                Spacer(Modifier.height(StevarisSpacing.sm))
                if (!uiState.mobileCodeSent) {
                    PrimaryButton(
                        text = "Send code",
                        onClick = viewModel::sendMobileOtp,
                        isLoading = uiState.isSending,
                        enabled = uiState.phoneNumber.isNotBlank(),
                    )
                }
            }

            if (uiState.channel == OtpChannel.EMAIL || uiState.mobileCodeSent) {
                Spacer(Modifier.height(StevarisSpacing.md))
                OutlinedTextField(
                    value = uiState.code,
                    onValueChange = viewModel::onCodeChange,
                    label = { Text("6-digit code") },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.NumberPassword),
                    modifier = Modifier.fillMaxWidth(),
                )
                Spacer(Modifier.height(StevarisSpacing.xs))
                TextButton(
                    onClick = {
                        if (uiState.channel == OtpChannel.EMAIL) viewModel.resendEmailOtp() else viewModel.sendMobileOtp()
                    },
                    enabled = uiState.resendCooldownSeconds == 0 && !uiState.isSending,
                ) {
                    Text(
                        if (uiState.resendCooldownSeconds > 0) "Resend code in ${uiState.resendCooldownSeconds}s" else "Resend code",
                    )
                }

                uiState.infoMessage?.let { message ->
                    Text(
                        message,
                        color = MaterialTheme.colorScheme.primary,
                        style = MaterialTheme.typography.bodyMedium,
                    )
                    Spacer(Modifier.height(StevarisSpacing.sm))
                }

                uiState.errorMessage?.let { message ->
                    Text(message, color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodyMedium)
                    Spacer(Modifier.height(StevarisSpacing.sm))
                }

                Spacer(Modifier.height(StevarisSpacing.sm))
                PrimaryButton(
                    text = "Verify",
                    onClick = viewModel::verify,
                    isLoading = uiState.isVerifying,
                    enabled = uiState.code.length == 6,
                )
            }
        }
    }
}