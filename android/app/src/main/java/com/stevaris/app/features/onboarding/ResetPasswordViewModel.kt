package com.stevaris.app.features.onboarding

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.stevaris.app.core.auth.AuthRepository
import com.stevaris.app.core.network.ApiError
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import javax.inject.Inject

data class ResetPasswordUiState(
    val newPassword: String = "",
    val confirmPassword: String = "",
    val isLoading: Boolean = false,
    val submitted: Boolean = false,
    val errorMessage: String? = null,
)

/**
 * Direct port of `ResetPasswordView`'s "complete the reset" half (reached
 * only via `AuthState.PendingPasswordReset`, i.e. the password-reset
 * email's deep link). On success, shows a brief confirmation then calls
 * [AuthRepository.completePasswordReset], which bounces back to
 * `AuthState.SignedOut` with a one-shot notice -- never auto-signs the
 * driver in.
 */
@HiltViewModel
class ResetPasswordViewModel @Inject constructor(
    private val authRepository: AuthRepository,
) : ViewModel() {

    private val _uiState = MutableStateFlow(ResetPasswordUiState())
    val uiState: StateFlow<ResetPasswordUiState> = _uiState.asStateFlow()

    fun onNewPasswordChange(value: String) = _uiState.update { it.copy(newPassword = value, errorMessage = null) }
    fun onConfirmPasswordChange(value: String) = _uiState.update { it.copy(confirmPassword = value, errorMessage = null) }

    fun submit() {
        val state = _uiState.value
        if (state.newPassword.isBlank() || state.isLoading) return
        // Matches `ResetPasswordView`'s client-side rule on iOS (>=8
        // chars) before hitting the network.
        if (state.newPassword.length < 8) {
            _uiState.update { it.copy(errorMessage = "Password must be at least 8 characters.") }
            return
        }
        if (state.newPassword != state.confirmPassword) {
            _uiState.update { it.copy(errorMessage = "Passwords don't match.") }
            return
        }
        _uiState.update { it.copy(isLoading = true, errorMessage = null) }
        viewModelScope.launch {
            try {
                authRepository.resetPassword(state.newPassword)
                _uiState.update { it.copy(isLoading = false, submitted = true) }
            } catch (e: ApiError) {
                _uiState.update { it.copy(isLoading = false, errorMessage = e.userMessage()) }
            }
        }
    }

    fun onDoneTappedAfterSuccess() {
        viewModelScope.launch { authRepository.completePasswordReset() }
    }

    /**
     * Matches `ResetPasswordView`'s destructive "Cancel" button on iOS --
     * this state is only reachable via a password-reset deep link with no
     * other escape hatch, so bail out via a plain (non-recovery) logout
     * rather than leaving the driver stuck here.
     */
    fun cancel() {
        viewModelScope.launch { authRepository.logout() }
    }
}
