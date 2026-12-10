import Combine
import CoreLocation
import Foundation
import UserNotifications

/// Thin `CLLocationManager` wrapper for the discovery map (`GET /v1/stations?lat&lng`)
/// AND, since the geolocation-mapping plan's mobile Phase, Arrival Mode's
/// `CLCircularRegion` geofencing (`startMonitoringArrival`/`stopMonitoringArrival`
/// below) -- one shared `CLLocationManager`/delegate rather than a second
/// instance, since iOS treats authorization/region-monitoring state per
/// `CLLocationManager` object, not per call site.
@MainActor
public final class LocationManager: NSObject, ObservableObject {
    @Published public private(set) var authorizationStatus: CLAuthorizationStatus
    @Published public private(set) var currentCoordinate: CLLocationCoordinate2D?
    /// The station whose Arrival Mode geofence the driver has just entered
    /// (set by `didEnterRegion`, cleared by `dismissArrival()`). Consumed by
    /// a single app-wide banner (`App/MainTabView.swift`) rather than a
    /// per-screen one, since the driver is very unlikely to still have the
    /// station detail screen open by the time they physically arrive.
    @Published public private(set) var arrivedStation: Station?

    private let manager: CLLocationManager
    /// The station backing the single currently-monitored region, if any --
    /// kept here (not just the region itself) so `didEnterRegion` can hand
    /// the banner a full `Station` with zero extra network round trip,
    /// matching `ArrivalModeView`'s existing "no separate fetch" contract.
    private var monitoredStation: Station?

    /// Below this, consumer-grade GPS/Wi-Fi positioning error routinely
    /// exceeds the region radius itself, producing spurious enter/exit
    /// events -- mirrors the backend's own floor intuition
    /// (`app/config.py`'s `default_geofence_radius_m` default is 150).
    /// Explicitly `nonisolated` (rather than relying on the "constant Sendable
    /// let" exception) so `effectiveRadiusMeters` below can read it from a
    /// `nonisolated static func` with no ambiguity.
    nonisolated private static let minimumRadiusMeters: CLLocationDistance = 50

