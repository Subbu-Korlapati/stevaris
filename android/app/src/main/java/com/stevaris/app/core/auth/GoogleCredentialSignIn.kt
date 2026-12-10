package com.stevaris.app.core.auth

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.util.Log
import androidx.credentials.CredentialManager
import androidx.credentials.CustomCredential
import androidx.credentials.GetCredentialRequest
import androidx.credentials.exceptions.GetCredentialCancellationException
import androidx.credentials.exceptions.GetCredentialException
import androidx.credentials.exceptions.GetCredentialProviderConfigurationException
import androidx.credentials.exceptions.NoCredentialException
import com.google.android.libraries.identity.googleid.GetSignInWithGoogleOption
import com.google.android.libraries.identity.googleid.GoogleIdTokenCredential
import com.google.android.libraries.identity.googleid.GoogleIdTokenParsingException
import com.stevaris.app.BuildConfig
import kotlinx.coroutines.CancellationException

/** Outcome of [GoogleCredentialSignIn.requestIdToken] -- three-way rather
 * than a nullable `String?` so callers can mirror
 * `OnboardingRootView.swift`'s split between silently-suppressed
 * cancellation and a real user-facing error message. */
sealed class GoogleSignInOutcome {
    data class Success(val idToken: String) : GoogleSignInOutcome()

    /** User dismissed the account picker -- matches iOS's suppressed
     * `com.google.GIDSignIn` / `-5` cancel code. */
    data object Cancelled : GoogleSignInOutcome()

    data class Failure(val message: String) : GoogleSignInOutcome()
}

/**
 * Android's Credential Manager analogue of `GIDSignIn.sharedInstance.signIn`
 * on iOS. Uses the button flow (`GetSignInWithGoogleOption`), not One Tap.
 * See [com.stevaris.app.core.auth.AuthRepository.signInWithGoogle]'s
 * doc comment for the Google Cloud Console + Supabase allow-list setup this
 * depends on, and `app/build.gradle.kts`'s `googleWebClientId` doc comment
 * for exactly which OAuth client ID [BuildConfig.GOOGLE_WEB_CLIENT_ID] must
 * be (a Web client, not the Android one).
 *
 * Deliberately a plain `object`, not a Hilt-injected class -- it has no
 * state of its own, just a pure function of the `Context` handed to it at
 * call time (needed transiently to show the account-picker bottom sheet;
 * never retained).
 */
object GoogleCredentialSignIn {
    private const val TAG = "StevarisAuth"

    suspend fun requestIdToken(context: Context): GoogleSignInOutcome {
        if (BuildConfig.GOOGLE_WEB_CLIENT_ID.isBlank()) {
            return GoogleSignInOutcome.Failure(
                "Google Sign-In isn't configured yet. See app/build.gradle.kts's " +
                    "googleWebClientId comment for setup steps.",
            )
        }
        // Credential Manager delivers its result to the resumed Activity.
        // A themed wrapper context can start the picker and then never
        // resume the caller, which leaves the button spinning.
        val activity = context.findActivity()
            ?: return GoogleSignInOutcome.Failure("Could not open Google Sign-In. Please try again.")
        // Explicit button flow. GetGoogleIdOption is One Tap, which stays
        // hidden after a dismissal, so Continue with Google then does nothing.
        val option = GetSignInWithGoogleOption.Builder(BuildConfig.GOOGLE_WEB_CLIENT_ID).build()
        Log.i(TAG, "Opening Google account picker")
        val request = GetCredentialRequest.Builder()
            .addCredentialOption(option)
            .build()
        return try {
            val response = CredentialManager.create(activity).getCredential(activity, request)
            val credential = response.credential
            if (credential is CustomCredential && credential.type == GoogleIdTokenCredential.TYPE_GOOGLE_ID_TOKEN_CREDENTIAL) {
                GoogleSignInOutcome.Success(GoogleIdTokenCredential.createFrom(credential.data).idToken)
            } else {
                GoogleSignInOutcome.Failure("Could not read the Google identity token.")
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: GetCredentialCancellationException) {
            GoogleSignInOutcome.Cancelled
        } catch (e: NoCredentialException) {
            Log.w(TAG, "Google sign-in has no credential", e)
            GoogleSignInOutcome.Failure("No Google account is available on this device.")
        } catch (e: GetCredentialProviderConfigurationException) {
            Log.w(TAG, "Google sign-in provider is not configured", e)
            GoogleSignInOutcome.Failure("Google Sign-In isn't available on this device.")
        } catch (e: GoogleIdTokenParsingException) {
            Log.w(TAG, "Google sign-in token could not be read", e)
            GoogleSignInOutcome.Failure("Could not read the Google identity token.")
        } catch (e: GetCredentialException) {
            Log.w(TAG, "Google sign-in failed: ${e.type}", e)
            GoogleSignInOutcome.Failure(e.readableMessage())
        } catch (e: Exception) {
            Log.w(TAG, "Google sign-in failed", e)
            GoogleSignInOutcome.Failure("Could not sign in with Google. Please try again.")
        }
    }

    private fun GetCredentialException.readableMessage(): String {
        val detail = message?.trim().orEmpty()
        return when {
            detail.contains("28444") || detail.contains("Developer console", ignoreCase = true) ->
                "Google Sign-In isn't set up for this app build."
            detail.contains("[7]") || detail.contains("network", ignoreCase = true) ->
                "Couldn't reach Google. Check the connection and try again."
            detail.isNotEmpty() -> "Could not sign in with Google. $detail"
            else -> "Could not sign in with Google. Please try again."
        }
    }

    private fun Context.findActivity(): Activity? {
        var current: Context = this
        while (current is ContextWrapper) {
            if (current is Activity) return current
            current = current.baseContext
        }
        return null
    }
}
