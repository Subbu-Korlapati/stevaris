package com.stevaris.app.core.auth

import android.content.Context
import android.content.SharedPreferences
import androidx.security.crypto.EncryptedSharedPreferences
import androidx.security.crypto.MasterKey
import dagger.hilt.android.qualifiers.ApplicationContext
import javax.inject.Inject
import javax.inject.Singleton

/**
 * Direct analogue of `KeychainStore.swift`: persists exactly the two opaque
 * GoTrue tokens (access + refresh), never the password. Backed by
 * `EncryptedSharedPreferences` (AES-256-GCM, key in the Android Keystore) --
 * see `docs/ARCHITECTURE.md` §6 for why this is the correct iOS-Keychain
 * analogue, and `AndroidManifest.xml`/`data_extraction_rules.xml` for the
 * matching "never backed up" posture.
 *
 * Deliberately synchronous (`SharedPreferences.Editor.commit()`, not
 * `apply()`, and no `suspend`) -- [com.stevaris.app.core.network.TokenAuthenticator]
 * must read/write this from OkHttp's synchronous `Authenticator.authenticate`
 * callback, which cannot suspend.
 */
@Singleton
class TokenStore @Inject constructor(@ApplicationContext context: Context) {

    private val prefs: SharedPreferences by lazy {
        val masterKey = MasterKey.Builder(context)
            .setKeyScheme(MasterKey.KeyScheme.AES256_GCM)
            .build()
        EncryptedSharedPreferences.create(
            context,
            PREFS_FILE_NAME,
            masterKey,
            EncryptedSharedPreferences.PrefKeyEncryptionScheme.AES256_SIV,
            EncryptedSharedPreferences.PrefValueEncryptionScheme.AES256_GCM,
        )
    }

    @Synchronized
    fun getAccessToken(): String? = prefs.getString(KEY_ACCESS_TOKEN, null)

    @Synchronized
    fun getRefreshToken(): String? = prefs.getString(KEY_REFRESH_TOKEN, null)

    @Synchronized
    fun saveTokens(accessToken: String, refreshToken: String) {
        prefs.edit()
            .putString(KEY_ACCESS_TOKEN, accessToken)
            .putString(KEY_REFRESH_TOKEN, refreshToken)
            .commit()
    }

    @Synchronized
    fun clear() {
        prefs.edit().clear().commit()
    }

    companion object {
        // Referenced verbatim in data_extraction_rules.xml -- keep in sync.
        private const val PREFS_FILE_NAME = "stevaris_secure_prefs"
        private const val KEY_ACCESS_TOKEN = "access_token"
        private const val KEY_REFRESH_TOKEN = "refresh_token"
    }
}
