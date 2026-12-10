package com.stevaris.app.core.network

import com.stevaris.app.core.network.dto.ApiErrorEnvelope
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import retrofit2.HttpException
import java.io.IOException

/**
 * Single choke point every [ApiService] call in a repository should be
 * wrapped with -- the direct analogue of `APIClient.requestRaw`'s error
 * handling in `APIClient.swift`. Converts Retrofit/OkHttp's exception
 * vocabulary into the app-wide [ApiError] sealed hierarchy so every
 * ViewModel/repository catches exactly one error type.
 *
 * A 401 reaching this point means OkHttp's [TokenAuthenticator] already
 * attempted (and gave up on) a refresh -- see that class's doc comment --
 * so it is surfaced as [ApiError.Unauthorized] directly rather than a
 * generic [ApiError.Api], matching `APIClient.swift`'s
 * `throw APIError.unauthorized` after a failed refresh.
 */
suspend fun <T> apiCall(json: Json, block: suspend () -> T): T {
    try {
        return block()
    } catch (e: HttpException) {
        if (e.code() == 401) throw ApiError.Unauthorized
        val envelope = e.response()?.errorBody()?.string()?.let { raw ->
            runCatching { json.decodeFromString(ApiErrorEnvelope.serializer(), raw) }.getOrNull()
        }
        if (envelope != null) {
            throw ApiError.Api(e.code(), envelope.error.code, envelope.error.message, envelope.error.details)
        }
        throw ApiError.Api(e.code(), "unknown_error", "Request failed with status ${e.code()}.", null)
    } catch (e: SerializationException) {
        throw ApiError.Decoding(e)
    } catch (e: IOException) {
        throw ApiError.Transport(e)
    }
}
