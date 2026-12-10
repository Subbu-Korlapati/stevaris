package com.stevaris.app.features.onboarding

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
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
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.stevaris.app.core.designsystem.StevarisSpacing
import com.stevaris.app.core.designsystem.component.PrimaryButton

@Composable
fun LoginScreen(
    onBack: () -> Unit,
    onForgotPassword: (email: String) -> Unit,
    viewModel: LoginViewModel = hiltViewModel(),
) {
    val uiState by viewModel.uiState.collectAsStateWithLifecycle()
    val context = LocalContext.current

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text("Log in") },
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
            // Requires a Google Cloud Console Web OAuth client id in
            // local.properties (see app/build.gradle.kts's
            // googleWebClientId comment) -- without one,
            // GoogleCredentialSignIn.requestIdToken surfaces a clear
            // "not configured yet" error instead of a silent no-op.
            GoogleSignInButton(
                onClick = { viewModel.signInWithGoogle(context) },
                enabled = !uiState.isLoading,
                isLoading = uiState.isGoogleLoading,
            )
            Spacer(Modifier.height(StevarisSpacing.md))
            OrDivider()
            Spacer(Modifier.height(StevarisSpacing.md))

            OutlinedTextField(
                value = uiState.email,
                onValueChange = viewModel::onEmailChange,
                label = { Text("Email") },
                singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email),
                modifier = Modifier.fillMaxWidth(),
            )
            Spacer(Modifier.height(StevarisSpacing.sm))
            OutlinedTextField(
                value = uiState.password,
                onValueChange = viewModel::onPasswordChange,
                label = { Text("Password") },
                singleLine = true,
                visualTransformation = PasswordVisualTransformation(),
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                modifier = Modifier.fillMaxWidth(),
            )
            Spacer(Modifier.height(StevarisSpacing.xs))
            TextButton(onClick = { onForgotPassword(uiState.email) }) {
                Text("Forgot password?")
            }

            uiState.errorMessage?.let { message ->
                Text(message, color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodyMedium)
                Spacer(Modifier.height(StevarisSpacing.sm))
            }

            Spacer(Modifier.height(StevarisSpacing.sm))
            PrimaryButton(
                text = "Log in",
                onClick = viewModel::submit,
                isLoading = uiState.isLoading,
                enabled = uiState.email.isNotBlank() && uiState.password.isNotBlank() && !uiState.isGoogleLoading,
            )
        }
    }
}
