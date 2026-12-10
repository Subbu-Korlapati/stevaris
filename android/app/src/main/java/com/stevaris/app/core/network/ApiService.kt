package com.stevaris.app.core.network

import com.stevaris.app.core.network.dto.ActiveSessionResponse
import com.stevaris.app.core.network.dto.AuthTokenResponse
import com.stevaris.app.core.network.dto.AuthorizeRequest
import com.stevaris.app.core.network.dto.AuthorizeResponse
import com.stevaris.app.core.network.dto.ChangePasswordRequest
import com.stevaris.app.core.network.dto.EmailOtpVerifyRequest
import com.stevaris.app.core.network.dto.EmptyBody
import com.stevaris.app.core.network.dto.EstimateRequest
import com.stevaris.app.core.network.dto.EstimateResponse
import com.stevaris.app.core.network.dto.ForgotPasswordRequest
import com.stevaris.app.core.network.dto.ChargingHistoryItem
import com.stevaris.app.core.network.dto.GoogleSignInRequest
import com.stevaris.app.core.network.dto.Invoice
import com.stevaris.app.core.network.dto.LoginRequest
import com.stevaris.app.core.network.dto.MeResponse
import com.stevaris.app.core.network.dto.MobileOtpSendRequest
import com.stevaris.app.core.network.dto.MobileOtpVerifyRequest
import com.stevaris.app.core.network.dto.MobileProfileUpdateRequest
import com.stevaris.app.core.network.dto.OtpSendResponse
import com.stevaris.app.core.network.dto.OtpVerifyResponse
import com.stevaris.app.core.network.dto.Page
import com.stevaris.app.core.network.dto.PaymentMethodDTO
import com.stevaris.app.core.network.dto.PaymentMethodsList
import com.stevaris.app.core.network.dto.Profile
import com.stevaris.app.core.network.dto.RefreshRequest
import com.stevaris.app.core.network.dto.RegisterRequest
import com.stevaris.app.core.network.dto.ReplacePaymentMethodRequest
import com.stevaris.app.core.network.dto.ResendVerificationRequest
import com.stevaris.app.core.network.dto.ResetPasswordRequest
import com.stevaris.app.core.network.dto.SavePaymentMethodRequest
import com.stevaris.app.core.network.dto.SessionProof
import com.stevaris.app.core.network.dto.SessionStatus
import com.stevaris.app.core.network.dto.SetupIntentResponse
import com.stevaris.app.core.network.dto.Station
import com.stevaris.app.core.network.dto.StopSessionResponse
import com.stevaris.app.core.network.dto.UpdateEmailRequest
import com.stevaris.app.core.network.dto.Vehicle
import com.stevaris.app.core.network.dto.VehicleWriteRequest
import com.stevaris.app.core.network.dto.VehiclesList
import retrofit2.http.Body
import retrofit2.http.DELETE
import retrofit2.http.GET
import retrofit2.http.Header
import retrofit2.http.Headers
import retrofit2.http.PATCH
import retrofit2.http.POST
import retrofit2.http.Path
import retrofit2.http.Query

/**
 * Exhaustive, typed call-site catalog -- the Android analogue of
 * `PaymentAPI.swift` (an `APIClient` extension). See `docs/API_CONTRACTS.md`
 * for wire shapes and `ios/README.md`'s "Screen ↔ API map" for
 * which screen calls what.
 *
 * `@Headers("X-Skip-Auth: true")` marks the endpoints iOS calls with
 * `authenticated: false` (public, or the caller doesn't have a token yet) --
 * [AuthInterceptor] reads this marker to skip attaching a bearer token, and
 * [TokenAuthenticator] reads it to skip the refresh-on-401 dance for them.
 *
 * The auth vertical slice, the two Discovery read endpoints, and the
 * charging-session/wallet/profile endpoints (Phase 4's "finish the app"
 * slice) are ported here. History/vehicles/invoices remain their own
 * follow-up slices per `docs/ROADMAP.md`, to keep that change reviewable.
 */
interface ApiService {

