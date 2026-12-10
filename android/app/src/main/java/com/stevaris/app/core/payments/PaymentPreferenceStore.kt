package com.stevaris.app.core.payments

import android.content.Context
import androidx.datastore.preferences.core.booleanPreferencesKey
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.emptyPreferences
import androidx.datastore.preferences.preferencesDataStore
import dagger.hilt.android.qualifiers.ApplicationContext
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import java.io.IOException
import javax.inject.Inject
import javax.inject.Singleton

private val Context.paymentPreferenceDataStore by preferencesDataStore(name = "payment_preference")

/**
 * Persists the driver's PREFERRED payment method choice -- wallet (Google
 * Pay) vs their saved default card -- across app launches, so a choice
 * made once in [com.stevaris.app.features.wallet.WalletScreen] sticks for
 * every future session without re-asking on `SessionScreen`'s estimate
 * step each time. Direct port of `PaymentPreferenceStore.swift`, backed by
 * Jetpack DataStore instead of `UserDefaults` (same pattern as
 * [com.stevaris.app.core.session.ActiveSessionStore]).
 *
 * Pure client-side UX convenience for "which button should already be
 * selected" -- never money-sensitive state. The actual charge always goes
 * through `POST /v1/sessions/authorize`'s `prefer_wallet` flag (resolved
 * server-side against the caller's real saved cards/Stripe customer), so a
 * stale/cleared local default here can never cause an unintended charge.
 */
@Singleton
class PaymentPreferenceStore @Inject constructor(@ApplicationContext context: Context) {
    private val dataStore = context.paymentPreferenceDataStore
    private val keyPreferWallet = booleanPreferencesKey("prefer_wallet")

    /** `false` (prefer the saved default card) until the driver explicitly
     * opts into wallet/Google Pay -- matches the existing behavior for
     * every registered user with a saved card, so introducing this
     * preference changes nothing for anyone who never touches it. */
    suspend fun preferWallet(): Boolean =
        dataStore.data
            .catch { e -> if (e is IOException) emit(emptyPreferences()) else throw e }
            .map { it[keyPreferWallet] ?: false }
            .first()

    suspend fun setPreferWallet(prefer: Boolean) {
        dataStore.edit { it[keyPreferWallet] = prefer }
    }
}
