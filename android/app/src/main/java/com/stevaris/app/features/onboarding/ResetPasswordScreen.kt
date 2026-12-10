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
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.stevaris.app.core.designsystem.StevarisSpacing
import com.stevaris.app.core.designsystem.component.PrimaryButton

@Composable
fun ResetPasswordScreen(viewModel: ResetPasswordViewModel = hiltViewModel()) {
    val uiState by viewModel.uiState.collectAsStateWithLifecycle()

    Scaffold { padding ->
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding)
                .padding(StevarisSpacing.lg),
        ) {
            Text("Choose a new password", style = MaterialTheme.typography.titleLarge)
            Spacer(Modifier.height(StevarisSpacing.md))

            if (uiState.submitted) {
                Text("Password updated.", style = MaterialTheme.typography.bodyLarge)
                Spacer(Modifier.height(StevarisSpacing.md))
                PrimaryButton(text = "Continue to sign in", onClick = viewModel::onDoneTappedAfterSuccess)
            } else {
                OutlinedTextField(
                    value = uiState.newPassword,
                    onValueChange = viewModel::onNewPasswordChange,
                    label = { Text("New password") },
                    singleLine = true,
                    visualTransformation = PasswordVisualTransformation(),
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                    modifier = Modifier.fillMaxWidth(),
                )
                Spacer(Modifier.height(StevarisSpacing.sm))
                OutlinedTextField(
                    value = uiState.confirmPassword,
                    onValueChange = viewModel::onConfirmPasswordChange,
                    label = { Text("Confirm password") },
                    singleLine = true,
                    visualTransformation = PasswordVisualTransformation(),
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                    modifier = Modifier.fillMaxWidth(),
                )
                uiState.errorMessage?.let { message ->
                    Spacer(Modifier.height(StevarisSpacing.sm))
                    Text(message, color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodyMedium)
                }
                Spacer(Modifier.height(StevarisSpacing.md))
                PrimaryButton(
                    text = "Update password",
                    onClick = viewModel::submit,
                    isLoading = uiState.isLoading,
                    enabled = uiState.newPassword.isNotBlank() && uiState.confirmPassword.isNotBlank(),
                )
                Spacer(Modifier.height(StevarisSpacing.sm))
                // Matches iOS's destructive "Cancel" -- this screen is
                // only reached via a password-reset deep link with no
                // back button, so this is the only way out.
                TextButton(onClick = viewModel::cancel, enabled = !uiState.isLoading) {
                    Text("Cancel", color = MaterialTheme.colorScheme.error)
                }
            }
        }
    }
}