    @Headers("X-Skip-Auth: true")
    @POST("v1/mobile/auth/register")
    suspend fun register(@Body body: RegisterRequest): AuthTokenResponse

    @Headers("X-Skip-Auth: true")
    @POST("v1/mobile/auth/login")
    suspend fun login(@Body body: LoginRequest): AuthTokenResponse

    @Headers("X-Skip-Auth: true")
    @POST("v1/mobile/auth/refresh")
    suspend fun refresh(@Body body: RefreshRequest): AuthTokenResponse

    @Headers("X-Skip-Auth: true")
    @POST("v1/mobile/auth/resend-verification")
    suspend fun resendVerification(@Body body: ResendVerificationRequest)

    @GET("v1/mobile/auth/me")
    suspend fun me(): MeResponse

    @Headers("X-Skip-Auth: true")
    @POST("v1/mobile/auth/google")
    suspend fun googleSignIn(@Body body: GoogleSignInRequest): AuthTokenResponse

    @Headers("X-Skip-Auth: true")
    @POST("v1/mobile/auth/forgot-password")
    suspend fun forgotPassword(@Body body: ForgotPasswordRequest)

    /** Authenticated with the recovery-link token, not a normal signed-in
     * session -- see `AuthState.PendingPasswordReset`. */
    @POST("v1/mobile/auth/reset-password")
    suspend fun resetPassword(@Body body: ResetPasswordRequest)

    @POST("v1/mobile/auth/change-password")
    suspend fun changePassword(@Body body: ChangePasswordRequest)

    @POST("v1/mobile/auth/update-email")
    suspend fun updateEmail(@Body body: UpdateEmailRequest)

    @POST("v1/mobile/auth/logout")
    suspend fun logout(@Body body: EmptyBody = EmptyBody)

    @POST("v1/mobile/auth/otp/email/send")
    suspend fun sendEmailOtp(@Body body: EmptyBody = EmptyBody): OtpSendResponse

    @POST("v1/mobile/auth/otp/email/verify")
    suspend fun verifyEmailOtp(@Body body: EmailOtpVerifyRequest): OtpVerifyResponse

    @POST("v1/mobile/auth/otp/mobile/send")
    suspend fun sendMobileOtp(@Body body: MobileOtpSendRequest): OtpSendResponse

    @POST("v1/mobile/auth/otp/mobile/verify")
    suspend fun verifyMobileOtp(@Body body: MobileOtpVerifyRequest): OtpVerifyResponse

    @DELETE("v1/mobile/auth/account")
    suspend fun deleteAccount()

    /** Used by [com.stevaris.app.core.auth.AuthRepository] to reconcile a
     * still-open charging session on every sign-in -- see that class's
     * doc comment for why this must run before `AuthState` flips to
     * `SignedIn`. */
    @GET("v1/sessions/active")
    suspend fun activeSession(): ActiveSessionResponse

    // No X-Skip-Auth: anonymous browsing still works (AuthInterceptor
    // attaches a bearer only when a token exists), and a signed-in driver
    // sends the token so the backend can add that driver's private fleet
    // chargers. The server decides the set.
    @GET("v1/stations")
    suspend fun stations(
        @Query("lat") lat: Double? = null,
        @Query("lng") lng: Double? = null,
        @Query("radius_km") radiusKm: Double? = null,
        @Query("bbox") bbox: String? = null,
        @Query("connector_type") connectorType: String? = null,
        @Query("available_only") availableOnly: Boolean? = null,
        @Query("cursor") cursor: String? = null,
        @Query("limit") limit: Int = 20,
    ): Page<Station>

    // NO `X-Skip-Auth` here (2026-09-27, deliberately removed): unlike
    // `stations()` above, this call should still be reachable with no
    // signed-in user (anonymous map browsing keeps working exactly as
    // before -- [AuthInterceptor] only attaches a header when
    // `tokenStore.getAccessToken()` is non-null, it never blocks or throws
    // on a missing token), but the backend now personalizes the returned
    // `Station.tariff` to the caller's employee/public audience when they
    // ARE signed in -- see `routes_discovery.py::station_detail`'s
    // optional-auth dependency. Previously this endpoint never received
    // the bearer token at all, so a logged-in employee could never see
    // their real rate on this screen (they'd still see the correct rate at
    // checkout, since `/v1/sessions/authorize` was already fixed
    // separately).
    @GET("v1/stations/{chargePointIdentifier}")
    suspend fun station(@Path("chargePointIdentifier") chargePointIdentifier: String): Station

