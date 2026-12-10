import Foundation

/// Client-side mirror of `app/domain/charger_identity.py`'s format check
/// (`^[A-Z][A-Z0-9]*_.+[PFC]$`, e.g. `STV_761206344P`) plus best-effort
/// extraction from a scanned QR payload.
///
/// This is format-only, defense-in-depth validation for a fast "that doesn't
/// look right" message before ever calling the API -- `GET /v1/stations/{cp}`
/// (the backend, via `payment.charger_catalog`) remains the single source of
/// truth for whether an identity actually exists.
public enum ChargerIdentity {
    private static let pattern = try! NSRegularExpression(pattern: "^[A-Z][A-Z0-9]*_.+[PFC]$")

    public static func looksValid(_ value: String) -> Bool {
        guard !value.isEmpty else { return false }
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        return pattern.firstMatch(in: value, range: range) != nil
    }

    /// Extracts a `(chargePointIdentifier, connectorId)` pair from a scanned
    /// QR payload. Supports two shapes:
    ///   - a bare identifier, e.g. `"STV_761206344P"`
    ///   - a URL whose path ends in `.../<identifier>` or
    ///     `.../<identifier>/<connectorId>` (the ad-hoc QR web-checkout
    ///     handoff shape, see Stevaris.entitlements' associated-domains note)
    /// Returns `nil` if no path component looks like a valid identifier.
    public static func parse(scannedValue: String) -> (chargePointIdentifier: String, connectorId: Int?)? {
        let candidate: [String]
        if let url = URL(string: scannedValue), url.scheme != nil, !url.pathComponents.isEmpty {
            candidate = url.pathComponents.filter { $0 != "/" }
        } else {
            candidate = [scannedValue]
        }

        for (index, component) in candidate.enumerated() where looksValid(component) {
            let next = candidate.index(after: index)
            let connectorId = candidate.indices.contains(next) ? Int(candidate[next]) : nil
            return (component, connectorId)
        }
        return nil
    }

    /// The last letter of a payment identity: F fleet, P public, C commercial.
    /// Display only. Visibility and price still come from the server.
    public enum UnitKind: String, Sendable {
        case fleet = "F"
        case publicUnit = "P"
        case commercial = "C"

        public var title: String {
            switch self {
            case .fleet: return "Fleet"
            case .publicUnit: return "Public"
            case .commercial: return "Commercial"
            }
        }

        public static func from(identifier: String) -> UnitKind? {
            guard looksValid(identifier), let suffix = identifier.last else { return nil }
            return UnitKind(rawValue: String(suffix))
        }

        /// Prefer the server classification. A fleet charger that kept its
        /// native id (no `F` suffix) still badges as F.
        public static func from(identifier: String, deploymentType: String?) -> UnitKind? {
            switch deploymentType?.lowercased() {
            case "fleet": return .fleet
            case "public": return .publicUnit
            case "commercial": return .commercial
            default: return from(identifier: identifier)
            }
        }
    }
}
