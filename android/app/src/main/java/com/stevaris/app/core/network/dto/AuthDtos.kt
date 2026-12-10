package com.stevaris.app.core.network.dto

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

// Request/response DTOs for `POST/GET /v1/mobile/auth/*`
// (app/api/routes_mobile_auth.py). Field names mirror
// `Core/Models/APIModels.swift`'s hand-authored request/response structs
// 1:1 -- see that file for the backend source each type maps to.
//
// Every response DTO decodes tolerantly by default (kotlinx.serialization's
// `ignoreUnknownKeys` + `coerceInputValues`, configured once in
// NetworkModule) for the same reason the Swift `Codable` conformances are
// hand-written rather than derived: several of these routes return extra,
// internal-only fields no client needs.

@Serializable
object EmptyBody

@Serializable
data class RegisterRequest(
    val email: String,
    val password: String,
    @SerialName("full_name") val fullName: String? = null,
)

@Serializable
data class LoginRequest(
    val email: String,
    val password: String,
)

@Serializable
data class RefreshRequest(
    @SerialName("refresh_token") val refreshToken: String,
)

@Serializable
data class ResendVerificationRequest(val email: String)

/** `idToken` is the Google ID token from Credential Manager / Google
 * Sign-In for Android -- see `AuthRepository.signInWithGoogle`'s doc
 * comment for the one-time Google Cloud Console setup this depends on. */
@Serializable
data class GoogleSignInRequest(@SerialName("id_token") val idToken: String)

@Serializable
data class ForgotPasswordRequest(val email: String)

@Serializable
data class ResetPasswordRequest(@SerialName("new_password") val newPassword: String)

@Serializable
data class ChangePasswordRequest(
    @SerialName("current_password") val currentPassword: String,
    @SerialName("new_password") val newPassword: String,
)

@Serializable
data class UpdateEmailRequest(
    @SerialName("current_password") val currentPassword: String,
    @SerialName("new_email") val newEmail: String,
)

@Serializable
data class EmailOtpVerifyRequest(val code: String)

@Serializable
data class MobileOtpSendRequest(val phone: String)

@Serializable
data class MobileOtpVerifyRequest(val phone: String, val code: String)

@Serializable
data class AuthUserSummary(
    val id: String? = null,
    val email: String? = null,
)

/** `POST /v1/mobile/auth/{register,login,apple,google,refresh}`. Tokens are
 * always issued regardless of verification status --
 * [verificationRequired] is the signal to gate the main app behind
 * identity verification until an OTP is confirmed. */
@Serializable
data class AuthTokenResponse(
    @SerialName("access_token") val accessToken: String? = null,
    @SerialName("refresh_token") val refreshToken: String? = null,
    @SerialName("token_type") val tokenType: String? = null,
    @SerialName("expires_in") val expiresIn: Int? = null,
    val user: AuthUserSummary? = null,
    @SerialName("customer_id") val customerId: String? = null,
    @SerialName("verification_required") val verificationRequired: Boolean? = null,
)

@Serializable
data class OtpSendResponse(
    val status: String,
    val channel: String,
    val destination: String? = null,
)

@Serializable
data class OtpVerifyResponse(
    val status: String,
    val channel: String,
    @SerialName("customer_id") val customerId: String? = null,
)

/** `GET /v1/mobile/auth/me`. */
@Serializable
data class MeResponse(
    val id: String,
    val email: String? = null,
    val role: String? = null,
    @SerialName("is_admin") val isAdmin: Boolean = false,
    @SerialName("verification_required") val verificationRequired: Boolean? = null,
)
