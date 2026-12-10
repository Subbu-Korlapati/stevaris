package com.stevaris.app.core.history

import com.stevaris.app.core.network.ApiService
import com.stevaris.app.core.network.apiCall
import com.stevaris.app.core.network.dto.ChargingHistoryItem
import com.stevaris.app.core.network.dto.Invoice
import com.stevaris.app.core.network.dto.SessionProof
import kotlinx.serialization.json.Json
import javax.inject.Inject
import javax.inject.Singleton

@Singleton
class HistoryRepository @Inject constructor(
    private val apiService: ApiService,
    private val json: Json,
) {
    suspend fun chargingHistory(limit: Int = 20): List<ChargingHistoryItem> =
        apiCall(json) { apiService.chargingHistory(limit = limit) }.items

    suspend fun sessionProof(intentId: String): SessionProof =
        apiCall(json) { apiService.sessionProof(intentId) }

    /**
     * `GET /v1/invoices` has no payment-intent filter. The list is small and
     * newest-first, so the receipt screen matches client-side, same as
     * `ReceiptView.swift`.
     */
    suspend fun invoiceForIntent(intentId: String): Invoice? =
        apiCall(json) { apiService.invoices(limit = 20) }.items
            .firstOrNull { it.paymentIntentId == intentId }
}
