package com.stevaris.app.core.auth

import android.util.Base64
import org.json.JSONObject

/**
 * `exp` on a Supabase access token. A token we cannot read is treated as
 * still usable; Payment, not this check, decides whether the caller is signed in.
 * Discovery returns the public catalog instead of 401 when the token is rejected,
 * so an expired token has to be refreshed *before* that call.
 */
object AccessTokenExpiry {
    fun isExpired(token: String, skewSeconds: Long = 60): Boolean {
        val parts = token.split('.')
        if (parts.size < 2) return false
        return try {
            var segment = parts[1]
            val remainder = segment.length % 4
            if (remainder > 0) segment += "=".repeat(4 - remainder)
            val payload = String(
                Base64.decode(segment, Base64.URL_SAFE or Base64.NO_WRAP),
                Charsets.UTF_8,
            )
            val exp = JSONObject(payload).optLong("exp", 0L)
            if (exp <= 0L) false else exp <= (System.currentTimeMillis() / 1000) + skewSeconds
        } catch (_: Exception) {
            false
        }
    }
}
