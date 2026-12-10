package com.stevaris.app.features.onboarding

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.stevaris.app.core.auth.AuthRepository
import com.stevaris.app.core.common.CountryCode
import com.stevaris.app.core.network.ApiError
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import javax.inject.Inject

enum class OtpChannel { EMAIL, MOBILE }

data class IdentityVerificationUiState(
    val channel: OtpChannel = OtpChannel.EMAIL,
    val selectedCountry: CountryCode = CountryCode.default,
    val phoneNumber: String = "",
    val code: String = "",
    val mobileCodeSent: Boolean = false,
    val isSending: Boolean = false,
    val isVerifying: Boolean = false,
    /** 60s resend cooldown, client-tracked -- matches
     * `IdentityVerificationView`'s `Timer.publish`-based countdown. */
    val resendCooldownSeconds: Int = 60,
    val infoMessage: String? = null,
    val errorMessage: String? = null,
)

/**
 * Direct port of `IdentityVerificationView`'s state machine: two OTP
 * channels (email, auto-sent at signup; mobile, opt-in) gating
 * `AuthState.SignedIn` -- see `AuthRepository.verifyEmailOtp`/
 * `verifyMobileOtp`, which flip the root state on success. This screen
 * doesn't navigate itself; [com.stevaris.app.navigation.AppNavHost] reacts
 * to that root state change.
 */
@HiltViewModel
class IdentityVerificationViewModel @Inject constructor(
    private val authRepository: AuthRepository,
) : ViewModel() {

    private val _uiState = MutableStateFlow(IdentityVerificationUiState())
    val uiState: StateFlow<IdentityVerificationUiState> = _uiState.asStateFlow()

    init {
        startCooldown()
    }

    fun selectChannel(channel: OtpChannel) = _uiState.update {
        it.copy(channel = channel, code = "", errorMessage = null, infoMessage = null)
    }

    fun selectCountry(country: CountryCode) = _uiState.update { it.copy(selectedCountry = country) }
    fun onPhoneNumberChange(value: String) = _uiState.update { it.copy(phoneNumber = value, errorMessage = null) }
    // Matches iOS's OTP field: digits-only, capped at 6 -- the field
    // label reads "6-digit code" and Verify's enable check requires
    // exactly 6, so accepting more here would silently disagree with both.
    fun onCodeChange(value: String) = _uiState.update {
        it.copy(code = value.filter(Char::isDigit).take(6), errorMessage = null)
    }

    fun resendEmailOtp() {
        if (_uiState.value.resendCooldownSeconds > 0 || _uiState.value.isSending) return
        _uiState.update { it.copy(isSending = true, errorMessage = null) }
        viewModelScope.launch {
            try {
                authRepository.sendEmailOtp()
                _uiState.update { it.copy(isSending = false, infoMessage = "Code sent.") }
                startCooldown()
            } catch (e: ApiError) {
                _uiState.update { it.copy(isSending = false, errorMessage = e.userMessage()) }
            }
        }
    }

    fun sendMobileOtp() {
        val state = _uiState.value
        if (state.phoneNumber.isBlank() || state.isSending) return
        val fullNumber = state.selectedCountry.dialCode + state.phoneNumber.trim()
        _uiState.update { it.copy(isSending = true, errorMessage = null) }
        viewModelScope.launch {
            try {
                authRepository.sendMobileOtp(fullNumber)
                _uiState.update { it.copy(isSending = false, mobileCodeSent = true, infoMessage = "Code sent.") }
                startCooldown()
            } catch (e: ApiError) {
                _uiState.update { it.copy(isSending = false, errorMessage = e.userMessage()) }
            }
        }
    }

    fun verify() {
        val state = _uiState.value
        if (state.code.length != 6 || state.isVerifying) return
        _uiState.update { it.copy(isVerifying = true, errorMessage = null) }
        viewModelScope.launch {
            try {
                if (state.channel == OtpChannel.EMAIL) {
                    authRepository.verifyEmailOtp(state.code)
                } else {
                    val fullNumber = state.selectedCountry.dialCode + state.phoneNumber.trim()
                    authRepository.verifyMobileOtp(fullNumber, state.code)
                }
                // Success flips AuthRepository.state to SignedIn -- no
                // local state change needed here.
            } catch (e: ApiError) {
                _uiState.update { it.copy(isVerifying = false, errorMessage = e.userMessage()) }
            }
        }
    }

    private fun startCooldown() {
        viewModelScope.launch {
            _uiState.update { it.copy(resendCooldownSeconds = 60) }
            while (_uiState.value.resendCooldownSeconds > 0) {
                delay(1000)
                _uiState.update { it.copy(resendCooldownSeconds = (it.resendCooldownSeconds - 1).coerceAtLeast(0)) }
            }
        }
    }
}
