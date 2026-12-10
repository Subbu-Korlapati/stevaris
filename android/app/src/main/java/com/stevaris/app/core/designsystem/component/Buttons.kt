package com.stevaris.app.core.designsystem.component

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.dp
import com.stevaris.app.core.designsystem.StevarisColors
import com.stevaris.app.core.designsystem.StevarisRadius

/**
 * Direct port of `AppTheme.swift`'s `PrimaryButtonStyle` -- the app's main
 * call-to-action shape ("Start charging", "Pay & charge", "Sign up", ...).
 * `isLoading` shows a spinner in place of the label and disables taps,
 * matching every onboarding/session screen's in-flight submit state.
 */
@Composable
fun PrimaryButton(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    isLoading: Boolean = false,
    isDestructive: Boolean = false,
) {
    Button(
        onClick = onClick,
        enabled = enabled && !isLoading,
        modifier = modifier
            .fillMaxWidth()
            .height(52.dp),
        shape = RoundedCornerShape(StevarisRadius.control),
        colors = ButtonDefaults.buttonColors(
            containerColor = if (isDestructive) StevarisColors.StatusDanger else MaterialTheme.colorScheme.primary,
            contentColor = Color.White,
        ),
        contentPadding = PaddingValues(vertical = 16.dp),
    ) {
        if (isLoading) {
            CircularProgressIndicator(modifier = Modifier.size(20.dp), color = Color.White, strokeWidth = 2.dp)
        } else {
            Text(text, style = MaterialTheme.typography.headlineSmall)
        }
    }
}

/**
 * Direct port of `AppTheme.swift`'s `SecondaryButtonStyle` -- a neutral
 * filled pill sitting under a [PrimaryButton] (e.g. "Log in" under
 * "Sign up" on the welcome screen), same footprint but without competing
 * for attention.
 */
@Composable
fun SecondaryButton(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
) {
    OutlinedButton(
        onClick = onClick,
        enabled = enabled,
        modifier = modifier
            .fillMaxWidth()
            .height(52.dp),
        shape = RoundedCornerShape(StevarisRadius.control),
        contentPadding = PaddingValues(vertical = 16.dp),
    ) {
        Text(text, style = MaterialTheme.typography.headlineSmall)
    }
}
