package com.stevaris.app.navigation

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.stevaris.app.core.auth.AuthRepository
import com.stevaris.app.core.auth.AuthState
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import javax.inject.Inject

/**
 * Thin Compose-lifecycle-scoped wrapper around [AuthRepository] --
 * `AppNavHost` is the ONE place that observes [state], mirroring
 * `RootView.swift`'s single `switch (authManager.state)`.
 */
@HiltViewModel
class RootViewModel @Inject constructor(
    private val authRepository: AuthRepository,
) : ViewModel() {

    val state: StateFlow<AuthState> = authRepository.state
    val notice: StateFlow<String?> = authRepository.notice

    init {
        viewModelScope.launch { authRepository.restoreSession() }
    }

    fun consumeNotice() = authRepository.consumeNotice()

    /** See `MainActivity.handleIntentDeepLink`'s doc comment. */
    fun handleDeepLink(fragment: String) {
        viewModelScope.launch { authRepository.handleAuthCallback(fragment) }
    }
}
