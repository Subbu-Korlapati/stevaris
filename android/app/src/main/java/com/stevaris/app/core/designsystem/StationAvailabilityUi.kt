package com.stevaris.app.core.designsystem

import androidx.compose.ui.graphics.Color
import com.stevaris.app.core.common.StationAvailability

/**
 * UI-layer color mapping for [StationAvailability] -- kept OUT of
 * `core.common` deliberately (that package stays zero-Android-import per
 * `docs/ARCHITECTURE.md` §2/§11, so it's unit-testable without
 * Robolectric), mirroring how `Money`/`ConnectorCompatibility` stay pure
 * and any Compose-specific rendering lives at the call site instead.
 * Direct port of `Shared/StationAvailability.swift`'s `color` property.
 */
val StationAvailability.color: Color
    get() = when (this) {
        // `.preparing` reads as success, not warning, now that it
        // `allowsNewSession` -- an orange/warning tint would wrongly
        // signal "wait" for a connector that's actually immediately
        // startable.
        StationAvailability.AVAILABLE, StationAvailability.PREPARING -> StevarisColors.StatusSuccess
        StationAvailability.IN_USE, StationAvailability.FINISHING, StationAvailability.RESERVED ->
            StevarisColors.StatusWarning
        StationAvailability.UNAVAILABLE -> StevarisColors.StatusDanger
        // Grey, not danger: OFFLINE is "we can't reach it", which is not the
        // same claim as UNAVAILABLE's "it told us it's broken". A red pin
        // would over-state what we actually know.
        StationAvailability.OFFLINE -> Color.Gray
        StationAvailability.UNKNOWN -> Color.Gray
    }
