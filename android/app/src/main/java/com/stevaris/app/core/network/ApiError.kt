package com.stevaris.app.core.network

import kotlinx.serialization.json.JsonElement

/**
 * Every error the network layer surfaces. Direct port of `APIError.swift`'s
 * enum. UI code should switch on [ApiError.Api.code] for known codes
 * (e.g. "payment_required", "rate_limited") -- see `app/api/errors.py`'s
 * `_STATUS_CODE` for the full set -- never pattern-match [message].
 */
sealed class ApiError(message: String?, cause: Throwable? = null) : Exception(message, cause) {

    class Api(
        val status: Int,
        val code: String,
        val apiMessage: String,
        val details: JsonElement?,
    ) : ApiError(apiMessage)

    /** Refresh-on-401 was attempted (or there was no refresh token to try)
     * and definitively failed -- the caller is signed out. */
    object Unauthorized : ApiError("Your session has expired. Please log in again.")

    class Decoding(val error: Throwable) : ApiError("The server returned an unexpected response.", error)

    class Transport(val error: Throwable) : ApiError(error.message, error)

    object InvalidResponse : ApiError("The server returned an unexpected response.")
}
