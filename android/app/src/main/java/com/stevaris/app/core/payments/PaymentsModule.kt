package com.stevaris.app.core.payments

import android.content.Context
import com.stevaris.app.BuildConfig
import com.stripe.android.Stripe
import dagger.Module
import dagger.Provides
import dagger.hilt.InstallIn
import dagger.hilt.android.qualifiers.ApplicationContext
import dagger.hilt.components.SingletonComponent
import javax.inject.Singleton

/**
 * Provides the single [Stripe] client instance this app uses to resolve a
 * confirmed SetupIntent's `pm_...` id ([StripeSetupIntentResolver]) --
 * separate from `PaymentConfiguration.init(...)` in
 * `StevarisApplication.onCreate`, which configures `PaymentSheet`/
 * `rememberPaymentSheet` (the actual card-collection UI) instead.
 */
@Module
@InstallIn(SingletonComponent::class)
object PaymentsModule {
    @Provides
    @Singleton
    fun provideStripe(@ApplicationContext context: Context): Stripe =
        Stripe(context, BuildConfig.STRIPE_PUBLISHABLE_KEY)
}
