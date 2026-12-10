package com.stevaris.app.features.session

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.stevaris.app.core.auth.TokenStore
import com.stevaris.app.core.session.LiveSessionSnapshot
import com.stevaris.app.core.session.LiveSessionSocket
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import javax.inject.Inject

/**
 * Streams `WS /v1/sessions/{id}/live` while a session is on screen.
 * A dropped socket leaves the REST poll in charge. Meter numbers simply stop
 * updating, matching `LiveMetricsViewModel` in `ActiveSessionView.swift`.
 */
@HiltViewModel
class LiveMetricsViewModel @Inject constructor(
    private val socket: LiveSessionSocket,
    private val tokenStore: TokenStore,
) : ViewModel() {

    private val _snapshot = MutableStateFlow<LiveSessionSnapshot?>(null)
    val snapshot: StateFlow<LiveSessionSnapshot?> = _snapshot.asStateFlow()

    private var streamJob: Job? = null
    private var connectedIntentId: String? = null

    fun connect(intentId: String) {
        if (connectedIntentId == intentId && streamJob?.isActive == true) return
        connectedIntentId = intentId
        streamJob?.cancel()
        val token = tokenStore.getAccessToken() ?: return
        streamJob = viewModelScope.launch {
            runCatching {
                socket.snapshots(intentId, token).collect { _snapshot.value = it }
            }
        }
    }

    fun disconnect() {
        connectedIntentId = null
        streamJob?.cancel()
        streamJob = null
    }

    override fun onCleared() {
        disconnect()
    }
}
