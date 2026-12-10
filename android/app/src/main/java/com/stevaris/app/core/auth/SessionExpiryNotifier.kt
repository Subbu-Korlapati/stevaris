package com.stevaris.app.core.auth

import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.asSharedFlow
import javax.inject.Inject
import javax.inject.Singleton

/**
 * Fire-and-forget signal from
 * [com.stevaris.app.core.network.TokenAuthenticator] (a synchronous OkHttp
 * [okhttp3.Authenticator] callback with no direct access to
 * [AuthRepository] -- injecting it there would create a DI cycle through
 * `AuthRepository -> ApiService -> AuthenticatedClient OkHttpClient ->
 * TokenAuthenticator`) telling [AuthRepository] that a refresh-on-401
 * definitively failed and [TokenStore] was already cleared.
 *
 * Mirrors `AuthManager.handleSessionExpired()` on iOS: this is a LOCAL
 * clear only, no server call, never re-enters [AuthRepository.logout].
 * Without this signal, a dead refresh token silently leaves the app
 * showing stale "signed in" UI until some other code path happens to
 * notice (see the doc comment this replaces on `TokenAuthenticator`).
 */
@Singleton
class SessionExpiryNotifier @Inject constructor() {
    private val _events = MutableSharedFlow<Unit>(extraBufferCapacity = 1)
    val events: SharedFlow<Unit> = _events.asSharedFlow()

    fun notifySessionExpired() {
        _events.tryEmit(Unit)
    }
}
