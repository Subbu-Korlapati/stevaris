package com.stevaris.app.features.settings

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.stevaris.app.core.auth.AuthRepository
import com.stevaris.app.core.common.CountryCode
import com.stevaris.app.core.network.ApiError
import com.stevaris.app.features.onboarding.userMessage
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import javax.inject.Inject

data class UpdateMobileNumberUiState(
    val selectedCountry: CountryCode = CountryCode.default,
    val phoneNumber: String = "",
    val code: String = "",
    val codeSent: Boolean = false,
    val isSending: Boolean = false,
    val isVerifying: Boolean = false,
    val submitted: Boolean = false,
    val resendCooldownSeconds: Int = 60,
    val infoMessage: String? = null,
    val errorMessage: String? = null,
)

/**
 * Direct port of `UpdateMobileNumberView.swift`: same send/verify mobile
 * OTP pair as [com.stevaris.app.features.onboarding.IdentityVerificationViewModel]'s
 * mobile tab, just reachable from Settings for an already-[com.stevaris.app.core.auth.AuthState.SignedIn]
 * driver adding/changing their number rather than as a mandatory
 * post-signup gate. [AuthRepository.verifyMobileOtp] re-fetching `/me` and
 * re-emitting the (still) `SignedIn` state on success is harmless here --
 * it's the same call, just a no-op state-wise outside onboarding.
 */
@HiltViewModel
class UpdateMobileNumberViewModel @Inject constructor(
    private val authRepository: AuthRepository,
) : ViewModel() {

    private val _uiState = MutableStateFlow(UpdateMobileNumberUiState())
    val uiState: StateFlow<UpdateMobileNumberUiState> = _uiState.asStateFlow()

    fun selectCountry(country: CountryCode) = _uiState.update { it.copy(selectedCountry = country) }
    fun onPhoneNumberChange(value: String) = _uiState.update { it.copy(phoneNumber = value, errorMessage = null) }
    fun onCodeChange(value: String) = _uiState.update {
        it.copy(code = value.filter(Char::isDigit).take(6), errorMessage = null)
    }

    fun sendCode() {
        val state = _uiState.value
        if (state.phoneNumber.isBlank() || state.isSending) return
        val fullNumber = state.selectedCountry.dialCode + state.phoneNumber.trim()
        _uiState.update { it.copy(isSending = true, errorMessage = null) }
        viewModelScope.launch {
            try {
                authRepository.sendMobileOtp(fullNumber)
                _uiState.update { it.copy(isSending = false, codeSent = true, infoMessage = "Code sent.") }
                startCooldown()
            } catch (e: ApiError) {
                _uiState.update { it.copy(isSending = false, errorMessage = e.userMessage()) }
            }
        }
    }

    fun verify() {
        val state = _uiState.value
        if (state.code.length != 6 || state.isVerifying) return
        val fullNumber = state.selectedCountry.dialCode + state.phoneNumber.trim()
        _uiState.update { it.copy(isVerifying = true, errorMessage = null) }
        viewModelScope.launch {
            try {
                authRepository.verifyMobileOtp(fullNumber, state.code)
                _uiState.update { it.copy(isVerifying = false, submitted = true) }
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
