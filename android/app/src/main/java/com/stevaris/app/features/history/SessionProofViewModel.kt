package com.stevaris.app.features.history

import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.stevaris.app.core.history.HistoryRepository
import com.stevaris.app.core.network.ApiError
import com.stevaris.app.core.network.dto.SessionProof
import com.stevaris.app.features.onboarding.userMessage
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import javax.inject.Inject

data class SessionProofUiState(
    val proof: SessionProof? = null,
    val isLoading: Boolean = true,
    val errorMessage: String? = null,
)

@HiltViewModel
class SessionProofViewModel @Inject constructor(
    savedStateHandle: SavedStateHandle,
    private val historyRepository: HistoryRepository,
) : ViewModel() {

    private val intentId: String = checkNotNull(savedStateHandle["intentId"])
    private val _uiState = MutableStateFlow(SessionProofUiState())
    val uiState: StateFlow<SessionProofUiState> = _uiState.asStateFlow()

    init {
        load()
    }

    fun load() {
        viewModelScope.launch {
            _uiState.value = SessionProofUiState(isLoading = true)
            try {
                _uiState.value = SessionProofUiState(proof = historyRepository.sessionProof(intentId), isLoading = false)
            } catch (e: ApiError) {
                _uiState.value = SessionProofUiState(isLoading = false, errorMessage = e.userMessage())
            }
        }
    }
}
