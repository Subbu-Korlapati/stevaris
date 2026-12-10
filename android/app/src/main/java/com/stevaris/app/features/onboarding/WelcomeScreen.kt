package com.stevaris.app.features.onboarding

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.stevaris.app.core.designsystem.StevarisSpacing
import com.stevaris.app.core.designsystem.component.PrimaryButton
import com.stevaris.app.core.designsystem.component.SecondaryButton

/**
 * Direct layout port of `OnboardingRootView.swift`'s `WelcomeView`: brand
 * mark, then "Sign up" (primary) / "Log in" (secondary) actions. iOS also
 * shows Google/Apple buttons directly on the sign-up and login sheets
 * (`SignUpView`/`LoginSheetView`, identical layout) -- ported onto
 * [RegisterScreen]/[LoginScreen] here instead of this landing screen,
 * matching the same two-screens-not-three shape.
 */
@Composable
fun WelcomeScreen(onSignUp: () -> Unit, onLogIn: () -> Unit) {
    Column(
        modifier = Modifier
            .fillMaxSize()
            .padding(StevarisSpacing.lg),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Bottom,
    ) {
        Column(
            modifier = Modifier.weight(1f).fillMaxWidth(),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.Center,
        ) {
            Text("⚡", style = MaterialTheme.typography.displayLarge)
            Spacer(Modifier.height(StevarisSpacing.md))
            Text(
                "Stevaris",
                style = MaterialTheme.typography.titleLarge,
                fontWeight = FontWeight.Bold,
            )
            Spacer(Modifier.height(StevarisSpacing.xs))
            Text(
                "Find a charger. Plug in. Go.",
                style = MaterialTheme.typography.bodyLarge,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }

        PrimaryButton(text = "Sign up", onClick = onSignUp)
        Spacer(Modifier.height(StevarisSpacing.sm))
        SecondaryButton(text = "Log in", onClick = onLogIn)
        Spacer(Modifier.height(StevarisSpacing.lg))
    }
}

/**
 * Shared "OR" divider between the Google button and the email/password
 * fields -- identical on [LoginScreen] and [RegisterScreen], matching
 * `SignUpView`/`LoginSheetView`'s layout.
 */
@Composable
internal fun OrDivider() {
    Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
        HorizontalDivider(modifier = Modifier.weight(1f))
        Text(
            "  OR  ",
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        HorizontalDivider(modifier = Modifier.weight(1f))
    }
}
