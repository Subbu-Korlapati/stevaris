package com.stevaris.app.features.history

import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.stevaris.app.core.history.HistoryRepository
import com.stevaris.app.core.network.ApiError
import com.stevaris.app.core.network.dto.Invoice
import com.stevaris.app.features.onboarding.userMessage
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import javax.inject.Inject

sealed class ReceiptUiState {
    data object Loading : ReceiptUiState()
    data class Found(val invoice: Invoice) : ReceiptUiState()
    data object Pending : ReceiptUiState()
    data class Failed(val message: String) : ReceiptUiState()
}

@HiltViewModel
class ReceiptViewModel @Inject constructor(
    savedStateHandle: SavedStateHandle,
    private val historyRepository: HistoryRepository,
) : ViewModel() {

    private val intentId: String = checkNotNull(savedStateHandle["intentId"])
    private val _uiState = MutableStateFlow<ReceiptUiState>(ReceiptUiState.Loading)
    val uiState: StateFlow<ReceiptUiState> = _uiState.asStateFlow()

    init {
        load()
    }

    /** Settlement writes the invoice a moment after capture, so a brand-new session is retried. */
    fun load() {
        viewModelScope.launch {
            _uiState.value = ReceiptUiState.Loading
            repeat(5) { attempt ->
                try {
                    val match = historyRepository.invoiceForIntent(intentId)
                    if (match != null) {
                        _uiState.value = ReceiptUiState.Found(match)
                        return@launch
                    }
                } catch (e: ApiError) {
                    _uiState.value = ReceiptUiState.Failed(e.userMessage())
                    return@launch
                }
                if (attempt < 4) delay(1_500)
            }
            _uiState.value = ReceiptUiState.Pending
        }
    }
}
