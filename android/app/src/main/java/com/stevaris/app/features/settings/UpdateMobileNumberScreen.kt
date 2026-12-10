package com.stevaris.app.features.settings

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.KeyboardType
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.stevaris.app.core.designsystem.StevarisSpacing
import com.stevaris.app.core.designsystem.component.CountryPhoneField
import com.stevaris.app.core.designsystem.component.PrimaryButton

/** Direct port of `UpdateMobileNumberView.swift`, reached from Settings'
 * "Add/Update mobile" row -- same send/verify OTP pair as
 * [com.stevaris.app.features.onboarding.IdentityVerificationScreen]'s
 * mobile tab. */
@Composable
fun UpdateMobileNumberScreen(
    onBack: () -> Unit,
    viewModel: UpdateMobileNumberViewModel = hiltViewModel(),
) {
    val uiState by viewModel.uiState.collectAsStateWithLifecycle()

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Add/update mobile") },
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
                .padding(StevarisSpacing.lg),
        ) {
            if (uiState.submitted) {
                Text("Mobile number verified.", style = MaterialTheme.typography.bodyLarge)
                Spacer(Modifier.height(StevarisSpacing.md))
                PrimaryButton(text = "Done", onClick = onBack)
                return@Column
            }

            CountryPhoneField(
                selectedCountry = uiState.selectedCountry,
                phoneNumber = uiState.phoneNumber,
                onCountrySelected = viewModel::selectCountry,
                onPhoneNumberChange = viewModel::onPhoneNumberChange,
            )
            Spacer(Modifier.height(StevarisSpacing.sm))
            if (!uiState.codeSent) {
                PrimaryButton(
                    text = "Send code",
                    onClick = viewModel::sendCode,
                    isLoading = uiState.isSending,
                    enabled = uiState.phoneNumber.isNotBlank(),
                )
            }

            if (uiState.codeSent) {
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
                    onClick = viewModel::sendCode,
                    enabled = uiState.resendCooldownSeconds == 0 && !uiState.isSending,
                ) {
                    Text(
                        if (uiState.resendCooldownSeconds > 0) "Resend code in ${uiState.resendCooldownSeconds}s" else "Resend code",
                    )
                }

                uiState.infoMessage?.let { message ->
                    Text(message, color = MaterialTheme.colorScheme.primary, style = MaterialTheme.typography.bodyMedium)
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
