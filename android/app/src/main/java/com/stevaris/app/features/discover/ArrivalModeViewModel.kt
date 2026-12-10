package com.stevaris.app.features.discover

import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.stevaris.app.core.discovery.StationsRepository
import com.stevaris.app.core.network.ApiError
import com.stevaris.app.features.onboarding.userMessage
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import javax.inject.Inject

/**
 * Backs `ArrivalModeScreen`. Re-fetches `GET /v1/stations/{cp}` by charge
 * point identifier rather than receiving the already-loaded `Station`
 * object directly from `StationDetailScreen` (unlike
 * `ArrivalModeView.swift`'s "no separate network call" contract) -- passing
 * a full DTO through a Navigation Compose nav argument would need extra
 * serialization plumbing for one screen's benefit; a second, cheap read-
 * only GET is the simpler, more idiomatic tradeoff here and keeps this
 * screen independently deep-linkable later (e.g. from a push notification)
 * without needing the driver to have come from station detail first.
 */
@HiltViewModel
class ArrivalModeViewModel @Inject constructor(
    savedStateHandle: SavedStateHandle,
    private val stationsRepository: StationsRepository,
) : ViewModel() {

    val chargePointIdentifier: String = checkNotNull(savedStateHandle["chargePointIdentifier"])

    private val _uiState = MutableStateFlow<StationLoadState>(StationLoadState.Loading)
    val uiState: StateFlow<StationLoadState> = _uiState.asStateFlow()

    init {
        load()
    }

    fun load() {
        _uiState.value = StationLoadState.Loading
        viewModelScope.launch {
            try {
                val station = stationsRepository.station(chargePointIdentifier)
                _uiState.value = StationLoadState.Loaded(station)
            } catch (e: ApiError) {
                _uiState.value = StationLoadState.Error(e.userMessage())
            }
        }
    }
}
