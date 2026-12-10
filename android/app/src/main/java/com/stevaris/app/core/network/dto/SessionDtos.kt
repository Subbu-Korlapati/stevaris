package com.stevaris.app.core.network.dto

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

// Request/response DTOs for the charging-session lifecycle
// (app/api/routes_payments.py, routes_sessions.py) -- direct ports of the
// matching structs in `Core/Models/APIModels.swift` /
// `Core/Models/Generated/GeneratedAPIModels.swift`. [SessionStatus] and
// [ActiveSessionResponse] already live in `StationDtos.kt` (ported ahead of
// time for `AuthRepository`'s sign-in reconciliation); everything else
// needed by the estimate -> authorize -> active -> stop flow
// ([com.stevaris.app.features.session.SessionScreen]) lives here.

/** `POST /v1/estimate` (app/services/pricing_service.py::get_estimate). */
@Serializable
data class EstimateRequest(
    @SerialName("charge_point_identifier") val chargePointIdentifier: String,
    @SerialName("connector_id") val connectorId: Int?,
    @SerialName("est_kwh") val estKwh: Double,
    @SerialName("location_type") val locationType: String? = null,
)

@Serializable
data class EstimateResponse(
    @SerialName("charge_point_identifier") val chargePointIdentifier: String,
    @SerialName("connector_id") val connectorId: Int? = null,
    val currency: String,
    @SerialName("tariff_code") val tariffCode: String,
    @SerialName("price_per_kwh_e4") val pricePerKwhE4: Int,
    @SerialName("price_per_kwh_display") val pricePerKwhDisplay: String,
    @SerialName("session_fee_cents") val sessionFeeCents: Int,
    @SerialName("tou_multiplier_bp") val touMultiplierBp: Int,
    @SerialName("is_peak") val isPeak: Boolean,
    @SerialName("vat_rate_bp") val vatRateBp: Int,
    @SerialName("estimated_kwh") val estimatedKwh: Double,
    @SerialName("estimated_energy_cents") val estimatedEnergyCents: Int,
    @SerialName("recommended_hold_cents") val recommendedHoldCents: Int,
    @SerialName("recommended_hold_display") val recommendedHoldDisplay: String,
)

/**
 * `POST /v1/sessions/authorize` (app/api/routes_payments.py::authorize).
 * `paymentMethodId` null lets the backend resolve the caller's default
 * saved card server-side; `preferWallet` forces a hosted PaymentSheet
 * (Google Pay/new card) confirmation instead, even when a default saved
 * card exists -- mirrors [com.stevaris.app.features.wallet.WalletScreen]'s
 * preference toggle.
 */
@Serializable
data class AuthorizeRequest(
    @SerialName("charge_point_identifier") val chargePointIdentifier: String,
    @SerialName("connector_id") val connectorId: Int?,
    @SerialName("est_kwh") val estKwh: Double,
    @SerialName("payment_method_id") val paymentMethodId: String? = null,
    @SerialName("receipt_email") val receiptEmail: String? = null,
    @SerialName("location_type") val locationType: String? = null,
    @SerialName("prefer_wallet") val preferWallet: Boolean = false,
)

@Serializable
data class AuthorizeResponse(
    @SerialName("payment_intent_id") val paymentIntentId: String,
    val status: String,
    @SerialName("amount_authorized") val amountAuthorized: Int,
    val currency: String,
    @SerialName("id_tag") val idTag: String? = null,
    @SerialName("correlation_id") val correlationId: String? = null,
    @SerialName("client_secret") val clientSecret: String? = null,
    @SerialName("charge_point_identifier") val chargePointIdentifier: String,
    @SerialName("connector_id") val connectorId: Int? = null,
    @SerialName("requires_action") val requiresAction: Boolean? = null,
)

/** `POST /v1/sessions/{intent_id}/stop` (app/api/routes_sessions.py::stop_session). */
@Serializable
data class StopSessionResponse(
    val accepted: Boolean = false,
    @SerialName("intent_id") val intentId: String? = null,
    @SerialName("transaction_id") val transactionId: Int? = null,
    @SerialName("correlation_id") val correlationId: String? = null,
    val status: String? = null,
    val message: String? = null,
)
