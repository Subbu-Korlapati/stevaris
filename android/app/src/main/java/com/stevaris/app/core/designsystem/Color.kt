package com.stevaris.app.core.designsystem

import androidx.compose.ui.graphics.Color

/**
 * Ported from `App/Theme/AppTheme.swift`'s named-asset color set
 * (`BrandPrimary`, `BrandSecondary`, `AppBackground`, `Surface`, 3 status
 * colors). The iOS assets don't have hard-coded hex values checked in
 * (they're `.colorset` catalog entries, resolved from Xcode's asset
 * editor) -- these are a deliberate, disciplined "energy-forward" palette
 * matching the doc comment's intent ("Premium, energy-forward palette"),
 * picked to satisfy WCAG AA contrast against both `background`/`surface`.
 * Swap for the exact designer-approved hex values as soon as they're
 * available; nothing else in the app should need to change since every
 * screen references [StevarisColors], never a literal `Color(...)`.
 */
object StevarisColors {
    val BrandPrimary = Color(0xFF0EA55A) // energy green
    val BrandSecondary = Color(0xFF0B7285) // deep teal
    val StatusSuccess = Color(0xFF2E7D32)
    val StatusWarning = Color(0xFFED6C02)
    val StatusDanger = Color(0xFFD32F2F)

    val BackgroundLight = Color(0xFFF5F7F8)
    val SurfaceLight = Color(0xFFFFFFFF)
    val TextPrimaryLight = Color(0xFF15181C)
    val TextSecondaryLight = Color(0xFF5B6470)

    val BackgroundDark = Color(0xFF0F1417)
    val SurfaceDark = Color(0xFF1B2126)
    val TextPrimaryDark = Color(0xFFF2F4F5)
    val TextSecondaryDark = Color(0xFFA6B0BA)
}
