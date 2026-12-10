package com.stevaris.app.core.auth

import com.stevaris.app.core.network.ApiError
import com.stevaris.app.core.network.ApiService
import com.stevaris.app.core.network.apiCall
import com.stevaris.app.core.network.dto.ChangePasswordRequest
import com.stevaris.app.core.network.dto.EmailOtpVerifyRequest
import com.stevaris.app.core.network.dto.ForgotPasswordRequest
import com.stevaris.app.core.network.dto.GoogleSignInRequest
import com.stevaris.app.core.network.dto.LoginRequest
import com.stevaris.app.core.network.dto.MobileOtpSendRequest
import com.stevaris.app.core.network.dto.MobileOtpVerifyRequest
import com.stevaris.app.core.network.dto.OtpSendResponse
import com.stevaris.app.core.network.dto.RegisterRequest
import com.stevaris.app.core.network.dto.ResendVerificationRequest
import com.stevaris.app.core.network.dto.ResetPasswordRequest
import com.stevaris.app.core.network.dto.UpdateEmailRequest
import com.stevaris.app.core.session.ActiveSessionRef
import com.stevaris.app.core.session.ActiveSessionStore
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.serialization.json.Json
import javax.inject.Inject
import javax.inject.Singleton

/**
 * Owns the auth state machine and token lifecycle: register/login/refresh/
 * logout, [TokenStore] persistence, and (transitively, via
 * [com.stevaris.app.core.network.AuthInterceptor]/
 * [com.stevaris.app.core.network.TokenAuthenticator]) transparent
 * refresh-on-401 for every other API call.
 *
 * Direct port of `AuthManager.swift` -- see that file for the exact
 * rationale behind each ordering decision (e.g. why
 * `reconcileActiveSession()` runs BEFORE `state` flips to `SignedIn`, why
 * `handleSessionExpired()` must never call the full `logout()`). This is a
 * `@Singleton` `StateFlow`-exposing repository rather than a `@MainActor
 * ObservableObject`, but the state machine itself is unchanged.
 */
