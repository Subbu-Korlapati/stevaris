package com.stevaris.app.core.network.dto

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

/** `GET /v1/history/charging`. Mirrors `ChargingHistoryItem` in `APIModels.swift`. */
@Serializable
data class ChargingHistoryItem(
    @SerialName("payment_intent_id") val paymentIntentId: String,
    @SerialName("transaction_id") val transactionId: Int? = null,
    @SerialName("charge_point_identifier") val chargePointIdentifier: String? = null,
    @SerialName("connector_id") val connectorId: Int? = null,
    val status: String,
    @SerialName("amount_captured") val amountCaptured: Int? = null,
    val currency: String? = null,
    @SerialName("started_at") val startedAt: String? = null,
    @SerialName("captured_at") val capturedAt: String? = null,
)

/** One row of `GET /v1/sessions/{id}/proof`. */
@Serializable
data class SessionProofEntry(
    val action: String,
    val label: String,
    val description: String,
    val amount: Int? = null,
    @SerialName("previous_status") val previousStatus: String? = null,
    @SerialName("new_status") val newStatus: String? = null,
    @SerialName("occurred_at") val occurredAt: String? = null,
)

/** `GET /v1/sessions/{id}/proof`. */
@Serializable
data class SessionProof(
    @SerialName("payment_intent_id") val paymentIntentId: String,
    @SerialName("charge_point_identifier") val chargePointIdentifier: String? = null,
    @SerialName("connector_id") val connectorId: Int? = null,
    val currency: String? = null,
    val status: String,
    @SerialName("amount_authorized") val amountAuthorized: Int? = null,
    @SerialName("amount_captured") val amountCaptured: Int? = null,
    val timeline: List<SessionProofEntry> = emptyList(),
)

/** `GET /v1/invoices`. A raw invoice row, same fields as `Invoice` in `APIModels.swift`. */
@Serializable
data class Invoice(
    val id: String,
    @SerialName("payment_intent_id") val paymentIntentId: String? = null,
    @SerialName("invoice_number") val invoiceNumber: String? = null,
    val currency: String? = null,
    @SerialName("amount_net") val amountNet: Int? = null,
    @SerialName("amount_tax") val amountTax: Int? = null,
    @SerialName("amount_gross") val amountGross: Int? = null,
    @SerialName("tax_country") val taxCountry: String? = null,
    @SerialName("tax_rate_bp") val taxRateBp: Int? = null,
    val status: String? = null,
    @SerialName("invoice_pdf_url") val invoicePdfUrl: String? = null,
    @SerialName("hosted_invoice_url") val hostedInvoiceUrl: String? = null,
    @SerialName("issued_at") val issuedAt: String? = null,
    @SerialName("created_at") val createdAt: String? = null,
    @SerialName("energy_kwh") val energyKwh: Double? = null,
)
