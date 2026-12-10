package com.stevaris.app

import android.app.Application
import com.stripe.android.PaymentConfiguration
import dagger.hilt.android.HiltAndroidApp

/**
 * Hilt entry point. Unlike iOS's manual `@EnvironmentObject` DI
 * (`StevarisApp.swift` constructing `AuthManager`/`LocationManager` at the
 * `App` root), the dependency graph itself lives in Hilt modules
 * (`core/network/NetworkModule.kt`, ...) -- this class only needs the
 * annotation to bootstrap it. See `docs/ARCHITECTURE.md` §3.
 */
@HiltAndroidApp
class StevarisApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        // Direct analogue of `StevarisApp.swift`'s
        // `StripeService.shared.configure(publishableKey:)` call at app
        // launch -- must happen before any `PaymentSheet`/`rememberPaymentSheet`
        // use (Wallet's "Add a card", the charging-session authorize flow).
        // See `app/build.gradle.kts`'s `STRIPE_PUBLISHABLE_KEY` doc comment.
        PaymentConfiguration.init(this, BuildConfig.STRIPE_PUBLISHABLE_KEY)
    }
}
