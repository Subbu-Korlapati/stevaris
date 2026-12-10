package com.stevaris.app.features.settings

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.stevaris.app.core.auth.AuthRepository
import com.stevaris.app.core.auth.AuthState
import com.stevaris.app.core.network.ApiError
import com.stevaris.app.core.network.dto.Profile
import com.stevaris.app.core.profile.ProfileRepository
import com.stevaris.app.features.onboarding.userMessage
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import javax.inject.Inject

data class SettingsUiState(
    val email: String? = null,
    /** Populated once `GET /v1/mobile/profile` resolves -- name/phone/
     * lifetime stats for the "Account"/"Lifetime" sections. `null` while
     * loading or on a load failure (the header still shows [email] from
     * the auth session either way, so the screen is never fully blank). */
    val profile: Profile? = null,
    val isSigningOut: Boolean = false,
    /** Drives the destructive confirmation dialog -- matches
     * `SettingsView`'s `.confirmationDialog` on iOS rather than
     * navigating to a separate screen for a single yes/no decision. */
    val showDeleteConfirmation: Boolean = false,
    val isDeletingAccount: Boolean = false,
    val deleteErrorMessage: String? = null,
)

/**
 * Profile (incl. lifetime stats), sign-out, change password / update
 * email / update mobile navigation, and account deletion -- direct port
 * of `SettingsView.swift`'s scope (Vehicles remains its own follow-up
 * slice, unrelated to this screen's auth/account-management parity).
 */
@HiltViewModel
class SettingsViewModel @Inject constructor(
    private val authRepository: AuthRepository,
    private val profileRepository: ProfileRepository,
) : ViewModel() {

    private val _uiState = MutableStateFlow(SettingsUiState())
    val uiState: StateFlow<SettingsUiState> = _uiState.asStateFlow()

    init {
        val current = authRepository.state.value
        if (current is AuthState.SignedIn) {
            _uiState.update { it.copy(email = current.me.email) }
        }
        loadProfile()
    }

    /** Not just called once from `init` -- `SettingsScreen` re-fires this
     * every time it becomes visible again (not just on first appearance),
     * so returning from ChangePassword/UpdateEmail/UpdateMobileNumber
     * picks up whatever just changed (e.g. the new phone number), matching
     * `SettingsView.swift`'s `.onAppear` (deliberately not `.task`). */
    fun loadProfile() {
        viewModelScope.launch {
            try {
                val profile = profileRepository.profile()
                _uiState.update { it.copy(profile = profile, email = profile.email ?: it.email) }
            } catch (e: ApiError) {
                // Best-effort: the screen still works (header email, sign
                // out, navigation rows) without lifetime stats/phone.
            }
        }
    }

    fun signOut() {
        if (_uiState.value.isSigningOut) return
        _uiState.update { it.copy(isSigningOut = true) }
        viewModelScope.launch {
            authRepository.logout()
            // AuthRepository.state flipping to SignedOut drives navigation
            // away from this screen -- no local state change needed here.
        }
    }

    fun requestDeleteAccount() = _uiState.update { it.copy(showDeleteConfirmation = true, deleteErrorMessage = null) }

    fun dismissDeleteConfirmation() = _uiState.update { it.copy(showDeleteConfirmation = false) }

    /** Confirmed via the dialog raised by [requestDeleteAccount] -- matches
     * `SettingsView`'s destructive confirm action, which calls
     * `authManager.deleteAccount()` directly with no separate screen. */
    fun confirmDeleteAccount() {
        if (_uiState.value.isDeletingAccount) return
        _uiState.update { it.copy(isDeletingAccount = true, deleteErrorMessage = null) }
        viewModelScope.launch {
            try {
                authRepository.deleteAccount()
                // AuthRepository.state flipping to SignedOut drives
                // navigation away from this screen -- no local state
                // change needed here on success.
            } catch (e: ApiError) {
                _uiState.update {
                    it.copy(
                        isDeletingAccount = false,
                        showDeleteConfirmation = false,
                        deleteErrorMessage = e.userMessage(),
                    )
                }
            }
        }
    }
}
