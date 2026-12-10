import Foundation

/// Optional, guidance-only connector-compatibility check between a saved
/// `Vehicle` (`app/services/vehicle_service.py`) and a station's connector
/// list (`Station.connectors`, from `payment.charger_catalog`). Never gates
/// charging -- see StationDetailView's use of this, and the plan's
/// `vehicle-profiles` scope ("connector compatibility and cable-reach
/// guidance", not enforcement.)
public enum ConnectorCompatibility {
    /// True when the vehicle's connector type doesn't loosely match ANY of
    /// the station's connectors. Deliberately a case-insensitive substring
    /// match (not `==`) since OCPP connector "type" strings and this app's
    /// `Type1`/`Type2` vocabulary aren't a formally shared enum -- under-
    /// flagging a real mismatch is far cheaper than a false "incompatible"
    /// on a station whose catalog data is just formatted slightly differently.
    public static func isMismatched(vehicleConnectorType: String?, stationConnectorTypes: [String?]) -> Bool {
        guard let vehicleType = vehicleConnectorType, !vehicleType.isEmpty, !stationConnectorTypes.isEmpty else {
            return false
        }
        return !stationConnectorTypes.contains { type in
            guard let type else { return true }
            return type.localizedCaseInsensitiveContains(vehicleType)
        }
    }
}
