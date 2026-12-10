package com.stevaris.app.features.onboarding

import androidx.lifecycle.SavedStateHandle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.stevaris.app.core.auth.AuthRepository
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import javax.inject.Inject

data class ForgotPasswordUiState(
    val email: String = "",
    val isLoading: Boolean = false,
    val submitted: Boolean = false,
    val errorMessage: String? = null,
)

/**
 * Direct port of `ResetPasswordView`'s forgot-password entry point.
 * Deliberately shows the SAME success copy regardless of whether the
 * address exists (anti-enumeration, matches the backend's always-202) --
 * see `AuthRepository.forgotPassword`.
 */
@HiltViewModel
class ForgotPasswordViewModel @Inject constructor(
    private val authRepository: AuthRepository,
    savedStateHandle: SavedStateHandle,
) : ViewModel() {

    // Prefilled from the "email" nav arg when reached from Login's
    // "Forgot password?" link -- matches `ForgotPasswordView(prefillEmail:)`
    // on iOS (`LoginSheetView.swift`'s `NavigationLink`). Empty when
    // reached any other way (nav arg simply absent).
    private val _uiState = MutableStateFlow(ForgotPasswordUiState(email = savedStateHandle.get<String>("email").orEmpty()))
    val uiState: StateFlow<ForgotPasswordUiState> = _uiState.asStateFlow()

    fun onEmailChange(value: String) = _uiState.update { it.copy(email = value, errorMessage = null) }

    fun submit() {
        val state = _uiState.value
        if (state.email.isBlank() || state.isLoading) return
        _uiState.update { it.copy(isLoading = true, errorMessage = null) }
        viewModelScope.launch {
            // Anti-enumeration, for real this time: swallow ANY outcome
            // (network error, 5xx, whatever) and always land on the
            // success state, matching the backend's always-202 contract
            // and `ForgotPasswordView`'s `try?` on iOS. Surfacing a real
            // error here would let an attacker distinguish "that address
            // doesn't exist" from "that address exists" by whether they
            // see success copy or an error -- see docs/ROADMAP and this
            // class's own doc comment, which already promised this
            // behavior but the previous implementation didn't deliver it.
            runCatching { authRepository.forgotPassword(state.email.trim()) }
            _uiState.update { it.copy(isLoading = false, submitted = true) }
        }
    }
}