    public override init() {
        self.manager = CLLocationManager()
        self.authorizationStatus = manager.authorizationStatus
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    public func requestPermission() {
        manager.requestWhenInUseAuthorization()
    }

    public func startUpdating() {
        manager.startUpdatingLocation()
    }

    public func stopUpdating() {
        manager.stopUpdatingLocation()
    }

    // MARK: - Arrival Mode geofencing (geolocation-mapping plan §3 Phase 5)

    /// Requests the "upgrade" to Always authorization. Only meaningful once
    /// `.authorizedWhenInUse` has already been granted (calling this from
    /// `.notDetermined` just shows the same When-In-Use prompt); a denial
    /// leaves region monitoring working while the app is foregrounded/
    /// recently backgrounded, it simply won't relaunch a fully-terminated
    /// app on arrival -- never treated as an error, same convention as
    /// `didFailWithError` below.
    public func requestAlwaysPermission() {
        manager.requestAlwaysAuthorization()
    }

    /// The effective Arrival Mode radius for a station, clamped to a sane
    /// floor. Pure/`nonisolated` so it's unit-testable without a real
    /// `CLLocationManager` -- see `StevarisTests/LocationManagerTests.swift`.
    nonisolated public static func effectiveRadiusMeters(for station: Station) -> CLLocationDistance {
        let backendValue = station.geofenceRadiusM ?? station.site?.geofenceRadiusM
        let meters = Double(backendValue ?? 150)
        return max(meters, minimumRadiusMeters)
    }

    /// Starts monitoring a single `CLCircularRegion` around `station` for
    /// arrival, replacing any previously-monitored one -- Stevaris only ever
    /// cares about "has the driver reached the ONE station they're currently
    /// heading to", never several at once, which also keeps this well clear
    /// of iOS's system-wide 20-region-per-app monitoring limit. No-ops
    /// (fails open) if the station has no coordinates or region monitoring
    /// isn't available on this device -- Arrival Mode's on-screen content
    /// (`ArrivalModeView`) works perfectly well without ever being
    /// auto-triggered, so this is pure upside, never a blocking dependency.
    public func startMonitoringArrival(for station: Station) {
        guard let latitude = station.latitude, let longitude = station.longitude else { return }
        guard CLLocationManager.isMonitoringAvailable(for: CLCircularRegion.self) else { return }
        stopMonitoringArrival()

        let region = CLCircularRegion(
            center: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
            radius: Self.effectiveRadiusMeters(for: station),
            identifier: station.chargePointIdentifier
        )
        region.notifyOnEntry = true
        region.notifyOnExit = false
        monitoredStation = station
        manager.startMonitoring(for: region)
    }

    /// Stops monitoring the current arrival region, if any. Called both
    /// when the driver starts navigating to a *different* station (see
    /// `startMonitoringArrival`) and once arrival has actually fired
    /// (`didEnterRegion`) -- a region's whole job is done after one entry,
    /// so there is nothing gained by leaving it active.
    public func stopMonitoringArrival() {
        guard let station = monitoredStation else { return }
        if let region = manager.monitoredRegions.first(where: { $0.identifier == station.chargePointIdentifier }) {
            manager.stopMonitoring(for: region)
        }
        monitoredStation = nil
    }

    /// Call once the app-wide arrival banner has been shown/dismissed so it
    /// doesn't reappear (e.g. on the next `MainTabView` re-render).
    public func dismissArrival() {
        arrivedStation = nil
    }

    /// Best-effort local notification for the case where arrival is
    /// detected while the app is backgrounded/terminated -- skipped
    /// entirely if notification authorization was never granted (this
    /// method never itself prompts; `PushManager.requestAuthorizationAndRegister()`
    /// already owns that one-shot prompt, see `App/StevarisApp.swift`).
    private nonisolated static func postArrivalNotification(for station: Station) {
        Task {
            let center = UNUserNotificationCenter.current()
            let settings = await center.notificationSettings()
            guard settings.authorizationStatus == .authorized else { return }

            let content = UNMutableNotificationContent()
            content.title = "You've arrived"
            content.body = "\(station.siteName ?? station.chargePointIdentifier) is right here -- tap to see photos, amenities & access notes."
            content.sound = .default
            content.userInfo = ["chargePointIdentifier": station.chargePointIdentifier]

            let request = UNNotificationRequest(
                identifier: "arrival-\(station.chargePointIdentifier)",
                content: content,
                trigger: nil
            )
            try? await center.add(request)
        }
    }
}

// `CLLocationManagerDelegate`'s requirements are themselves nonisolated
// (CoreLocation calls them from its own internal queue, not necessarily the
// main actor), but `LocationManager` itself is `@MainActor` for its
// `@Published` state -- conforming to a nonisolated protocol from a
// MainActor type is exactly the "crosses into main actor-isolated code"
// hazard Swift 6 flags. Fix: keep the delegate methods themselves
// `nonisolated` and hop to the main actor explicitly for anything that
// touches `@Published` state, rather than isolating the conformance itself.
extension LocationManager: CLLocationManagerDelegate {
    nonisolated public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            self.authorizationStatus = status
            if status == .authorizedWhenInUse || status == .authorizedAlways {
                self.startUpdating()
            }
        }
    }

    nonisolated public func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let coordinate = locations.last?.coordinate
        Task { @MainActor in
            self.currentCoordinate = coordinate
        }
    }

    nonisolated public func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Best-effort: the map falls back to a default region (see
        // Features/Discovery) rather than blocking the UI on this.
    }

    nonisolated public func locationManager(_ manager: CLLocationManager, didEnterRegion region: CLRegion) {
        Task { @MainActor in
            guard let station = self.monitoredStation, station.chargePointIdentifier == region.identifier else { return }
            self.arrivedStation = station
            self.stopMonitoringArrival()
            HapticManager.shared.impact()
            Self.postArrivalNotification(for: station)
        }
    }

    nonisolated public func locationManager(_ manager: CLLocationManager, monitoringDidFailFor region: CLRegion?, withError error: Error) {
        // Best-effort, same convention as didFailWithError above -- Arrival
        // Mode simply never auto-triggers for this station; the driver can
        // still reach it manually from StationDetailView at any time.
    }
}
