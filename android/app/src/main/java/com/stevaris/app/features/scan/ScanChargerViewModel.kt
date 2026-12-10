package com.stevaris.app.features.scan

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.stevaris.app.core.common.ChargerIdentity
import com.stevaris.app.core.discovery.StationsRepository
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import javax.inject.Inject

/**
 * Format-check, then confirm the charger exists via `GET /v1/stations/{cp}`
 * before opening station detail. Matches `ChargerResolveViewModel`.
 */
@HiltViewModel
class ScanChargerViewModel @Inject constructor(
    private val stationsRepository: StationsRepository,
) : ViewModel() {

    sealed class State {
        data object Idle : State()
        data object Resolving : State()
        data class Resolved(val chargePointIdentifier: String) : State()
        data class InvalidFormat(val value: String) : State()
        data class NotFound(val identifier: String) : State()
    }

    private val _state = MutableStateFlow<State>(State.Idle)
    val state: StateFlow<State> = _state.asStateFlow()

    private var lastRaw: String? = null

    fun resolve(rawValue: String) {
        val trimmed = rawValue.trim()
        if (trimmed.isEmpty()) return
        if (trimmed == lastRaw && _state.value !is State.Idle) return
        lastRaw = trimmed
        val parsed = ChargerIdentity.parse(trimmed)
        if (parsed == null) {
            _state.value = State.InvalidFormat(trimmed)
            return
        }
        _state.value = State.Resolving
        viewModelScope.launch {
            try {
                val station = stationsRepository.station(parsed.chargePointIdentifier)
                _state.value = State.Resolved(station.chargePointIdentifier)
            } catch (_: Exception) {
                _state.value = State.NotFound(parsed.chargePointIdentifier)
            }
        }
    }

    fun reset() {
        lastRaw = null
        _state.value = State.Idle
    }
}
