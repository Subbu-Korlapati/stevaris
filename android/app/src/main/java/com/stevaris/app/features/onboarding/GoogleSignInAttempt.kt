package com.stevaris.app.features.onboarding

import android.content.Context
import android.util.Log
import com.stevaris.app.core.auth.GoogleCredentialSignIn
import com.stevaris.app.core.auth.GoogleSignInOutcome
import com.stevaris.app.core.network.ApiError
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch

/**
 * One Google account-picker attempt plus the sign-in call that follows it.
 * The picker is another window, so this waits for Credential Manager's own
 * result. Cancelling on resume was reporting "didn't finish" for a sign-in
 * that was still in that window.
 */
class GoogleSignInAttempt(
    private val scope: CoroutineScope,
    private val signIn: suspend (idToken: String) -> Unit,
    private val onLoading: (Boolean) -> Unit,
    private val onError: (String) -> Unit,
) {
    private var job: Job? = null

    val isRunning: Boolean
        get() = job?.isActive == true

    fun start(context: Context) {
        if (job?.isActive == true) return
        job = scope.launch {
            onLoading(true)
            try {
                when (val outcome = GoogleCredentialSignIn.requestIdToken(context)) {
                    GoogleSignInOutcome.Cancelled ->
                        Log.i(TAG, "Google sign-in dismissed")
                    is GoogleSignInOutcome.Failure -> {
                        Log.w(TAG, "Google sign-in failed: ${outcome.message}")
                        onError(outcome.message)
                    }
                    is GoogleSignInOutcome.Success -> signIn(outcome.idToken)
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: ApiError) {
                Log.w(TAG, "Google sign-in rejected", e)
                onError(e.userMessage())
            } catch (e: Exception) {
                Log.w(TAG, "Google sign-in failed", e)
                onError(e.message?.takeIf { it.isNotBlank() } ?: "Could not sign in with Google. Please try again.")
            } finally {
                onLoading(false)
            }
        }
    }

    private companion object {
        const val TAG = "StevarisAuth"
    }
}
