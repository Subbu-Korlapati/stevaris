package com.stevaris.app.core.location

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import androidx.core.content.ContextCompat
import com.google.android.gms.location.FusedLocationProviderClient
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority
import dagger.hilt.android.qualifiers.ApplicationContext
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.tasks.await
import javax.inject.Inject
import javax.inject.Singleton

data class Coordinate(val latitude: Double, val longitude: Double)

/**
 * Thin Fused Location Provider wrapper -- the Android analogue of the
 * foreground-location half of `Core/Location/LocationManager.swift` (the
 * discovery map's "nearby stations" query + the Navigate confirmation's
 * own coordinate).
 *
 * Arrival Mode's geofencing (`CLCircularRegion` monitoring on iOS) is
 * DELIBERATELY NOT ported in this slice -- see `docs/ROADMAP.md`'s
 * "Charger discovery + maps" entry for why (the Geofencing API plus a
 * foreground-service/background-location posture decision is better
 * scoped as its own reviewable change once this base slice is
 * validated). `ArrivalModeScreen` itself (photos/amenities/hours/
 * Confidence Score) is fully ported; only the auto-trigger-on-arrival
 * banner is deferred.
 */
@Singleton
class LocationProvider @Inject constructor(@ApplicationContext private val context: Context) {
    private val client: FusedLocationProviderClient = LocationServices.getFusedLocationProviderClient(context)

    fun hasLocationPermission(): Boolean =
        ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_FINE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED ||
            ContextCompat.checkSelfPermission(context, Manifest.permission.ACCESS_COARSE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED

    /**
     * `null` when permission isn't granted, the provider has no fix yet,
     * or the call itself fails -- every caller must treat "no location"
     * as a normal, non-blocking state (falls back to an unfiltered
     * `GET /v1/stations` call), same posture as `LocationManager.swift`'s
     * `didFailWithError` (best-effort, never blocks the UI).
     */
    @SuppressLint("MissingPermission") // guarded by hasLocationPermission() above
    suspend fun lastKnownLocation(): Coordinate? {
        if (!hasLocationPermission()) return null
        return try {
            val location = client.getCurrentLocation(Priority.PRIORITY_BALANCED_POWER_ACCURACY, null).await()
            location?.let { Coordinate(it.latitude, it.longitude) }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            null
        }
    }
}
