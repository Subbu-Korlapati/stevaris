package com.stevaris.app.features.settings

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.stevaris.app.core.auth.AuthRepository
import com.stevaris.app.core.network.ApiError
import com.stevaris.app.features.onboarding.userMessage
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import javax.inject.Inject

data class ChangePasswordUiState(
    val currentPassword: String = "",
    val newPassword: String = "",
    val confirmPassword: String = "",
    val isLoading: Boolean = false,
    val submitted: Boolean = false,
    val errorMessage: String? = null,
) {
    /** Matches `ChangePasswordView`'s gate on iOS: current password
     * present, new password >=8 chars. */
    val isFormValid: Boolean
        get() = currentPassword.isNotBlank() && newPassword.length >= 8
}

/**
 * Direct port of `ChangePasswordView.swift` -- previously wired into
 * [AuthRepository.changePassword] with no UI to call it from, part of the
 * Phase 3 shell's deferred account-management screens (see
 * [SettingsViewModel]'s doc comment).
 */
@HiltViewModel
class ChangePasswordViewModel @Inject constructor(
    private val authRepository: AuthRepository,
) : ViewModel() {

    private val _uiState = MutableStateFlow(ChangePasswordUiState())
    val uiState: StateFlow<ChangePasswordUiState> = _uiState.asStateFlow()

    fun onCurrentPasswordChange(value: String) =
        _uiState.update { it.copy(currentPassword = value, errorMessage = null) }

    fun onNewPasswordChange(value: String) =
        _uiState.update { it.copy(newPassword = value, errorMessage = null) }

    fun onConfirmPasswordChange(value: String) =
        _uiState.update { it.copy(confirmPassword = value, errorMessage = null) }

    fun submit() {
        val state = _uiState.value
        if (!state.isFormValid || state.isLoading) return
        if (state.newPassword != state.confirmPassword) {
            _uiState.update { it.copy(errorMessage = "Passwords don't match.") }
            return
        }
        _uiState.update { it.copy(isLoading = true, errorMessage = null) }
        viewModelScope.launch {
            try {
                authRepository.changePassword(state.currentPassword, state.newPassword)
                _uiState.update { it.copy(isLoading = false, submitted = true) }
            } catch (e: ApiError) {
                _uiState.update { it.copy(isLoading = false, errorMessage = e.userMessage()) }
            }
        }
    }
}