@Singleton
class AuthRepository @Inject constructor(
    private val apiService: ApiService,
    private val tokenStore: TokenStore,
    private val activeSessionStore: ActiveSessionStore,
    private val json: Json,
    sessionExpiryNotifier: SessionExpiryNotifier,
) {
    private val _state = MutableStateFlow<AuthState>(AuthState.Unknown)
    val state: StateFlow<AuthState> = _state.asStateFlow()

    // Singleton-scoped, app-lifetime coroutine -- exists solely to collect
    // [SessionExpiryNotifier], since this class has no ViewModel of its
    // own to piggyback a `viewModelScope` off of.
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    init {
        scope.launch {
            sessionExpiryNotifier.events.collect { handleSessionExpired() }
        }
    }

    /** One-shot message for the NEXT screen to surface then clear (e.g. the
     * welcome screen showing "Password updated" right after
     * [resetPassword] bounces back to [AuthState.SignedOut]). */
    private val _notice = MutableStateFlow<String?>(null)
    val notice: StateFlow<String?> = _notice.asStateFlow()

    fun consumeNotice() {
        _notice.value = null
    }

    /**
     * Call once at app launch. Restores a persisted session optimistically
     * (no blocking network round-trip needed to decide "was there a
     * session at all") -- `/v1/mobile/auth/me` then confirms it; an
     * invalid/expired refresh token surfaces through the normal
     * 401 -> refresh -> failure path on that call.
     */
    suspend fun restoreSession() {
        if (tokenStore.getAccessToken() == null) {
            _state.value = AuthState.SignedOut
            return
        }
        try {
            val me = apiCall(json) { apiService.me() }
            if (me.verificationRequired == true) {
                _state.value = AuthState.PendingIdentityVerification(me.email)
            } else {
                // Reconciled BEFORE flipping state (not after) -- state
                // driving the main-tabs shell appearing means its own
                // active-session read must never race a still-in-flight
                // reconcile call. See reconcileActiveSession()'s doc comment.
                reconcileActiveSession()
                _state.value = AuthState.SignedIn(me)
            }
        } catch (e: ApiError) {
            _state.value = AuthState.SignedOut
        }
    }

    suspend fun register(email: String, password: String, fullName: String? = null) {
        val response = apiCall(json) { apiService.register(RegisterRequest(email, password, fullName)) }
        applyTokens(
            accessToken = response.accessToken,
            refreshToken = response.refreshToken,
            verificationRequired = response.verificationRequired,
            fallbackEmail = response.user?.email,
        )
    }

    suspend fun login(email: String, password: String) {
        val response = apiCall(json) { apiService.login(LoginRequest(email, password)) }
        applyTokens(
            accessToken = response.accessToken,
            refreshToken = response.refreshToken,
            verificationRequired = response.verificationRequired,
            fallbackEmail = response.user?.email,
        )
    }

    suspend fun resendVerification(email: String) {
        apiCall(json) { apiService.resendVerification(ResendVerificationRequest(email)) }
    }

    /**
     * `idToken` is the Google ID token obtained via
     * [GoogleCredentialSignIn] (Credential Manager). Mirrors
     * `AuthManager.signInWithGoogle` -- both ultimately hit GoTrue's
     * `id_token` grant server-side.
     *
     * One-time setup this still depends on (see `app/build.gradle.kts`'s
     * `googleWebClientId` doc comment for the full checklist): a Google
     * Cloud Console "Web application" OAuth client (its ID goes in
     * `local.properties` as `GOOGLE_WEB_CLIENT_ID`) plus an "Android"
     * client registered against this app's applicationId + release/debug
     * SHA-1 fingerprints, and that Supabase project's Google provider
     * "Client IDs" allow-list including the web client. Without that
     * setup, [GoogleCredentialSignIn.requestIdToken] surfaces a clear
     * "not configured yet" error rather than this method ever being
     * called with a bad token.
     */
    suspend fun signInWithGoogle(idToken: String) {
        val response = apiCall(json) { apiService.googleSignIn(GoogleSignInRequest(idToken)) }
        applyTokens(
            accessToken = response.accessToken,
            refreshToken = response.refreshToken,
            verificationRequired = response.verificationRequired,
            fallbackEmail = response.user?.email,
        )
    }

    suspend fun forgotPassword(email: String) {
        apiCall(json) { apiService.forgotPassword(ForgotPasswordRequest(email)) }
    }

    /**
     * Completes the forgot-password flow from [AuthState.PendingPasswordReset]
     * (the recovery token saved by [handleAuthCallback] is what authenticates
     * this call). Deliberately does NOT sign the driver into the app --
     * product requirement is that a password reset always bounces back to a
     * fresh sign-in. Leaves [state] untouched so the caller can show its own
     * brief confirmation before calling [completePasswordReset].
     */
    suspend fun resetPassword(newPassword: String) {
        apiCall(json) { apiService.resetPassword(ResetPasswordRequest(newPassword)) }
    }

    suspend fun completePasswordReset() {
        _notice.value = "Password updated. Please sign in with your new password."
        logout()
    }

    /**
     * Completes sign-in from the account-verification/password-reset
     * email's magic-link redirect
     * (`stevaris://auth-callback#access_token=...&refresh_token=...&type=...`),
     * caught by an `Intent` on the `stevaris://auth-callback` App Link
     * (see `AndroidManifest.xml`). GoTrue puts the token pair in the URL
     * FRAGMENT (implicit-grant style, never sent to a server) -- callers
     * must pass `uri.fragment`, not `uri.query`.
     *
     * `recovery` links must NOT fall through to [AuthState.SignedIn] like
     * every other case here -- that would silently sign the driver in
     * without ever letting them pick a new password.
     */
    suspend fun handleAuthCallback(fragment: String) {
        val params = fragment.split("&").mapNotNull { pair ->
            val parts = pair.split("=", limit = 2)
            if (parts.size != 2) return@mapNotNull null
            val value = runCatching { java.net.URLDecoder.decode(parts[1], "UTF-8") }.getOrNull() ?: return@mapNotNull null
            parts[0] to value
        }.toMap()

        val access = params["access_token"] ?: return
        val refresh = params["refresh_token"] ?: return
        tokenStore.saveTokens(access, refresh)

        if (params["type"] == "recovery") {
            _state.value = AuthState.PendingPasswordReset
            return
        }
        try {
            val me = apiCall(json) { apiService.me() }
            if (me.verificationRequired == true) {
                _state.value = AuthState.PendingIdentityVerification(me.email)
            } else {
                reconcileActiveSession()
                _state.value = AuthState.SignedIn(me)
            }
        } catch (e: ApiError) {
            // The token pair GoTrue just issued was invalid/expired by the
            // time we got here (e.g. a stale/reopened link) -- fall back to
            // signed-out rather than getting stuck. Local clear only: a
            // token /me already rejected isn't worth a server-side revoke.
            clearLocalSession()
        }
    }

    /**
     * Deletes the signed-in user's account server-side and, only once that
     * succeeds, clears local session state -- on failure the caller stays
     * signed in so its error message remains visible and "delete" stays
     * retryable.
     */
    suspend fun deleteAccount() {
        apiCall(json) { apiService.deleteAccount() }
        clearLocalSession()
    }

    suspend fun changePassword(currentPassword: String, newPassword: String) {
        apiCall(json) { apiService.changePassword(ChangePasswordRequest(currentPassword, newPassword)) }
    }

    suspend fun updateEmail(currentPassword: String, newEmail: String) {
        apiCall(json) { apiService.updateEmail(UpdateEmailRequest(currentPassword, newEmail)) }
        if (_state.value is AuthState.SignedIn) {
            val me = apiCall(json) { apiService.me() }
            _state.value = AuthState.SignedIn(me)
        }
    }

    /**
     * Revokes the session server-side (best-effort) THEN clears local
     * state -- a flaky network must never strand someone on a "Log out"
     * tap.
     */
    suspend fun logout() {
        runCatching { apiCall(json) { apiService.logout() } }
        clearLocalSession()
    }

    private suspend fun clearLocalSession() {
        tokenStore.clear()
        // Not scoped per-account -- see ActiveSessionStore's doc comment.
        // Wiped on every intentional sign-out so a DIFFERENT account
        // logging in next on this device never inherits it.
        activeSessionStore.clear()
        _state.value = AuthState.SignedOut
    }

    /**
     * Reacts to [SessionExpiryNotifier] (fired by
     * [com.stevaris.app.core.network.TokenAuthenticator] when refresh-on-401
     * definitively fails). Direct port of `AuthManager.handleSessionExpired()`
     * on iOS: local clear only, never re-enters [logout]'s server call --
     * the refresh token is already known-dead, revoking it server-side
     * would be a no-op at best. Guarded so an event racing in while already
     * [AuthState.SignedOut], or arriving mid password-reset, doesn't
     * clobber either state.
     */
    private suspend fun handleSessionExpired() {
        if (_state.value is AuthState.SignedIn || _state.value is AuthState.PendingIdentityVerification) {
            clearLocalSession()
        }
    }

    /**
     * Repopulates (or clears) [ActiveSessionStore] from SERVER truth via
     * `GET /v1/sessions/active`. Called by every path that lands in
     * [AuthState.SignedIn] -- deliberately awaited BEFORE `state` itself
     * flips, not after (see each call site). Best-effort: a failure here
     * (offline, transient 5xx) must never block sign-in, and whatever was
     * already stored is left untouched rather than risk wiping a
     * still-valid local pointer over one failed round-trip.
     */
    private suspend fun reconcileActiveSession() {
        try {
            val response = apiCall(json) { apiService.activeSession() }
            val session = response.session
            if (response.active && session?.chargePointIdentifier != null) {
                activeSessionStore.save(
                    ActiveSessionRef(
                        intentId = session.id,
                        chargePointIdentifier = session.chargePointIdentifier,
                        connectorId = session.connectorId,
                    ),
                )
            } else {
                activeSessionStore.clear()
            }
        } catch (e: ApiError) {
            // Offline/transient -- see doc comment above.
        }
    }

    /**
     * Persists the token pair regardless of verification status -- the OTP
     * endpoints require a bearer token, so they must already work before
     * verification completes -- then branches on [verificationRequired].
     */
    private suspend fun applyTokens(
        accessToken: String?,
        refreshToken: String?,
        verificationRequired: Boolean?,
        fallbackEmail: String?,
    ) {
        if (accessToken == null || refreshToken == null) throw ApiError.InvalidResponse
        tokenStore.saveTokens(accessToken, refreshToken)
        if (verificationRequired == true) {
            _state.value = AuthState.PendingIdentityVerification(fallbackEmail)
            return
        }
        val me = apiCall(json) { apiService.me() }
        reconcileActiveSession()
        _state.value = AuthState.SignedIn(me)
    }

    // MARK: - Mandatory identity verification (OTP)

    suspend fun sendEmailOtp(): OtpSendResponse = apiCall(json) { apiService.sendEmailOtp() }

    suspend fun verifyEmailOtp(code: String) {
        apiCall(json) { apiService.verifyEmailOtp(EmailOtpVerifyRequest(code)) }
        val me = apiCall(json) { apiService.me() }
        reconcileActiveSession()
        _state.value = AuthState.SignedIn(me)
    }

    suspend fun sendMobileOtp(phone: String): OtpSendResponse =
        apiCall(json) { apiService.sendMobileOtp(MobileOtpSendRequest(phone)) }

    suspend fun verifyMobileOtp(phone: String, code: String) {
        apiCall(json) { apiService.verifyMobileOtp(MobileOtpVerifyRequest(phone, code)) }
        val me = apiCall(json) { apiService.me() }
        reconcileActiveSession()
        _state.value = AuthState.SignedIn(me)
    }
}
