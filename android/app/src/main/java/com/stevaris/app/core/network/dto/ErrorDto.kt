package com.stevaris.app.core.network.dto

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.JsonElement

/**
 * The stable `{"error": {"code","message","details"}}` envelope every
 * non-2xx `payment-api` response uses (`app/api/errors.py::_envelope`).
 * Mirrors `APIErrorBody`/`APIErrorEnvelope` in `APIModels.swift` --
 * callers should switch on [ApiErrorBody.code], never [ApiErrorBody.message].
 */
@Serializable
data class ApiErrorBody(
    val code: String,
    val message: String,
    val details: JsonElement? = null,
)

@Serializable
data class ApiErrorEnvelope(val error: ApiErrorBody)
