package com.stevaris.app.core.network

import com.stevaris.app.core.network.dto.AuthTokenResponse
import com.stevaris.app.core.network.dto.RefreshRequest
import retrofit2.Call
import retrofit2.http.Body
import retrofit2.http.Headers
import retrofit2.http.POST

/**
 * A second, minimal Retrofit surface used ONLY by [TokenAuthenticator],
 * built (see `NetworkModule`) against a plain [okhttp3.OkHttpClient] with
 * no [AuthInterceptor]/[TokenAuthenticator] attached. This breaks the
 * circular dependency an [ApiService]-based refresh call would otherwise
 * create (the OkHttpClient that owns the authenticator would depend on the
 * very API surface the authenticator needs to call), and avoids a 401 on
 * the refresh call itself ever re-entering [TokenAuthenticator].
 *
 * Returns a blocking [Call] (not `suspend`) because
 * `Authenticator.authenticate` is a synchronous OkHttp callback that
 * cannot suspend -- call `.execute()` on it, exactly as
 * `AuthManager.refreshAccessToken()` awaits a normal async call on iOS,
 * just synchronously instead.
 */
interface TokenRefreshApi {
    @Headers("X-Skip-Auth: true")
    @POST("v1/mobile/auth/refresh")
    fun refresh(@Body body: RefreshRequest): Call<AuthTokenResponse>
}
