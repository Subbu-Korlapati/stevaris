package com.stevaris.app.core.designsystem.component

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.unit.dp
import com.stevaris.app.core.designsystem.StevarisRadius
import com.stevaris.app.core.designsystem.StevarisSpacing

/**
 * Direct port of `AppTheme.swift`'s `CardBackground`/`cardStyle()` view
 * modifier -- most screens (station detail, session status, wallet rows)
 * live inside one of these.
 */
@Composable
fun Modifier.stevarisCard(): Modifier = this
    .shadow(elevation = 6.dp, shape = RoundedCornerShape(StevarisRadius.card))
    .clip(RoundedCornerShape(StevarisRadius.card))
    .background(MaterialTheme.colorScheme.surface)
    .padding(StevarisSpacing.md)
