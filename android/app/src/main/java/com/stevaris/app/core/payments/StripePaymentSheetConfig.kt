package com.stevaris.app.core.payments

import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import com.stevaris.app.BuildConfig
import com.stripe.android.paymentsheet.PaymentSheet

/**
 * Shared `PaymentSheet.Configuration` for both the Wallet "Add card"/
 * "Replace" SetupIntent flow ([com.stevaris.app.features.wallet.WalletScreen])
 * and the charging-session PaymentIntent confirmation flow
 * ([com.stevaris.app.features.session.SessionScreen]) -- direct analogue
 * of `StripeService.swift`'s `makePaymentSheet`/`makeSetupPaymentSheet`,
 * which build the same merchant config for both PaymentIntent and
 * SetupIntent sheets. Google Pay stays on this configuration. Stripe draws
 * the official Google Pay button inside the sheet when the device can use
 * it. That is the Play-supported integration. Do not remove `googlePay`
 * to mirror the iOS change: iOS had to present PassKit itself because
 * PaymentSheet hid Apple Pay until a card was already in Wallet, and App
 * Review looks for that sheet. Play does not.
 *
 * Manual capture (`app/adapters/stripe_adapter.py`) does not change this
 * configuration. The server still captures the PaymentIntent later.
 */
@Composable
fun rememberPaymentSheetConfiguration(
    merchantDisplayName: String = "Stevaris",
): PaymentSheet.Configuration = remember {
    PaymentSheet.Configuration(
        merchantDisplayName = merchantDisplayName,
        googlePay = PaymentSheet.GooglePayConfiguration(
            // Google Pay follows the publishable key. A pk_live_ key uses
            // Production. The placeholder key, and any pk_test_ key, uses Test.
            environment = if (BuildConfig.STRIPE_PUBLISHABLE_KEY.startsWith("pk_live_"))
                PaymentSheet.GooglePayConfiguration.Environment.Production
            else
                PaymentSheet.GooglePayConfiguration.Environment.Test,
            countryCode = "IE",
        ),
        allowsDelayedPaymentMethods = false,
    )
}