    // MARK: - Pricing / sessions (app/api/routes_payments.py, routes_sessions.py)

    @POST("v1/estimate")
    suspend fun estimate(@Body body: EstimateRequest): EstimateResponse

    /** [idempotencyKey] should be a fresh UUID generated once per user tap
     * of "Pay & charge" -- see `docs/DISCOVERY.md` §"Idempotency" and
     * [com.stevaris.app.features.session.SessionViewModel.authorize]. */
    @POST("v1/sessions/authorize")
    suspend fun authorize(
        @Body body: AuthorizeRequest,
        @Header("Idempotency-Key") idempotencyKey: String,
    ): AuthorizeResponse

    @GET("v1/sessions/{intentId}")
    suspend fun sessionStatus(@Path("intentId") intentId: String): SessionStatus

    @POST("v1/sessions/{intentId}/stop")
    suspend fun stopSession(
        @Path("intentId") intentId: String,
        @Body body: EmptyBody = EmptyBody,
        @Header("Idempotency-Key") idempotencyKey: String,
    ): StopSessionResponse

    @GET("v1/sessions/{intentId}/proof")
    suspend fun sessionProof(@Path("intentId") intentId: String): SessionProof

    @GET("v1/history/charging")
    suspend fun chargingHistory(
        @Query("cursor") cursor: String? = null,
        @Query("limit") limit: Int = 20,
    ): Page<ChargingHistoryItem>

    @GET("v1/invoices")
    suspend fun invoices(
        @Query("cursor") cursor: String? = null,
        @Query("limit") limit: Int = 20,
    ): Page<Invoice>

    @GET("v1/vehicles")
    suspend fun vehicles(): VehiclesList

    @POST("v1/vehicles")
    suspend fun addVehicle(@Body body: VehicleWriteRequest): Vehicle

    @PATCH("v1/vehicles/{id}")
    suspend fun updateVehicle(@Path("id") id: String, @Body body: VehicleWriteRequest): Vehicle

    @DELETE("v1/vehicles/{id}")
    suspend fun deleteVehicle(@Path("id") id: String)

    // MARK: - Payment methods / wallet (app/api/routes_methods.py)

    @POST("v1/methods/setup-intent")
    suspend fun createSetupIntent(@Body body: EmptyBody = EmptyBody): SetupIntentResponse

    @POST("v1/methods")
    suspend fun savePaymentMethod(@Body body: SavePaymentMethodRequest): PaymentMethodDTO

    @GET("v1/methods")
    suspend fun paymentMethods(): PaymentMethodsList

    @POST("v1/methods/{id}/default")
    suspend fun setDefaultPaymentMethod(
        @Path("id") id: String,
        @Body body: EmptyBody = EmptyBody,
    ): PaymentMethodDTO

    @DELETE("v1/methods/{id}")
    suspend fun deletePaymentMethod(@Path("id") id: String)

    /** Swap a saved card for a new one in a single call (carries over the
     * old card's default status server-side) -- use instead of a manual
     * add-then-delete when a card is expiring/reissued. See
     * `app/api/routes_methods.py::replace_payment_method`. */
    @POST("v1/methods/{id}/replace")
    suspend fun replacePaymentMethod(
        @Path("id") id: String,
        @Body body: ReplacePaymentMethodRequest,
    ): PaymentMethodDTO

    // MARK: - Profile (app/api/routes_mobile_profile.py)

    @GET("v1/mobile/profile")
    suspend fun profile(): Profile

    @PATCH("v1/mobile/profile")
    suspend fun updateProfile(@Body body: MobileProfileUpdateRequest): Profile
}
