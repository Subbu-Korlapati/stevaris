package com.stevaris.app.core.designsystem

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable

private val LightColors = lightColorScheme(
    primary = StevarisColors.BrandPrimary,
    secondary = StevarisColors.BrandSecondary,
    background = StevarisColors.BackgroundLight,
    surface = StevarisColors.SurfaceLight,
    onBackground = StevarisColors.TextPrimaryLight,
    onSurface = StevarisColors.TextPrimaryLight,
    error = StevarisColors.StatusDanger,
)

private val DarkColors = darkColorScheme(
    primary = StevarisColors.BrandPrimary,
    secondary = StevarisColors.BrandSecondary,
    background = StevarisColors.BackgroundDark,
    surface = StevarisColors.SurfaceDark,
    onBackground = StevarisColors.TextPrimaryDark,
    onSurface = StevarisColors.TextPrimaryDark,
    error = StevarisColors.StatusDanger,
)

/**
 * Root theme wrapper -- the Compose equivalent of applying `AppTheme`
 * throughout the SwiftUI view hierarchy. Wrap the entire app content in
 * this exactly once, in `MainActivity`.
 */
@Composable
fun StevarisTheme(
    darkTheme: Boolean = isSystemInDarkTheme(),
    content: @Composable () -> Unit,
) {
    val colorScheme = if (darkTheme) DarkColors else LightColors
    MaterialTheme(
        colorScheme = colorScheme,
        typography = StevarisTypography,
        content = content,
    )
}
