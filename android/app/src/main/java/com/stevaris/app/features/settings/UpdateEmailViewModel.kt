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

data class UpdateEmailUiState(
    val currentPassword: String = "",
    val newEmail: String = "",
    val isLoading: Boolean = false,
    val submitted: Boolean = false,
    val errorMessage: String? = null,
) {
    /** Matches `UpdateEmailView`'s gate on iOS: current password present
     * (re-auth requirement) and a plausible new email shape. */
    val isFormValid: Boolean
        get() = currentPassword.isNotBlank() && isPlausibleEmail(newEmail)
}

private fun isPlausibleEmail(value: String): Boolean {
    val atIndex = value.indexOf('@')
    if (atIndex <= 0) return false
    val domain = value.substring(atIndex + 1)
    return domain.contains('.') && domain.length >= 3
}

/**
 * Direct port of `UpdateEmailView.swift` -- previously wired into
 * [AuthRepository.updateEmail] with no UI to call it from, part of the
 * Phase 3 shell's deferred account-management screens (see
 * [SettingsViewModel]'s doc comment). Supabase sends a confirmation link
 * to the NEW address server-side; [AuthRepository.updateEmail] already
 * re-fetches `/me` on success so [SettingsViewModel] picks up the change
 * once confirmed, matching iOS's "pending change" messaging.
 */
@HiltViewModel
class UpdateEmailViewModel @Inject constructor(
    private val authRepository: AuthRepository,
) : ViewModel() {

    private val _uiState = MutableStateFlow(UpdateEmailUiState())
    val uiState: StateFlow<UpdateEmailUiState> = _uiState.asStateFlow()

    fun onCurrentPasswordChange(value: String) =
        _uiState.update { it.copy(currentPassword = value, errorMessage = null) }

    fun onNewEmailChange(value: String) =
        _uiState.update { it.copy(newEmail = value, errorMessage = null) }

    fun submit() {
        val state = _uiState.value
        if (!state.isFormValid || state.isLoading) return
        _uiState.update { it.copy(isLoading = true, errorMessage = null) }
        viewModelScope.launch {
            try {
                authRepository.updateEmail(state.currentPassword, state.newEmail.trim())
                _uiState.update { it.copy(isLoading = false, submitted = true) }
            } catch (e: ApiError) {
                _uiState.update { it.copy(isLoading = false, errorMessage = e.userMessage()) }
            }
        }
    }
}
