package com.stevaris.app.core.session

import com.stevaris.app.BuildConfig
import com.stevaris.app.core.network.PlainClient
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import okhttp3.HttpUrl.Companion.toHttpUrl
import javax.inject.Inject
import javax.inject.Singleton

/** One frame from `WS /v1/sessions/{id}/live`. Same fields as `LiveSessionSnapshot` on iOS. */
@Serializable
data class LiveSessionSnapshot(
    @SerialName("intent_id") val intentId: String? = null,
    val status: String? = null,
    val state: String? = null,
    @SerialName("energy_kwh") val energyKwh: Double? = null,
    @SerialName("power_kw") val powerKw: Double? = null,
    @SerialName("running_cost") val runningCost: Int? = null,
    val currency: String? = null,
)

/**
 * Authenticated live-meter socket. The token rides on `?token=`, matching
 * `LiveSessionSocket.swift`, because the backend's websocket handshake reads
 * that query param rather than an Authorization header.
 */
@Singleton
class LiveSessionSocket @Inject constructor(
    @PlainClient private val client: OkHttpClient,
    private val json: Json,
) {
    fun snapshots(intentId: String, accessToken: String): Flow<LiveSessionSnapshot> = callbackFlow {
        val http = BuildConfig.API_BASE_URL.toHttpUrl()
        val url = http.newBuilder()
            .scheme(if (http.isHttps) "wss" else "ws")
            .addPathSegments("v1/sessions/$intentId/live")
            .addQueryParameter("token", accessToken)
            .build()
        val socket = client.newWebSocket(
            Request.Builder().url(url).build(),
            object : WebSocketListener() {
                override fun onMessage(webSocket: WebSocket, text: String) {
                    runCatching { json.decodeFromString(LiveSessionSnapshot.serializer(), text) }
                        .getOrNull()
                        ?.let { trySend(it) }
                }

                override fun onClosing(webSocket: WebSocket, code: Int, reason: String) {
                    webSocket.close(code, null)
                    close()
                }

                override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
                    close(t)
                }
            },
        )
        awaitClose { socket.close(1001, null) }
    }
}
