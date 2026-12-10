package com.stevaris.app.navigation

import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.stevaris.app.core.auth.AuthState
import com.stevaris.app.core.designsystem.component.LoadingState
import com.stevaris.app.features.onboarding.IdentityVerificationScreen
import com.stevaris.app.features.onboarding.OnboardingNavHost
import com.stevaris.app.features.onboarding.ResetPasswordScreen

/**
 * The ONE root routing decision for the whole app -- direct analogue of
 * `RootView.swift`'s single `switch (authManager.state)`. Every other
 * screen hangs off exactly one of the five branches below (see
 * `docs/DISCOVERY.md` §4). A 250ms crossfade matches iOS's "0.25s
 * ease-in-out on the root auth-state switch" -- the only transition
 * animation the reference app uses beyond button-press feedback (see
 * `docs/DISCOVERY.md` §7, "Animations").
 */
@Composable
fun AppNavHost(rootViewModel: RootViewModel) {
    val authState by rootViewModel.state.collectAsStateWithLifecycle()
    val notice by rootViewModel.notice.collectAsStateWithLifecycle()
    val snackbarHostState = remember { SnackbarHostState() }

    LaunchedEffect(notice) {
        notice?.let {
            snackbarHostState.showSnackbar(it)
            rootViewModel.consumeNotice()
        }
    }

    // No topBar/bottomBar here -- this Scaffold exists purely to host the
    // snackbar. Material3's `Scaffold` still reserves the full system-bar
    // insets in `padding` by default (`contentWindowInsets` defaults to
    // `WindowInsets.safeDrawing`) even with no bar to justify it, which
    // would push EVERY screen down by a status-bar-height gap before its
    // own real `TopAppBar` (e.g. `DiscoverMapScreen`'s, or
    // `MainTabScaffold`'s own nested `Scaffold` below) gets to consume
    // that same inset itself -- a classic nested-`Scaffold` double-inset
    // bug. Zeroing it here means exactly one layer (whichever screen
    // actually has the chrome) reserves the space.
    Scaffold(
        snackbarHost = { SnackbarHost(snackbarHostState) },
        contentWindowInsets = WindowInsets(0, 0, 0, 0),
    ) { padding ->
        Crossfade(
            targetState = authState,
            animationSpec = tween(durationMillis = 250),
            label = "auth-root",
            modifier = Modifier.padding(padding),
        ) { state ->
            when (state) {
                is AuthState.Unknown -> LoadingState()
                is AuthState.SignedOut -> OnboardingNavHost()
                is AuthState.PendingIdentityVerification -> IdentityVerificationScreen(email = state.email)
                is AuthState.PendingPasswordReset -> ResetPasswordScreen()
                is AuthState.SignedIn -> MainTabScaffold()
            }
        }
    }
}
