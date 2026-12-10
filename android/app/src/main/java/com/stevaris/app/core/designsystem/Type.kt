package com.stevaris.app.core.designsystem

import androidx.compose.material3.Typography
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp

/**
 * Rounded-design type scale, ported from `AppTheme.Typography`
 * (`.system(..., design: .rounded, weight: ...)`). `FontFamily.Rounded`-
 * equivalent isn't a stable public Compose API on every platform version,
 * so this uses the default sans-serif family with the same weights/sizes
 * as the Swift scale -- swap in a custom rounded `FontFamily` (e.g.
 * Google Fonts "Nunito"/"Varela Round") if the exact SF Rounded look needs
 * matching pixel-for-pixel.
 */
val StevarisTypography = Typography(
    displayLarge = TextStyle(fontFamily = FontFamily.Default, fontWeight = FontWeight.Bold, fontSize = 34.sp),
    titleLarge = TextStyle(fontFamily = FontFamily.Default, fontWeight = FontWeight.SemiBold, fontSize = 22.sp),
    titleMedium = TextStyle(fontFamily = FontFamily.Default, fontWeight = FontWeight.SemiBold, fontSize = 18.sp),
    headlineSmall = TextStyle(fontFamily = FontFamily.Default, fontWeight = FontWeight.SemiBold, fontSize = 17.sp),
    bodyLarge = TextStyle(fontFamily = FontFamily.Default, fontWeight = FontWeight.Normal, fontSize = 16.sp),
    bodyMedium = TextStyle(fontFamily = FontFamily.Default, fontWeight = FontWeight.Normal, fontSize = 14.sp),
    labelSmall = TextStyle(fontFamily = FontFamily.Default, fontWeight = FontWeight.Normal, fontSize = 12.sp),
)

/** Mirrors `AppTheme.Typography.monoNumeric` -- kWh/price readouts on the
 * active-session screen. */
val MonoNumericStyle = TextStyle(
    fontFamily = FontFamily.Monospace,
    fontWeight = FontWeight.SemiBold,
    fontSize = 28.sp,
)
