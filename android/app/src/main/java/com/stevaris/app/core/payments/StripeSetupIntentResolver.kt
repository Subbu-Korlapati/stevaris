package com.stevaris.app.core.payments

import com.stripe.android.ApiResultCallback
import com.stripe.android.Stripe
import com.stripe.android.model.SetupIntent
import kotlinx.coroutines.suspendCancellableCoroutine
import javax.inject.Inject
import javax.inject.Singleton
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

/**
 * `PaymentSheetResult.Completed` alone doesn't carry the resulting
 * PaymentMethod id, so once a "Add card"/"Replace" SetupIntent has been
 * confirmed by PaymentSheet, this reads it back directly from Stripe
 * against the same client secret -- a public, non-sensitive lookup (no
 * card data involved). `POST /v1/methods` / `.../replace`
 * (`payment_methods_service.save_payment_method`/`replace_method`) need
 * exactly this `pm_...` token, not the SetupIntent id. Direct port of
 * `StripeService.paymentMethodID(fromSetupIntentClientSecret:)`.
 *
 * One of the only two classes in this app that call a
 * `com.stripe.android.*` type directly (the other being
 * `WalletScreen`/`SessionScreen`'s `rememberPaymentSheet` usage) --
 * mirrors the backend's own `PaymentProvider` boundary (no `stripe.*`
 * calls scattered elsewhere, per the workspace's payment-architecture
 * rule). [Stripe] itself is provided by [PaymentsModule].
 */
@Singleton
class StripeSetupIntentResolver @Inject constructor(
    private val stripe: Stripe,
) {
    suspend fun paymentMethodId(setupIntentClientSecret: String): String =
        suspendCancellableCoroutine { continuation ->
            stripe.retrieveSetupIntent(
                clientSecret = setupIntentClientSecret,
                callback = object : ApiResultCallback<SetupIntent> {
                    override fun onSuccess(result: SetupIntent) {
                        val paymentMethodId = result.paymentMethodId
                        if (paymentMethodId != null) {
                            continuation.resume(paymentMethodId)
                        } else {
                            continuation.resumeWithException(
                                IllegalStateException("Could not read the saved card's payment method id."),
                            )
                        }
                    }

                    override fun onError(e: Exception) {
                        continuation.resumeWithException(e)
                    }
                },
            )
        }
}
