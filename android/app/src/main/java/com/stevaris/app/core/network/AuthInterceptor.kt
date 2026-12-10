package com.stevaris.app.core.network

import com.stevaris.app.core.auth.AccessTokenExpiry
import com.stevaris.app.core.auth.TokenStore
import com.stevaris.app.core.network.dto.RefreshRequest
import okhttp3.Interceptor
import okhttp3.Response
import javax.inject.Inject

/**
 * Attaches `Authorization: Bearer <token>` to every request except ones
 * marked `@Headers("X-Skip-Auth: true")` in [ApiService] -- the direct
 * analogue of `APIClient.requestRaw`'s `if authenticated { ... }` branch in
 * `APIClient.swift`. Refresh-on-401 itself lives in [TokenAuthenticator],
 * not here -- an `Interceptor` alone can't cleanly gate "only retry once".
 *
 * Discovery is the exception that cannot wait for a 401: Payment treats a
 * rejected token as signed-out and returns only public chargers with 200.
 * An access token that is already past `exp` is refreshed here, before
 * that call. A failed refresh leaves the header off so the public map
 * still loads, and does not sign the driver out.
 */
class AuthInterceptor @Inject constructor(
    private val tokenStore: TokenStore,
    private val refreshApi: TokenRefreshApi,
) : Interceptor {

    private val refreshLock = Any()

    override fun intercept(chain: Interceptor.Chain): Response {
        val original = chain.request()
        val skipAuth = original.header(SKIP_AUTH_HEADER) != null
        val builder = original.newBuilder().removeHeader(SKIP_AUTH_HEADER)

        if (!skipAuth) {
            freshAccessToken()?.let { token ->
                builder.header("Authorization", "Bearer $token")
            }
        }
        return chain.proceed(builder.build())
    }

    private fun freshAccessToken(): String? {
        val current = tokenStore.getAccessToken() ?: return null
        if (!AccessTokenExpiry.isExpired(current)) return current
        synchronized(refreshLock) {
            val latest = tokenStore.getAccessToken()
            if (latest != null && !AccessTokenExpiry.isExpired(latest)) return latest
            val refreshToken = tokenStore.getRefreshToken() ?: return null
            val refreshed = runCatching {
                refreshApi.refresh(RefreshRequest(refreshToken)).execute()
            }.getOrNull()
            val body = refreshed?.takeIf { it.isSuccessful }?.body()
            val access = body?.accessToken
            val rotated = body?.refreshToken
            if (access == null || rotated == null) return null
            tokenStore.saveTokens(access, rotated)
            return access
        }
    }

    companion object {
        const val SKIP_AUTH_HEADER = "X-Skip-Auth"
    }
}
