import XCTest
@testable import Stevaris

/// Covers `LocationManager.effectiveRadiusMeters`, the one piece of the
/// Arrival Mode geofencing (geolocation-mapping plan §3 Phase 5) that's
/// pure/`nonisolated` and so testable without a real `CLLocationManager` --
/// the region-monitoring/delegate side needs an actual device or a
/// CoreLocation double this test target doesn't have.
final class LocationManagerTests: XCTestCase {
    private func station(geofenceRadiusM: Int? = nil, siteGeofenceRadiusM: Int? = nil) -> Station {
        let site: StationSite? = siteGeofenceRadiusM.map {
            StationSite(id: "site-1", externalSiteId: nil, name: "Test Site", geofenceRadiusM: $0)
        }
        return Station(
            chargePointIdentifier: "STV_CP1P", siteName: nil, address: nil,
            latitude: 53.35, longitude: -6.26, locationType: nil, maxPowerKw: nil,
            connectors: [], liveStatus: "available", liveStatusAt: nil,
            distanceKm: nil, tariff: nil,
            geofenceRadiusM: geofenceRadiusM, site: site
        )
    }

    func testEffectiveRadiusUsesTopLevelGeofenceRadiusWhenPresent() {
        let radius = LocationManager.effectiveRadiusMeters(for: station(geofenceRadiusM: 200))
        XCTAssertEqual(radius, 200)
    }

    func testEffectiveRadiusFallsBackToNestedSiteWhenTopLevelIsMissing() {
        // Only possible for an older/cached response missing the top-level
        // key -- `_station()` always populates it on a real response.
        let radius = LocationManager.effectiveRadiusMeters(for: station(siteGeofenceRadiusM: 250))
        XCTAssertEqual(radius, 250)
    }

    func testEffectiveRadiusFallsBackToPlatformDefaultWhenBothAreMissing() {
        let radius = LocationManager.effectiveRadiusMeters(for: station())
        XCTAssertEqual(radius, 150)
    }

    func testEffectiveRadiusIsClampedToTheMinimumFloor() {
        // A backend value smaller than the GPS-noise floor should never be
        // trusted verbatim -- would produce spurious enter/exit events.
        let radius = LocationManager.effectiveRadiusMeters(for: station(geofenceRadiusM: 10))
        XCTAssertEqual(radius, 50)
    }
}
