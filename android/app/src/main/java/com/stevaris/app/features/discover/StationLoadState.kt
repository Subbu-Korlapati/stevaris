package com.stevaris.app.features.discover

import com.stevaris.app.core.network.dto.Station

/** Shared "loading / loaded / error, tap to retry" state shape (see
 * `docs/DISCOVERY.md` §7) for both [StationDetailViewModel] and
 * [ArrivalModeViewModel] -- both load a single `Station` by charge point
 * identifier. */
sealed class StationLoadState {
    data object Loading : StationLoadState()
    data class Loaded(val station: Station) : StationLoadState()
    data class Error(val message: String) : StationLoadState()
}
