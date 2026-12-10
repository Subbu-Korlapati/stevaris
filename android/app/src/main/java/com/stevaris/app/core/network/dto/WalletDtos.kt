package com.stevaris.app.core.network.dto

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

// Payment-method / wallet DTOs (app/api/routes_methods.py,
// app/services/payment_methods_service.py::_public) -- direct ports of the
// matching structs in `Core/Models/APIModels.swift`. See
// [com.stevaris.app.core.payments.WalletRepository] for the call sites and
// [com.stevaris.app.features.wallet.WalletScreen] for the UI.

/** `POST /v1/methods/setup-intent` -- no request body fields today, kept as
 * its own type (rather than reusing [EmptyBody]) to mirror
 * `SetupIntentRequest` on iOS 1:1 in case the backend ever needs one. */
@Serializable
object SetupIntentRequest

@Serializable
data class SetupIntentResponse(
    @SerialName("client_secret") val clientSecret: String,
    @SerialName("setup_intent_id") val setupIntentId: String,
    @SerialName("customer_id") val customerId: String,
)

@Serializable
data class SavePaymentMethodRequest(
    @SerialName("payment_method_id") val paymentMethodId: String,
    @SerialName("set_default") val setDefault: Boolean? = true,
)

@Serializable
data class ReplacePaymentMethodRequest(
    @SerialName("new_payment_method_id") val newPaymentMethodId: String,
)

@Serializable
data class PaymentMethodDTO(
    val id: String,
    @SerialName("payment_method_id") val paymentMethodId: String? = null,
    val brand: String? = null,
    val last4: String? = null,
    @SerialName("exp_month") val expMonth: Int? = null,
    @SerialName("exp_year") val expYear: Int? = null,
    @SerialName("is_default") val isDefault: Boolean = false,
)

/** `GET /v1/methods` (app/api/routes_methods.py::list_payment_methods). */
@Serializable
data class PaymentMethodsList(
    @SerialName("payment_methods") val paymentMethods: List<PaymentMethodDTO> = emptyList(),
)
