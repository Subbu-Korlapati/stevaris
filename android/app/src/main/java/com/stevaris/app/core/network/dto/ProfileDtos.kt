package com.stevaris.app.core.network.dto

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable

// `GET/PATCH /v1/mobile/profile` (app/api/routes_mobile_profile.py) --
// Stevaris-exclusive, NOT the legacy web-shared `/v1/profile`. Direct
// ports of `APIModels.swift`'s `Profile`/`ProfileStats`/
// `MobileProfileUpdateRequest`. See `SettingsScreen`'s "Account"/"Lifetime"
// sections for the UI.

@Serializable
data class ProfileStats(
    @SerialName("total_sessions") val totalSessions: Int = 0,
    /** Spend broken down PER CURRENCY, e.g. `{"EUR": 4820, "GBP": 1250}` --
     * a customer can genuinely have captured sessions in more than one
     * currency (home market + travel), so there is no single meaningful
     * "total spend" number to sum into. See
     * `app/repositories/payment_intents.py::customer_stats`. */
    @SerialName("total_spend_by_currency") val totalSpendByCurrency: Map<String, Int> = emptyMap(),
) {
    /** Stable currency-ascending order for display, mirroring
     * `Profile.swift`'s `sortedSpendByCurrency`. */
    val sortedSpendByCurrency: List<Pair<String, Int>>
        get() = totalSpendByCurrency.toList().sortedBy { it.first }
}

@Serializable
data class Profile(
    val id: String,
    val email: String? = null,
    @SerialName("full_name") val fullName: String? = null,
    val phone: String? = null,
    @SerialName("marketing_opt_in") val marketingOptIn: Boolean = false,
    @SerialName("customer_id") val customerId: String? = null,
    @SerialName("default_payment_method") val defaultPaymentMethod: PaymentMethodDTO? = null,
    val stats: ProfileStats = ProfileStats(),
)

@Serializable
data class MobileProfileUpdateRequest(
    @SerialName("full_name") val fullName: String? = null,
    @SerialName("marketing_opt_in") val marketingOptIn: Boolean? = null,
)
