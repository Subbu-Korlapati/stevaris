import ActivityKit
import Foundation

/// Live Activity shown on the Lock Screen / Dynamic Island while a session
/// is charging (`push-notifications`, plan §6 Phase 2). Shared between the
/// `Stevaris` app target (which starts/ends the Activity, see
/// `Core/Push/PushManager.swift`) and the `StevarisWidgets` extension target
/// (which renders it) -- both list this exact file path in `project.yml`'s
/// `sources`, so there is exactly one copy, not a duplicated/drifting pair.
///
/// `ContentState`'s keys MUST mirror `app/services/push_service.py`'s
/// `_update_live_activity` content-state payloads byte for byte -- the
/// backend pushes updates directly to APNs using this exact shape once the
/// Activity's push token has been registered via
/// `POST /v1/sessions/{id}/live-activity-token`, entirely bypassing the app
/// (which may be backgrounded or not running at all by then). Keep the two
/// in lockstep by hand, same convention as the OpenAPI-less DTOs in
/// `Core/Models/APIModels.swift`.
// `nonisolated` -- `ActivityAttributes` itself requires `Sendable`; see
// APIModels.swift's file header for why every such type must be explicit
// about this rather than relying on a project's default-actor-isolation
// setting.
nonisolated public struct ChargingActivityAttributes: ActivityAttributes {
    nonisolated public struct ContentState: Codable, Hashable, Sendable {
        /// One of "charging" / "paused" / "captured" / "canceled" /
        /// "incomplete" / "start_failed" -- see push_service.py's
        /// `notify_*` functions for the full set this can take.
        public let status: String
        public let energyKwh: Double?
        public let powerKw: Double?
        public let costMinorUnits: Int?
        public let currency: String?

        public enum CodingKeys: String, CodingKey {
            case status
            case energyKwh = "energy_kwh"
            case powerKw = "power_kw"
            case costMinorUnits = "cost_minor_units"
            case currency
        }

        public init(status: String, energyKwh: Double?, powerKw: Double?, costMinorUnits: Int?, currency: String?) {
            self.status = status
            self.energyKwh = energyKwh
            self.powerKw = powerKw
            self.costMinorUnits = costMinorUnits
            self.currency = currency
        }
    }

    /// Fixed for the lifetime of one Activity (unlike `ContentState`, Apple
    /// never lets these change after `Activity.request`). Used by the
    /// widget UI for the "which charger" label; the payment intent id is
    /// not itself displayed. `sessionOpenURL` is what a Lock Screen / Dynamic
    /// Island tap opens (`stevaris://session?...`), so the app lands on this
    /// session instead of whatever screen happened to be underneath.
    public let paymentIntentId: String
    public let chargePointIdentifier: String

    public init(paymentIntentId: String, chargePointIdentifier: String) {
        self.paymentIntentId = paymentIntentId
        self.chargePointIdentifier = chargePointIdentifier
    }

    public var sessionOpenURL: URL? {
        SessionLink.url(intentId: paymentIntentId, chargePointIdentifier: chargePointIdentifier)
    }
}
