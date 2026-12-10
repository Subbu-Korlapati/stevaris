package com.stevaris.app.core.auth

import com.stevaris.app.core.network.dto.MeResponse

/**
 * Direct port of `AuthManager.swift`'s `AuthState` enum -- this is the
 * single root routing decision for the whole app (see
 * `docs/DISCOVERY.md` §4: "almost every other screen is reachable in only
 * one place from it"). [com.stevaris.app.navigation.AppNavHost] `when`s
 * over this exactly once.
 */
sealed class AuthState {
    /** Startup, before [TokenStore] has been consulted. */
    data object Unknown : AuthState()

    data object SignedOut : AuthState()

    /**
     * Tokens exist (register/login/google already succeeded) but the
     * account hasn't completed the mandatory email/mobile OTP check yet.
     * Applies uniformly regardless of how the account was created.
     */
    data class PendingIdentityVerification(val email: String?) : AuthState()

    /**
     * Tokens exist from tapping the password-reset email's deep link
     * (`type=recovery`), but must NOT be treated as a normal signed-in
     * session -- the only thing this state permits is `resetPassword(...)`.
     */
    data object PendingPasswordReset : AuthState()

    data class SignedIn(val me: MeResponse) : AuthState()
}
