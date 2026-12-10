package com.stevaris.app.features.onboarding

import android.content.Context
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.stevaris.app.core.auth.AuthRepository
import com.stevaris.app.core.network.ApiError
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import javax.inject.Inject

data class RegisterUiState(
    val fullName: String = "",
    val email: String = "",
    val password: String = "",
    val isLoading: Boolean = false,
    val isGoogleLoading: Boolean = false,
    val errorMessage: String? = null,
) {
    /**
     * Submit-enable gate matching `SignUpView`'s on iOS: a plausible email
     * shape and an 8+ character password
     * (`OnboardingRootView.swift`'s `isPlausibleEmail` +
     * `password.count >= 8`) -- previously this only checked non-blank.
     */
    val isFormValid: Boolean
        get() = isPlausibleEmail(email) && password.length >= 8
}

/**
 * Not full RFC 5322 -- a "looks like an email" gate before hitting the
 * network, direct port of `OnboardingRootView.swift`'s `isPlausibleEmail`.
 */
private fun isPlausibleEmail(value: String): Boolean {
    val atIndex = value.indexOf('@')
    if (atIndex <= 0) return false
    val domain = value.substring(atIndex + 1)
    return domain.contains('.') && domain.length >= 3
}

/**
 * Every sign-up path (email, Google) lands in the mandatory
 * `AuthState.PendingIdentityVerification` gate once [AuthRepository.register]
 * succeeds -- see `docs/DISCOVERY.md` §5. This screen doesn't navigate on
 * success itself; [com.stevaris.app.navigation.AppNavHost] reacts to the
 * root state change.
 */
@HiltViewModel
class RegisterViewModel @Inject constructor(
    private val authRepository: AuthRepository,
) : ViewModel() {

    private val _uiState = MutableStateFlow(RegisterUiState())
    val uiState: StateFlow<RegisterUiState> = _uiState.asStateFlow()

    private val googleSignIn = GoogleSignInAttempt(
        scope = viewModelScope,
        signIn = { idToken -> authRepository.signInWithGoogle(idToken) },
        onLoading = { loading -> _uiState.update { it.copy(isGoogleLoading = loading) } },
        onError = { message -> _uiState.update { it.copy(errorMessage = message) } },
    )

    fun onFullNameChange(value: String) = _uiState.update { it.copy(fullName = value) }
    fun onEmailChange(value: String) = _uiState.update { it.copy(email = value, errorMessage = null) }
    fun onPasswordChange(value: String) = _uiState.update { it.copy(password = value, errorMessage = null) }

    fun submit() {
        val state = _uiState.value
        if (!state.isFormValid || state.isLoading) return
        _uiState.update { it.copy(isLoading = true, errorMessage = null) }
        viewModelScope.launch {
            try {
                authRepository.register(
                    email = state.email.trim(),
                    password = state.password,
                    fullName = state.fullName.trim().ifBlank { null },
                )
            } catch (e: CancellationException) {
                throw e
            } catch (e: ApiError) {
                _uiState.update { it.copy(errorMessage = e.userMessage()) }
            } catch (e: Exception) {
                _uiState.update { it.copy(errorMessage = "Could not create the account. Please try again.") }
            } finally {
                _uiState.update { it.copy(isLoading = false) }
            }
        }
    }

    /**
     * Direct port of `handleGoogleSignUp` on iOS. `context` is used
     * transiently to hand [GoogleCredentialSignIn] an Activity context for
     * its account-picker bottom sheet -- never stored on this ViewModel.
     * Every sign-up path (email, Google) lands in the same
     * `AuthState.PendingIdentityVerification` gate once
     * [AuthRepository.signInWithGoogle] succeeds, same as [submit].
     */
    fun signInWithGoogle(context: Context) {
        if (_uiState.value.isLoading || googleSignIn.isRunning) return
        _uiState.update { it.copy(errorMessage = null) }
        googleSignIn.start(context)
    }
}
