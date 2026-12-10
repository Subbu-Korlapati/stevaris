package com.stevaris.app.core.session

import android.content.Context
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.emptyPreferences
import androidx.datastore.preferences.core.intPreferencesKey
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import dagger.hilt.android.qualifiers.ApplicationContext
import kotlinx.coroutines.flow.catch
import kotlinx.coroutines.flow.first
import java.io.IOException
import javax.inject.Inject
import javax.inject.Singleton

private val Context.activeSessionDataStore by preferencesDataStore(name = "active_session")

data class ActiveSessionRef(
    val intentId: String,
    val chargePointIdentifier: String,
    val connectorId: Int?,
)

/**
 * Direct analogue of `ActiveSessionStore.swift`: a resume pointer for the
 * CURRENT session across an app kill, NOT scoped per-account (deliberately
 * wiped on logout -- see [com.stevaris.app.core.auth.AuthRepository]'s
 * `clearLocalSession`). Backed by Jetpack DataStore (Preferences), the
 * direct successor to iOS's `UserDefaults` usage for the same value --
 * see `docs/ARCHITECTURE.md` §6.
 *
 * Only the fields [com.stevaris.app.core.auth.AuthRepository]'s sign-in
 * reconciliation needs are ported in this Phase 3 slice; the full
 * resume-sheet UI is Phase 4 (Session flow) scope per `docs/ROADMAP.md`.
 */
@Singleton
class ActiveSessionStore @Inject constructor(@ApplicationContext context: Context) {
    private val dataStore = context.activeSessionDataStore

    private val keyIntentId = stringPreferencesKey("intent_id")
    private val keyChargePointIdentifier = stringPreferencesKey("charge_point_identifier")
    private val keyConnectorId = intPreferencesKey("connector_id")

    /**
     * Last value [save], [clear], or [current] observed. Tab switches dispose
     * the Discover back stack and construct a new [com.stevaris.app.features.session.SessionViewModel]
     * before DataStore can be read; the new screen was starting on the quote
     * ("Review" / Pay & charge) for that gap. [peek] is only valid after one
     * of those calls in this process — a cold start still goes through [current].
     */
    @Volatile private var cached: ActiveSessionRef? = null
    @Volatile private var hasCached: Boolean = false

    fun peek(): ActiveSessionRef? = if (hasCached) cached else null

    suspend fun save(ref: ActiveSessionRef) {
        cached = ref
        hasCached = true
        dataStore.edit { prefs ->
            prefs[keyIntentId] = ref.intentId
            prefs[keyChargePointIdentifier] = ref.chargePointIdentifier
            if (ref.connectorId != null) {
                prefs[keyConnectorId] = ref.connectorId
            } else {
                prefs.remove(keyConnectorId)
            }
        }
    }

    suspend fun clear() {
        cached = null
        hasCached = true
        dataStore.edit { it.clear() }
    }

    suspend fun current(): ActiveSessionRef? {
        val prefs = dataStore.data
            .catch { e -> if (e is IOException) emit(emptyPreferences()) else throw e }
            .first()
        val intentId = prefs[keyIntentId]
        val chargePointIdentifier = prefs[keyChargePointIdentifier]
        val ref = if (intentId == null || chargePointIdentifier == null) {
            null
        } else {
            ActiveSessionRef(intentId, chargePointIdentifier, prefs[keyConnectorId])
        }
        cached = ref
        hasCached = true
        return ref
    }
}
