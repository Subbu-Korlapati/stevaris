package com.stevaris.app.core.network

import com.stevaris.app.core.auth.SessionExpiryNotifier
import com.stevaris.app.core.auth.TokenStore
import com.stevaris.app.core.network.dto.RefreshRequest
import okhttp3.Authenticator
import okhttp3.Request
import okhttp3.Response
import okhttp3.Route
import javax.inject.Inject
import javax.inject.Provider

/**
 * Refresh-on-401-then-retry-exactly-once, the direct analogue of
 * `APIClient.requestRaw`'s `isRetryAfterRefresh` branch in
 * `APIClient.swift`. An OkHttp [Authenticator] (not just an [okhttp3.Interceptor])
 * is the correct seam for this: it's only invoked on a 401, and OkHttp
 * itself tracks the response chain so "have we already retried this
 * request" is answered by walking `response.priorResponse` rather than
 * hand-rolled state.
 *
 * `synchronized(this)` collapses concurrent 401s (e.g. two in-flight
 * requests whose tokens both just expired) into a single refresh call --
 * a thread that loses the race simply notices [TokenStore] already has a
 * newer token than the one its own failed request used, and retries with
 * that instead of refreshing again.
 */
class TokenAuthenticator @Inject constructor(
    private val tokenStore: TokenStore,
    private val refreshApi: Provider<TokenRefreshApi>,
    private val sessionExpiryNotifier: SessionExpiryNotifier,
) : Authenticator {

    override fun authenticate(route: Route?, response: Response): Request? {
        // Public/no-auth endpoints never get a token attached in the first
        // place, so a 401 from one of them is a real "unauthenticated"
        // rejection, not an expired-token case -- don't attempt a refresh.
        if (response.request.header(AuthInterceptor.SKIP_AUTH_HEADER) != null) return null
        if (responseChainLength(response) >= 2) return null // already retried once

        val failedToken = response.request.header("Authorization")?.removePrefix("Bearer ")

        synchronized(this) {
            val currentToken = tokenStore.getAccessToken()
            if (currentToken != null && currentToken != failedToken) {
                // Another thread already refreshed while we were waiting.
                return response.request.newBuilder()
                    .header("Authorization", "Bearer $currentToken")
                    .build()
            }

            val refreshToken = tokenStore.getRefreshToken()
            if (refreshToken == null) {
                tokenStore.clear()
                sessionExpiryNotifier.notifySessionExpired()
                return null
            }

            val refreshed = runCatching {
                refreshApi.get().refresh(RefreshRequest(refreshToken)).execute()
            }.getOrNull()

            val body = refreshed?.takeIf { it.isSuccessful }?.body()
            val newAccessToken = body?.accessToken
            val newRefreshToken = body?.refreshToken
            if (newAccessToken == null || newRefreshToken == null) {
                // Refresh itself failed -- definitively signed out. The
                // caller sees this surface as ApiError.Unauthorized via
                // apiCall(); [sessionExpiryNotifier] actively pushes
                // AuthRepository to SignedOut (see its doc comment) rather
                // than relying on something else eventually noticing
                // TokenStore is empty, mirroring
                // AuthManager.handleSessionExpired()'s "local clear only,
                // never re-enter logout()" contract.
                tokenStore.clear()
                sessionExpiryNotifier.notifySessionExpired()
                return null
            }

            tokenStore.saveTokens(newAccessToken, newRefreshToken)
            return response.request.newBuilder()
                .header("Authorization", "Bearer $newAccessToken")
                .build()
        }
    }

    private fun responseChainLength(response: Response): Int {
        var count = 1
        var prior = response.priorResponse
        while (prior != null) {
            count++
            prior = prior.priorResponse
        }
        return count
    }
}
