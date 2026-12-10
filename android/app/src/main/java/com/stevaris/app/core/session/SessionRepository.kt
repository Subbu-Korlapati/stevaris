package com.stevaris.app.core.session

import com.stevaris.app.core.network.ApiService
import com.stevaris.app.core.network.apiCall
import com.stevaris.app.core.network.dto.ActiveSessionResponse
import com.stevaris.app.core.network.dto.AuthorizeRequest
import com.stevaris.app.core.network.dto.AuthorizeResponse
import com.stevaris.app.core.network.dto.EstimateRequest
import com.stevaris.app.core.network.dto.EstimateResponse
import com.stevaris.app.core.network.dto.SessionStatus
import com.stevaris.app.core.network.dto.StopSessionResponse
import kotlinx.serialization.json.Json
import java.util.UUID
import javax.inject.Inject
import javax.inject.Singleton

/**
 * Pricing/session-lifecycle calls (`POST /v1/estimate`,
 * `POST /v1/sessions/authorize`, `GET /v1/sessions/{id}`,
 * `POST /v1/sessions/{id}/stop`) -- the Android analogue of the
 * "Pricing / sessions" section of `PaymentAPI.swift`. See
 * [com.stevaris.app.features.session.SessionViewModel] for the state
 * machine that drives calls into this repository.
 *
 * All charging-session money mutations go through here, never a direct
 * OCPP/Bridge call from the app -- the backend is what actually talks to
 * the Bridge client per the workspace's payment-architecture rule; this
 * app only ever calls `payment-api`'s own REST surface.
 */
@Singleton
class SessionRepository @Inject constructor(
    private val apiService: ApiService,
    private val json: Json,
) {
    suspend fun estimate(chargePointIdentifier: String, connectorId: Int?, estKwh: Double): EstimateResponse =
        apiCall(json) {
            apiService.estimate(EstimateRequest(chargePointIdentifier, connectorId, estKwh))
        }

    /** Generates its own fresh `Idempotency-Key` UUID once per call -- the
     * caller must invoke this exactly once per user tap of "Pay & charge",
     * never retry-loop it with the same in-flight call. */
    suspend fun authorize(
        chargePointIdentifier: String,
        connectorId: Int?,
        estKwh: Double,
        paymentMethodId: String? = null,
        preferWallet: Boolean = false,
    ): AuthorizeResponse = apiCall(json) {
        apiService.authorize(
            AuthorizeRequest(
                chargePointIdentifier = chargePointIdentifier,
                connectorId = connectorId,
                estKwh = estKwh,
                paymentMethodId = paymentMethodId,
                preferWallet = preferWallet,
            ),
            idempotencyKey = UUID.randomUUID().toString(),
        )
    }

    suspend fun sessionStatus(intentId: String): SessionStatus =
        apiCall(json) { apiService.sessionStatus(intentId) }

    /** `GET /v1/sessions/active`. The dashboard banner uses this the same way iOS does. */
    suspend fun activeSession(): ActiveSessionResponse =
        apiCall(json) { apiService.activeSession() }

    suspend fun stopSession(intentId: String): StopSessionResponse =
        apiCall(json) {
            apiService.stopSession(intentId, idempotencyKey = UUID.randomUUID().toString())
        }
}
