package com.stevaris.app.core.profile

import com.stevaris.app.core.network.ApiService
import com.stevaris.app.core.network.apiCall
import com.stevaris.app.core.network.dto.Profile
import kotlinx.serialization.json.Json
import javax.inject.Inject
import javax.inject.Singleton

/**
 * `GET /v1/mobile/profile` (app/api/routes_mobile_profile.py) -- the
 * Android analogue of `PaymentAPI.swift`'s "Profile" section. Backs
 * `SettingsScreen`'s Account/Lifetime sections (name, phone, lifetime
 * session count + spend-by-currency) -- see `SettingsView.swift` for the
 * reference layout this ports.
 */
@Singleton
class ProfileRepository @Inject constructor(
    private val apiService: ApiService,
    private val json: Json,
) {
    suspend fun profile(): Profile = apiCall(json) { apiService.profile() }
}
