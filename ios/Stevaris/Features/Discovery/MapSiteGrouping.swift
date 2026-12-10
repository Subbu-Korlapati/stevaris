import CoreLocation
import Foundation
import MapKit

/// One map pin. Several stalls at the same `payment.sites` row share a pin.
/// Chargers with no site stay as their own pin. Keep the grouping rules in
/// this file so the Android home screen can port them without SwiftUI.
struct MapSitePin: Identifiable, Equatable {
    let id: String
    let title: String
    let latitude: Double
    let longitude: Double
    let stations: [Station]

    var availableCount: Int {
        if let reported = stations.compactMap({ $0.site?.connectorsAvailable }).max() {
            return reported
        }
        return stations.filter { $0.availability == .available }.count
    }

    var stallCount: Int {
        if let reported = stations.compactMap({ $0.site?.connectorsTotal }).max() {
            return reported
        }
        return stations.count
    }

    var nearestDistanceKm: Double? {
        stations.compactMap(\.distanceKm).min()
    }

    /// Place name a driver can read. The raw charger id stays off the map
    /// and the card; it is only a secondary line on the stall list.
    var displayTitle: String {
        let named = stations.compactMap { station -> String? in
            let siteName = station.site?.name ?? station.siteName
            let trimmed = siteName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return trimmed.isEmpty ? nil : trimmed
        }.first
        if let named { return named }
        if let address = stations.compactMap(\.address).first(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
            return address.split(separator: ",").first.map(String.init) ?? address
        }
        return "Charging point"
    }

    /// One charger uses its own status ("Available now", "Offline").
    /// Several chargers at the same place use a count.
    var statusLine: String {
        if stations.count <= 1 {
            return stations.first?.availability.label ?? "Status unknown"
        }
        return "\(freeCount) of \(stations.count) available"
    }

    var pinAvailability: StationAvailability {
        if stations.contains(where: { $0.availability == .available || $0.availability == .preparing }) {
            return .available
        }
        return stations.first?.availability ?? .unknown
    }

    private var freeCount: Int {
        stations.filter { $0.availability == .available || $0.availability == .preparing }.count
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

/// `GET /v1/stations?bbox=min_lat,max_lat,min_lng,max_lng`
struct MapViewport: Equatable {
    var minLat: Double
    var maxLat: Double
    var minLng: Double
    var maxLng: Double

    var query: String {
        "\(minLat),\(maxLat),\(minLng),\(maxLng)"
    }

    /// Collapse tiny pans onto the same request. 0.002° is about 200 m.
    var quantized: MapViewport {
        func q(_ value: Double) -> Double { (value * 500).rounded() / 500 }
        return MapViewport(
            minLat: q(minLat), maxLat: q(maxLat),
            minLng: q(minLng), maxLng: q(maxLng)
        )
    }

    static func around(_ coordinate: CLLocationCoordinate2D, delta: Double = 0.08) -> MapViewport {
        MapViewport(
            minLat: coordinate.latitude - delta,
            maxLat: coordinate.latitude + delta,
            minLng: coordinate.longitude - delta,
            maxLng: coordinate.longitude + delta
        )
    }

    init(region: MKCoordinateRegion) {
        let center = region.center
        let halfLat = region.span.latitudeDelta / 2
        let halfLng = region.span.longitudeDelta / 2
        self.init(
            minLat: center.latitude - halfLat,
            maxLat: center.latitude + halfLat,
            minLng: center.longitude - halfLng,
            maxLng: center.longitude + halfLng
        )
    }

    init(minLat: Double, maxLat: Double, minLng: Double, maxLng: Double) {
        self.minLat = minLat
        self.maxLat = maxLat
        self.minLng = minLng
        self.maxLng = maxLng
    }
}

enum MapSiteGrouping {
    static func pins(from stations: [Station]) -> [MapSitePin] {
        let located = stations.filter { $0.latitude != nil && $0.longitude != nil }
        let grouped = Dictionary(grouping: located, by: groupKey)
        let pins = grouped.compactMap { key, members -> MapSitePin? in
            let latitudes = members.compactMap(\.latitude)
            let longitudes = members.compactMap(\.longitude)
            guard !latitudes.isEmpty, !longitudes.isEmpty else { return nil }
            let title = members.compactMap(placeName).first ?? "Charging point"
            let latitude = latitudes.reduce(0, +) / Double(latitudes.count)
            let longitude = longitudes.reduce(0, +) / Double(longitudes.count)
            return MapSitePin(
                id: key,
                title: title,
                latitude: latitude,
                longitude: longitude,
                stations: members.sorted { lhs, rhs in
                    let left = ChargerIdentity.UnitKind.from(identifier: lhs.chargePointIdentifier)?.rawValue ?? "Z"
                    let right = ChargerIdentity.UnitKind.from(identifier: rhs.chargePointIdentifier)?.rawValue ?? "Z"
                    if left != right { return left < right }
                    return lhs.chargePointIdentifier < rhs.chargePointIdentifier
                }
            )
        }
        return pins.sorted { lhs, rhs in
            switch (lhs.nearestDistanceKm, rhs.nearestDistanceKm) {
            case let (left?, right?):
                return left < right
            case (_?, nil):
                return true
            case (nil, _?):
                return false
            case (nil, nil):
                return lhs.title < rhs.title
            }
        }
    }

    /// Private fleet chargers are prepended to every page and are not part of
    /// the public cursor. Keep the first copy so a later page cannot draw
    /// the same stall twice.
    static func deduped(_ stations: [Station]) -> [Station] {
        var seen = Set<String>()
        var ordered: [Station] = []
        for station in stations where seen.insert(station.chargePointIdentifier).inserted {
            ordered.append(station)
        }
        return ordered
    }

    /// Newest history first. One row per charger, capped, with no extra API call.
    static func recentChargePoints(from items: [ChargingHistoryItem], limit: Int = 3) -> [String] {
        var seen = Set<String>()
        var ordered: [String] = []
        for item in items {
            guard let identifier = item.chargePointIdentifier, seen.insert(identifier).inserted else { continue }
            ordered.append(identifier)
            if ordered.count == limit { break }
        }
        return ordered
    }

    /// Chargers that share a place name and sit on the same spot are one
    /// place, even when some catalog rows were never given a site id.
    /// Nesta Self Storage is that case: two fleet units and one public unit
    /// share the name and coordinates, but only the public unit has site_pk.
    private static func groupKey(_ station: Station) -> String {
        if let name = placeName(station), let lat = station.latitude, let lng = station.longitude {
            let qLat = (lat * 1000).rounded() / 1000
            let qLng = (lng * 1000).rounded() / 1000
            return "place:\(name.lowercased())|\(qLat)|\(qLng)"
        }
        if let siteId = station.site?.id, !siteId.isEmpty {
            return "site:\(siteId)"
        }
        return "charger:\(station.chargePointIdentifier)"
    }

    private static func placeName(_ station: Station) -> String? {
        let raw = station.site?.name ?? station.siteName
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }
}
