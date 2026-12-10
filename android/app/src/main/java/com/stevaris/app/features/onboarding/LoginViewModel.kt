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

data class LoginUiState(
    val email: String = "",
    val password: String = "",
    val isLoading: Boolean = false,
    val isGoogleLoading: Boolean = false,
    val errorMessage: String? = null,
)

/**
 * Direct port of `LoginSheetView`'s inline logic (iOS has no separate
 * `LoginViewModel` -- the `View` itself owns `@State` and calls
 * `authManager.login` directly; here that becomes a proper `ViewModel`
 * per `docs/ARCHITECTURE.md` §2's "one ViewModel per screen" convention).
 * Successful login flips [AuthRepository.state] itself, which
 * [com.stevaris.app.navigation.AppNavHost] observes -- this screen doesn't
 * navigate on success itself, it just stops rendering once the root state
 * changes out from under it.
 */
@HiltViewModel
class LoginViewModel @Inject constructor(
    private val authRepository: AuthRepository,
) : ViewModel() {

    private val _uiState = MutableStateFlow(LoginUiState())
    val uiState: StateFlow<LoginUiState> = _uiState.asStateFlow()

    private val googleSignIn = GoogleSignInAttempt(
        scope = viewModelScope,
        signIn = { idToken -> authRepository.signInWithGoogle(idToken) },
        onLoading = { loading -> _uiState.update { it.copy(isGoogleLoading = loading) } },
        onError = { message -> _uiState.update { it.copy(errorMessage = message) } },
    )

    fun onEmailChange(value: String) = _uiState.update { it.copy(email = value, errorMessage = null) }
    fun onPasswordChange(value: String) = _uiState.update { it.copy(password = value, errorMessage = null) }

    fun submit() {
        val state = _uiState.value
        if (state.email.isBlank() || state.password.isBlank() || state.isLoading) return
        _uiState.update { it.copy(isLoading = true, errorMessage = null) }
        viewModelScope.launch {
            try {
                authRepository.login(state.email.trim(), state.password)
            } catch (e: CancellationException) {
                throw e
            } catch (e: ApiError) {
                _uiState.update { it.copy(errorMessage = e.userMessage()) }
            } catch (e: Exception) {
                _uiState.update { it.copy(errorMessage = "Could not log in. Please try again.") }
            } finally {
                _uiState.update { it.copy(isLoading = false) }
            }
        }
    }

    /**
     * Direct port of `handleGoogleSignIn` on iOS. `context` is used
     * transiently to hand Credential Manager an Activity for its
     * account-picker sheet -- never stored on this ViewModel.
     * Unlike iOS's own `dismiss()`-on-success (this screen is a sheet
     * there), success here just flips [AuthRepository.state], which
     * [com.stevaris.app.navigation.AppNavHost] reacts to.
     */
    fun signInWithGoogle(context: Context) {
        if (_uiState.value.isLoading || googleSignIn.isRunning) return
        _uiState.update { it.copy(errorMessage = null) }
        googleSignIn.start(context)
    }
}

/** Shared human-readable fallback across every auth screen's error state --
 * matches `APIError.errorDescription`'s "surface the message, never the
 * raw exception" contract. */
fun ApiError.userMessage(): String = when (this) {
    is ApiError.Api -> apiMessage
    ApiError.Unauthorized -> "Your session has expired. Please log in again."
    is ApiError.Decoding -> "The server returned an unexpected response."
    is ApiError.Transport -> error.message ?: "A network error occurred. Please try again."
    ApiError.InvalidResponse -> "The server returned an unexpected response."
}
