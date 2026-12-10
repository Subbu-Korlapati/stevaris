package com.stevaris.app

import android.content.Intent
import android.net.Uri
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.Surface
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.ui.Modifier
import com.stevaris.app.core.designsystem.StevarisTheme
import com.stevaris.app.navigation.AppNavHost
import com.stevaris.app.navigation.RootViewModel
import dagger.hilt.android.AndroidEntryPoint

/**
 * Single-Activity host, the direct analogue of `StevarisApp.swift`'s
 * `WindowGroup { RootView() }`. `onNewIntent`/the launch intent both feed
 * [RootViewModel.handleDeepLink] -- the Android equivalent of
 * `.onOpenURL { authManager.handleAuthCallback(url: $0) }` for the
 * `stevaris://auth-callback` magic-link redirect (see
 * `AndroidManifest.xml`'s intent-filter and `AuthRepository.handleAuthCallback`).
 */
@AndroidEntryPoint
class MainActivity : ComponentActivity() {

    // Activity-scoped (not `hiltViewModel()` inside `setContent`) so
    // `onNewIntent` -- which runs outside Compose entirely -- can reach
    // the SAME instance Compose is observing, rather than only being able
    // to feed deep links in on cold start. `hiltViewModel()` called with
    // no arguments at the composition root resolves via
    // `LocalViewModelStoreOwner`, which defaults to this Activity, so
    // this is guaranteed to be that same instance.
    private val rootViewModel: RootViewModel by viewModels()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent {
            StevarisTheme {
                Surface(modifier = Modifier.fillMaxSize()) {
                    LaunchedEffect(Unit) {
                        handleIntentDeepLink(intent, rootViewModel)
                    }
                    AppNavHost(rootViewModel = rootViewModel)
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        // Warm-start case: the app was already running (e.g. backgrounded
        // while the driver tapped a magic-link email) so `onCreate`'s
        // `LaunchedEffect(Unit)` above never re-runs for this new intent --
        // without this, the deep link silently did nothing.
        handleIntentDeepLink(intent, rootViewModel)
    }

    private fun handleIntentDeepLink(intent: Intent?, rootViewModel: RootViewModel) {
        val uri: Uri = intent?.data ?: return
        if (uri.scheme != "stevaris" || uri.host != "auth-callback") return
        // GoTrue puts the token pair in the URL FRAGMENT, e.g.
        // "stevaris://auth-callback#access_token=...&refresh_token=...".
        // Android's Uri.fragment gives the same raw fragment string
        // URLDecoder-decoded piecemeal in AuthRepository.handleAuthCallback,
        // exactly like url.fragment on iOS.
        val fragment = uri.fragment ?: uri.encodedFragment ?: return
        rootViewModel.handleDeepLink(fragment)
    }
}
