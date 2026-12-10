package com.stevaris.app.core.payments

import com.stevaris.app.core.network.ApiService
import com.stevaris.app.core.network.apiCall
import com.stevaris.app.core.network.dto.PaymentMethodDTO
import com.stevaris.app.core.network.dto.ReplacePaymentMethodRequest
import com.stevaris.app.core.network.dto.SavePaymentMethodRequest
import com.stevaris.app.core.network.dto.SetupIntentResponse
import kotlinx.serialization.json.Json
import javax.inject.Inject
import javax.inject.Singleton

/**
 * Payment method management (`GET/POST/DELETE /v1/methods`,
 * `POST /v1/methods/{id}/default`, `POST /v1/methods/{id}/replace`,
 * `POST /v1/methods/setup-intent`) -- the Android analogue of the "Wallet"
 * section of `PaymentAPI.swift`. Adding/replacing a card presents Stripe's
 * PaymentSheet against a fresh SetupIntent -- see
 * [com.stevaris.app.features.wallet.WalletViewModel].
 *
 * No card data (PAN/CVV) ever passes through this class or app code at
 * all -- PaymentSheet collects it directly against the `client_secret`
 * this hands back, per the workspace's "never store/log card data" rule.
 */
@Singleton
class WalletRepository @Inject constructor(
    private val apiService: ApiService,
    private val json: Json,
) {
    suspend fun createSetupIntent(): SetupIntentResponse =
        apiCall(json) { apiService.createSetupIntent() }

    suspend fun paymentMethods(): List<PaymentMethodDTO> =
        apiCall(json) { apiService.paymentMethods() }.paymentMethods

    /** First card ever saved always becomes the default -- there is
     * otherwise no way to charge it. */
    suspend fun savePaymentMethod(paymentMethodId: String, setDefault: Boolean): PaymentMethodDTO =
        apiCall(json) {
            apiService.savePaymentMethod(SavePaymentMethodRequest(paymentMethodId, setDefault))
        }

    suspend fun replacePaymentMethod(id: String, newPaymentMethodId: String): PaymentMethodDTO =
        apiCall(json) {
            apiService.replacePaymentMethod(id, ReplacePaymentMethodRequest(newPaymentMethodId))
        }

    suspend fun setDefaultPaymentMethod(id: String): PaymentMethodDTO =
        apiCall(json) { apiService.setDefaultPaymentMethod(id) }

    suspend fun deletePaymentMethod(id: String) {
        apiCall(json) { apiService.deletePaymentMethod(id) }
    }
}
