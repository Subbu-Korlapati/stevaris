// Hand-authored response DTOs.
//
// Unlike GeneratedAPIModels.swift, these mirror endpoints whose FastAPI
// routes return a plain `dict` with NO `response_model=...`, so they don't
// appear (or appear only as `{}`) in docs/openapi.json -- there is nothing
// for the generator to read. Each type below points at the exact backend
// source that defines its real shape; if that source changes, this file
// must be updated by hand (and, ideally, promoted to a typed
// `response_model` on the route so `generate_openapi_models.py` takes over).
//
// Every struct below is deliberately tolerant of EXTRA fields the backend
// may also return (Swift's Codable only decodes keys it knows about) --
// this app must not break just because a route started returning one more
// internal-only field (e.g. `GET /v1/sessions/{id}` returns the raw
// `payment_intents` row, which has several fields no client needs).
//
// Every type below is explicitly `nonisolated` -- these are plain,
// Sendable, off-main-actor data transfer objects decoded by
// `APIClient.request<Response: Decodable>` (Core/Networking/APIClient.swift)
// and passed through `Page<Item: Codable & Sendable>`. Recent Xcode/Swift
// toolchains (SE-0466 "default actor isolation") can default a whole
// target's types to `@MainActor` unless overridden, and an isolated
// conformance to `Decodable` can never satisfy a `Sendable`-constrained
// generic parameter (SE-0470) -- surfacing as "main actor-isolated
// conformance of 'X' to 'Decodable' cannot satisfy conformance requirement
// for a 'Sendable' type parameter" at every `PaymentAPI.swift` call site.
// `nonisolated` here makes that correct regardless of the project's
// SWIFT_DEFAULT_ACTOR_ISOLATION build setting.
import Foundation

// MARK: - Pagination envelope
// app/api/pagination.py: page_response() -> {"items": [...], "next_cursor": str|null}
nonisolated public struct Page<Item: Codable & Sendable>: Codable, Sendable {
    public let items: [Item]
    public let nextCursor: String?

    enum CodingKeys: String, CodingKey {
        case items
        case nextCursor = "next_cursor"
    }
}

// MARK: - Discovery (app/api/routes_discovery.py::_station / station_detail)
nonisolated public struct StationConnector: Codable, Sendable, Equatable {
    public let connectorId: Int?
    public let type: String?
    public let maxPowerKw: Double?
    /// Per-connector live OCPP status (payment.connector_status, migration
    /// 0029) -- distinct from `Station.liveStatus`, which is charge-point-
    /// level and thus imprecise on a multi-connector charger (one busy
    /// connector shouldn't block the others). The backend always emits
    /// this key (defaulting to `"unknown"` itself when never reported --
    /// see `routes_discovery.py::_with_connector_status`), but decoding
    /// defaults it too so an older CACHED response (from before this field
    /// existed) still decodes rather than failing outright.
    public let status: String
    public let statusAt: String?

    enum CodingKeys: String, CodingKey {
        case connectorId = "connector_id"
        case type
        case maxPowerKw = "max_power_kw"
        case status
        case statusAt = "status_at"
    }

    public init(connectorId: Int?, type: String?, maxPowerKw: Double?,
               status: String = "unknown", statusAt: String? = nil) {
        self.connectorId = connectorId
        self.type = type
        self.maxPowerKw = maxPowerKw
        self.status = status
        self.statusAt = statusAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        connectorId = try container.decodeIfPresent(Int.self, forKey: .connectorId)
        type = try container.decodeIfPresent(String.self, forKey: .type)
        maxPowerKw = try container.decodeIfPresent(Double.self, forKey: .maxPowerKw)
        status = try container.decodeIfPresent(String.self, forKey: .status) ?? "unknown"
        statusAt = try container.decodeIfPresent(String.self, forKey: .statusAt)
    }
}

nonisolated public struct TariffSummary: Codable, Sendable, Equatable {
    public let currency: String
    public let pricePerKwh: Double
    public let sessionFeeCents: Int

    enum CodingKeys: String, CodingKey {
        case currency
        case pricePerKwh = "price_per_kwh"
        case sessionFeeCents = "session_fee_cents"
    }
}

/// `payment.sites` row nested onto a station (geolocation-mapping plan §3
/// Phase 2/5, `app/api/routes_discovery.py::_station`) -- additive: absent
/// (`nil`) only for a catalog row that predates the `site_pk` backfill
/// (migration 0017), which shouldn't happen post-migration but is never
/// worth a decode failure over. `geofenceRadiusM` here is the same
/// effective value as `Station.geofenceRadiusM` (duplicated by the backend
/// so a nested-site consumer never has to reach back up to the parent).
nonisolated public struct StationSite: Codable, Sendable, Equatable {
    public let id: String?
    public let externalSiteId: String?
    public let name: String?
    public let photoUrls: [String]
    public let amenities: [String]
    public let openingHours: OpeningHours?
    public let accessNotes: String?
    /// Aggregate across every charger at this site -- `nil` when the site
    /// has no member chargers with live availability data yet, distinct
    /// from `0` ("all occupied/unavailable right now").
    public let connectorsAvailable: Int?
    public let connectorsTotal: Int?
    public let geofenceRadiusM: Int

    enum CodingKeys: String, CodingKey {
        case id
        case externalSiteId = "external_site_id"
        case name
        case photoUrls = "photo_urls"
        case amenities
        case openingHours = "opening_hours"
        case accessNotes = "access_notes"
        case connectorsAvailable = "connectors_available"
        case connectorsTotal = "connectors_total"
        case geofenceRadiusM = "geofence_radius_m"
    }

    public init(
        id: String?, externalSiteId: String?, name: String?,
        photoUrls: [String] = [], amenities: [String] = [], openingHours: OpeningHours? = nil,
        accessNotes: String? = nil, connectorsAvailable: Int? = nil, connectorsTotal: Int? = nil,
        geofenceRadiusM: Int
    ) {
        self.id = id
        self.externalSiteId = externalSiteId
        self.name = name
        self.photoUrls = photoUrls
        self.amenities = amenities
        self.openingHours = openingHours
        self.accessNotes = accessNotes
        self.connectorsAvailable = connectorsAvailable
        self.connectorsTotal = connectorsTotal
        self.geofenceRadiusM = geofenceRadiusM
    }
}

/// `GET /v1/stations` list item / `GET /v1/stations/{cp}` base shape.
nonisolated public struct Station: Codable, Sendable, Identifiable, Equatable {
    public let chargePointIdentifier: String
    /// `fleet` | `public` | `commercial`. Nil on older responses.
    public let deploymentType: String?
    /// On-site sticker, such as Bay 1 or P1. The place name stays in `siteName`.
    public let stallLabel: String?
    public let siteName: String?
    public let address: String?
    public let latitude: Double?
    public let longitude: Double?
    public let locationType: String?
    public let maxPowerKw: Double?
    public let connectors: [StationConnector]
    public let liveStatus: String
    public let liveStatusAt: String?
    public let distanceKm: Double?
    /// Only present on `GET /v1/stations/{cp}` (station_detail adds this key
    /// after building the base `_station()` dict) -- absent (nil) on list rows.
    public let tariff: TariffSummary?
    // Station richness (migration 0014, backend app/api/routes_discovery.py
    // `_station()`) -- operator-managed photos/amenities/hours/access notes
    // for Arrival Mode (Features/Discovery/ArrivalModeView.swift), plus the
    // system-computed Confidence Score. All optional: empty/nil is a normal
    // "not entered yet" state, never an error.
    public let photoUrls: [String]
    public let amenities: [String]
    public let openingHours: OpeningHours?
    public let accessNotes: String?
    public let confidenceScore: Double?
    public let confidenceSampleSize: Int?
    /// Geolocation-mapping plan §3 Phase 5: the mobile Arrival Mode geofence
    /// radius (meters) for `Core/Location/LocationManager.swift`'s
    /// `CLCircularRegion` monitoring -- always populated by the backend
    /// (falls back to the platform default), so this is only `nil` for a
    /// cached/older response captured before this field existed.
    public let geofenceRadiusM: Int?
    /// Geolocation-mapping plan §3 Phase 2: the physical location this
    /// charger belongs to, when the catalog row has one (see `StationSite`).
    public let site: StationSite?

    // Connectivity (backend migration 0038) -- whether the charger is on the
    // network at all, which `liveStatus` alone could never express: OCPP has
    // no disconnect message, so a charger's last StatusNotification is served
    // indefinitely after it drops off. `STV_761206344P` was published as
    // "Available" for ~24h that way. `liveStatus` above now already reads
    // "Offline" in that case; these are the explicit, additive signals.
    //
    // Optional so an older cached response (or a pre-0038 backend) still
    // decodes -- `nil` means "not reported", handled permissively by
    // `StationAvailability(liveStatus:isOnline:)`.
    public let isOnline: Bool?
    /// `nil` = the connectivity feed has never observed this charger (a
    /// normal state, not an error); otherwise "online"/"offline".
    public let connectivityStatus: String?
    /// Last moment the platform could confirm this charger was alive.
    public let lastSeenAt: String?
    /// The backend's single verdict on "can a session start here right now"
    /// (reachable AND not already occupied/faulted). Prefer this over
    /// re-deriving the status vocabulary client-side -- that duplication is
    /// how the app's gating drifted out of sync with the backend's before.
    public let operational: Bool?
    /// The raw OCPP status underneath an "Offline" `liveStatus`, for
    /// diagnostics/support surfaces only -- never for driver-facing gating.
    public let rawLiveStatus: String?

    public var id: String { chargePointIdentifier }

    /// Resolved driver-facing availability, connectivity included.
    public var availability: StationAvailability {
        StationAvailability(liveStatus: liveStatus, isOnline: isOnline)
    }

    /// Sticker name for this charger (Bay 1, P1). Empty when the charger has
    /// no stall name, so the site title is not reused as a stall.
    public var displayStallName: String? {
        let trimmed = stallLabel?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    enum CodingKeys: String, CodingKey {
        case chargePointIdentifier = "charge_point_identifier"
        case deploymentType = "deployment_type"
        case stallLabel = "stall_label"
        case siteName = "site_name"
        case address, latitude, longitude
        case locationType = "location_type"
        case maxPowerKw = "max_power_kw"
        case connectors
        case liveStatus = "live_status"
        case liveStatusAt = "live_status_at"
        case distanceKm = "distance_km"
        case tariff
        case photoUrls = "photo_urls"
        case amenities
        case openingHours = "opening_hours"
        case accessNotes = "access_notes"
        case confidenceScore = "confidence_score"
        case confidenceSampleSize = "confidence_sample_size"
        case geofenceRadiusM = "geofence_radius_m"
        case site
        case isOnline = "is_online"
        case connectivityStatus = "connectivity_status"
        case lastSeenAt = "last_seen_at"
        case operational
        case rawLiveStatus = "raw_live_status"
    }

    public init(
        chargePointIdentifier: String, siteName: String?, address: String?,
        latitude: Double?, longitude: Double?, locationType: String?, maxPowerKw: Double?,
        connectors: [StationConnector], liveStatus: String, liveStatusAt: String?,
        distanceKm: Double?, tariff: TariffSummary?,
        photoUrls: [String] = [], amenities: [String] = [], openingHours: OpeningHours? = nil,
        accessNotes: String? = nil, confidenceScore: Double? = nil, confidenceSampleSize: Int? = nil,
        geofenceRadiusM: Int? = nil, site: StationSite? = nil,
        isOnline: Bool? = nil, connectivityStatus: String? = nil, lastSeenAt: String? = nil,
        operational: Bool? = nil, rawLiveStatus: String? = nil,
        deploymentType: String? = nil, stallLabel: String? = nil
    ) {
        self.chargePointIdentifier = chargePointIdentifier
        self.deploymentType = deploymentType
        self.stallLabel = stallLabel
        self.siteName = siteName
        self.address = address
        self.latitude = latitude
        self.longitude = longitude
        self.locationType = locationType
        self.maxPowerKw = maxPowerKw
        self.connectors = connectors
        self.liveStatus = liveStatus
        self.liveStatusAt = liveStatusAt
        self.distanceKm = distanceKm
        self.tariff = tariff
        self.photoUrls = photoUrls
        self.amenities = amenities
        self.openingHours = openingHours
        self.accessNotes = accessNotes
        self.confidenceScore = confidenceScore
        self.confidenceSampleSize = confidenceSampleSize
        self.geofenceRadiusM = geofenceRadiusM
        self.site = site
        self.isOnline = isOnline
        self.connectivityStatus = connectivityStatus
        self.lastSeenAt = lastSeenAt
        self.operational = operational
        self.rawLiveStatus = rawLiveStatus
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        chargePointIdentifier = try c.decode(String.self, forKey: .chargePointIdentifier)
        deploymentType = try c.decodeIfPresent(String.self, forKey: .deploymentType)
        stallLabel = try c.decodeIfPresent(String.self, forKey: .stallLabel)
        siteName = try c.decodeIfPresent(String.self, forKey: .siteName)
        address = try c.decodeIfPresent(String.self, forKey: .address)
        latitude = try c.decodeIfPresent(Double.self, forKey: .latitude)
        longitude = try c.decodeIfPresent(Double.self, forKey: .longitude)
        locationType = try c.decodeIfPresent(String.self, forKey: .locationType)
        maxPowerKw = try c.decodeIfPresent(Double.self, forKey: .maxPowerKw)
        connectors = try c.decodeIfPresent([StationConnector].self, forKey: .connectors) ?? []
        liveStatus = try c.decode(String.self, forKey: .liveStatus)
        liveStatusAt = try c.decodeIfPresent(String.self, forKey: .liveStatusAt)
        distanceKm = try c.decodeIfPresent(Double.self, forKey: .distanceKm)
        tariff = try c.decodeIfPresent(TariffSummary.self, forKey: .tariff)
        photoUrls = try c.decodeIfPresent([String].self, forKey: .photoUrls) ?? []
        amenities = try c.decodeIfPresent([String].self, forKey: .amenities) ?? []
        openingHours = try c.decodeIfPresent(OpeningHours.self, forKey: .openingHours)
        accessNotes = try c.decodeIfPresent(String.self, forKey: .accessNotes)
        confidenceScore = try c.decodeIfPresent(Double.self, forKey: .confidenceScore)
        confidenceSampleSize = try c.decodeIfPresent(Int.self, forKey: .confidenceSampleSize)
        geofenceRadiusM = try c.decodeIfPresent(Int.self, forKey: .geofenceRadiusM)
        site = try c.decodeIfPresent(StationSite.self, forKey: .site)
        isOnline = try c.decodeIfPresent(Bool.self, forKey: .isOnline)
        connectivityStatus = try c.decodeIfPresent(String.self, forKey: .connectivityStatus)
        lastSeenAt = try c.decodeIfPresent(String.self, forKey: .lastSeenAt)
        operational = try c.decodeIfPresent(Bool.self, forKey: .operational)
        rawLiveStatus = try c.decodeIfPresent(String.self, forKey: .rawLiveStatus)
    }
}

/// `payment.charger_catalog.opening_hours` (app/api/schemas.py::OpeningHours) --
/// either `{"is_24_7": true}` or `{"is_24_7": false, "hours": {"mon": "08:00-22:00", ...}}`.
/// `hours` keys are lowercase 3-letter day codes (mon..sun); absent/nil means
/// "unknown/not entered yet", distinct from is24x7 == false with no hours.
nonisolated public struct OpeningHours: Codable, Sendable, Equatable {
    public let is24x7: Bool
    public let hours: [String: String]?

    enum CodingKeys: String, CodingKey {
        case is24x7 = "is_24_7"
        case hours
    }

    public init(is24x7: Bool, hours: [String: String]? = nil) {
        self.is24x7 = is24x7
        self.hours = hours
    }

    /// Days in display order, paired with their hours string -- for
    /// rendering a stable weekly schedule (Dictionary has no guaranteed
    /// iteration order).
    public static let dayOrder = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]
    public static let dayLabels: [String: String] = [
        "mon": "Monday", "tue": "Tuesday", "wed": "Wednesday", "thu": "Thursday",
        "fri": "Friday", "sat": "Saturday", "sun": "Sunday",
    ]

    public var orderedHours: [(day: String, label: String, value: String)] {
        guard let hours else { return [] }
        return Self.dayOrder.compactMap { day in
            guard let value = hours[day] else { return nil }
            return (day: day, label: Self.dayLabels[day] ?? day.capitalized, value: value)
        }
    }
}

// MARK: - Pricing (app/services/pricing_service.py::get_estimate)
nonisolated public struct EstimateResponse: Codable, Sendable, Equatable {
    public let chargePointIdentifier: String
    public let connectorId: Int?
    public let currency: String
    public let tariffCode: String
    public let pricePerKwhE4: Int
    public let pricePerKwhDisplay: String
    public let sessionFeeCents: Int
    public let touMultiplierBp: Int
    public let isPeak: Bool
    public let vatRateBp: Int
    public let estimatedKwh: Double
    public let estimatedEnergyCents: Int
    public let recommendedHoldCents: Int
    public let recommendedHoldDisplay: String
    /// Only present on `GET /v1/adhoc/{cp}/{connector}` (adhoc_quote adds
    /// this after calling the same get_estimate()) -- nil for `POST /v1/estimate`.
    public let adhoc: Bool?

    enum CodingKeys: String, CodingKey {
        case chargePointIdentifier = "charge_point_identifier"
        case connectorId = "connector_id"
        case currency
        case tariffCode = "tariff_code"
        case pricePerKwhE4 = "price_per_kwh_e4"
        case pricePerKwhDisplay = "price_per_kwh_display"
        case sessionFeeCents = "session_fee_cents"
        case touMultiplierBp = "tou_multiplier_bp"
        case isPeak = "is_peak"
        case vatRateBp = "vat_rate_bp"
        case estimatedKwh = "estimated_kwh"
        case estimatedEnergyCents = "estimated_energy_cents"
        case recommendedHoldCents = "recommended_hold_cents"
        case recommendedHoldDisplay = "recommended_hold_display"
        case adhoc
    }
}

// MARK: - Session status (app/api/routes_payments.py::get_session)
// Returns the raw `payment.payment_intents` row -- intentionally decoded
// permissively (many DB-only columns, e.g. `psp_provider_id`, are ignored).
nonisolated public struct SessionStatus: Codable, Sendable, Identifiable, Equatable {
    public let id: String
    public let status: String
    public let chargePointIdentifier: String?
    public let connectorId: Int?
    public let amountAuthorized: Int?
    public let amountCaptured: Int?
    public let currency: String?
    public let idTag: String?
    public let correlationId: String?
    public let transactionId: Int?
    public let createdAt: String?
    public let authorizedAt: String?
    public let capturedAt: String?
    public let expiresAt: String?

    enum CodingKeys: String, CodingKey {
        case id, status
        case chargePointIdentifier = "charge_point_identifier"
        case connectorId = "connector_id"
        case amountAuthorized = "amount_authorized"
        case amountCaptured = "amount_captured"
        case currency
        case idTag = "id_tag"
        case correlationId = "correlation_id"
        case transactionId = "transaction_id"
        case createdAt = "created_at"
        case authorizedAt = "authorized_at"
        case capturedAt = "captured_at"
        case expiresAt = "expires_at"
    }
}

/// `GET /v1/sessions/active` (app/api/routes_payments.py::get_active_session)
/// -- "does the authenticated customer own a non-terminal session right
/// now, regardless of which device/login started it". `session` reuses
/// the exact same shape as `SessionStatus` (the backend returns the same
/// raw payment_intents row either way) so `AuthManager.reconcileActiveSession`
/// can feed it straight into `ActiveSessionStore` without a second decode.
nonisolated public struct ActiveSessionResponse: Codable, Sendable, Equatable {
    public let active: Bool
    public let session: SessionStatus?
}

/// `POST /v1/sessions/{intent_id}/stop` (app/api/routes_sessions.py::stop_session)
nonisolated public struct StopSessionResponse: Codable, Sendable, Equatable {
    public let accepted: Bool
    public let intentId: String?
    public let transactionId: Int?
    public let correlationId: String?
    public let status: String?
    public let message: String?

    enum CodingKeys: String, CodingKey {
        case accepted
        case intentId = "intent_id"
        case transactionId = "transaction_id"
        case correlationId = "correlation_id"
        case status, message
    }
}

/// `GET /v1/adhoc/sessions/{intent_id}` (app/api/routes_payments.py::adhoc_session_status)
/// -- the un-authenticated, display-safe twin of `SessionStatus` used by the
/// guest/QR checkout flow.
nonisolated public struct AdhocSessionStatus: Codable, Sendable, Equatable {
    public let intentId: String
    public let status: String
    public let requiresAction: Bool
    public let chargePointIdentifier: String?
    public let connectorId: Int?
    public let transactionId: Int?
    public let amountAuthorized: Int?
    public let amountCaptured: Int?
    public let currency: String?
    public let receiptUrl: String?

    enum CodingKeys: String, CodingKey {
        case intentId = "intent_id"
        case status
        case requiresAction = "requires_action"
        case chargePointIdentifier = "charge_point_identifier"
        case connectorId = "connector_id"
        case transactionId = "transaction_id"
        case amountAuthorized = "amount_authorized"
        case amountCaptured = "amount_captured"
        case currency
        case receiptUrl = "receipt_url"
    }
}

// MARK: - History (app/api/routes_history.py::_charging_item / _payment_item)
// MARK: - Session Proof (app/api/routes_sessions.py::session_proof /
// app/services/session_proof_service.py) -- a curated, consumer-safe
// timeline for one session, never the raw payment_audit_log. Every field
// here is already display-safe by construction on the backend: no raw
// `metadata`/`actor` columns ever reach this shape.
nonisolated public struct SessionProofEntry: Codable, Sendable, Identifiable, Equatable {
    public let action: String
    public let label: String
    public let description: String
    public let amount: Int?
    public let previousStatus: String?
    public let newStatus: String?
    public let occurredAt: String?

    public var id: String { "\(action)-\(occurredAt ?? "")" }

    enum CodingKeys: String, CodingKey {
        case action, label, description, amount
        case previousStatus = "previous_status"
        case newStatus = "new_status"
        case occurredAt = "occurred_at"
    }
}

/// `GET /v1/sessions/{id}/proof`.
nonisolated public struct SessionProof: Codable, Sendable, Equatable {
    public let paymentIntentId: String
    public let chargePointIdentifier: String?
    public let connectorId: Int?
    public let currency: String?
    public let status: String
    public let amountAuthorized: Int?
    public let amountCaptured: Int?
    public let timeline: [SessionProofEntry]

    enum CodingKeys: String, CodingKey {
        case paymentIntentId = "payment_intent_id"
        case chargePointIdentifier = "charge_point_identifier"
        case connectorId = "connector_id"
        case currency, status
        case amountAuthorized = "amount_authorized"
        case amountCaptured = "amount_captured"
        case timeline
    }
}

nonisolated public struct ChargingHistoryItem: Codable, Sendable, Identifiable, Equatable {
    public let paymentIntentId: String
    public let transactionId: Int?
    public let chargePointIdentifier: String?
    public let connectorId: Int?
    public let status: String
    public let amountCaptured: Int?
    public let currency: String?
    public let startedAt: String?
    public let capturedAt: String?

    public var id: String { paymentIntentId }

    enum CodingKeys: String, CodingKey {
        case paymentIntentId = "payment_intent_id"
        case transactionId = "transaction_id"
        case chargePointIdentifier = "charge_point_identifier"
        case connectorId = "connector_id"
        case status
        case amountCaptured = "amount_captured"
        case currency
        case startedAt = "started_at"
        case capturedAt = "captured_at"
    }
}

nonisolated public struct PaymentHistoryItem: Codable, Sendable, Identifiable, Equatable {
    public let paymentIntentId: String
    public let status: String
    public let amountAuthorized: Int?
    public let amountCaptured: Int?
    public let currency: String?
    public let chargePointIdentifier: String?
    public let createdAt: String?
    public let capturedAt: String?

    public var id: String { paymentIntentId }

    enum CodingKeys: String, CodingKey {
        case paymentIntentId = "payment_intent_id"
        case status
        case amountAuthorized = "amount_authorized"
        case amountCaptured = "amount_captured"
        case currency
        case chargePointIdentifier = "charge_point_identifier"
        case createdAt = "created_at"
        case capturedAt = "captured_at"
    }
}

// MARK: - Invoices (app/repositories/misc.py rows, surfaced verbatim by
// app/api/routes_payments.py::list_invoices / get_invoice)
/// `GET /v1/invoices`, `/{id}` -- a raw `payment.invoices` row (see
/// migrations/0001_payment_schema.sql), not a re-shaped DTO, so the field
/// names below intentionally mirror the table's columns exactly
/// (`amount_gross`/`amount_net`/`amount_tax`, not a single "amount").
nonisolated public struct Invoice: Codable, Sendable, Identifiable, Equatable {
    public let id: String
    public let paymentIntentId: String?
    public let invoiceNumber: String?
    public let currency: String?
    public let amountNet: Int?
    public let amountTax: Int?
    public let amountGross: Int?
    public let taxCountry: String?
    public let taxRateBp: Int?
    public let status: String?
    public let invoicePdfUrl: String?
    public let hostedInvoiceUrl: String?
    public let issuedAt: String?
    public let createdAt: String?
    /// Energy actually delivered/billed for this session (kWh) -- see
    /// migration 0039 + settlement_service.finalize's `total_kwh`. `nil` for
    /// any invoice created before that migration shipped, never a live
    /// estimate.
    public let energyKwh: Double?

    enum CodingKeys: String, CodingKey {
        case id
        case paymentIntentId = "payment_intent_id"
        case invoiceNumber = "invoice_number"
        case currency
        case amountNet = "amount_net"
        case amountTax = "amount_tax"
        case amountGross = "amount_gross"
        case taxCountry = "tax_country"
        case taxRateBp = "tax_rate_bp"
        case status
        case invoicePdfUrl = "invoice_pdf_url"
        case hostedInvoiceUrl = "hosted_invoice_url"
        case issuedAt = "issued_at"
        case createdAt = "created_at"
        case energyKwh = "energy_kwh"
    }
}

// MARK: - Payment methods (app/services/payment_methods_service.py::_public)
nonisolated public struct PaymentMethodDTO: Codable, Sendable, Identifiable, Equatable {
    public let id: String
    public let paymentMethodId: String?
    public let brand: String?
    public let last4: String?
    public let expMonth: Int?
    public let expYear: Int?
    public let isDefault: Bool

    enum CodingKeys: String, CodingKey {
        case id
        case paymentMethodId = "payment_method_id"
        case brand, last4
        case expMonth = "exp_month"
        case expYear = "exp_year"
        case isDefault = "is_default"
    }
}

/// `GET /v1/methods` (app/api/routes_methods.py::list_payment_methods)
nonisolated public struct PaymentMethodsList: Codable, Sendable, Equatable {
    public let paymentMethods: [PaymentMethodDTO]

    enum CodingKeys: String, CodingKey {
        case paymentMethods = "payment_methods"
    }
}

/// `POST /v1/methods/setup-intent` (app/services/payment_methods_service.py::create_setup_intent)
nonisolated public struct SetupIntentResponse: Codable, Sendable, Equatable {
    public let clientSecret: String
    public let setupIntentId: String
    public let customerId: String

    enum CodingKeys: String, CodingKey {
        case clientSecret = "client_secret"
        case setupIntentId = "setup_intent_id"
        case customerId = "customer_id"
    }
}

// MARK: - Profile (app/api/routes_mobile_profile.py::_shape -- Stevaris-
// exclusive; same shape as the legacy, web-shared app/api/routes_profile.py)
nonisolated public struct ProfileStats: Codable, Sendable, Equatable {
    public let totalSessions: Int
    /// Spend broken down PER CURRENCY, e.g. `{"EUR": 4820, "GBP": 1250}` --
    /// since the global-expansion-pilot phase a customer can genuinely have
    /// captured sessions in more than one currency (home market + travel),
    /// so there is no single meaningful "total spend" number to sum into.
    /// See app/repositories/payment_intents.py::customer_stats.
    public let totalSpendByCurrency: [String: Int]

    enum CodingKeys: String, CodingKey {
        case totalSessions = "total_sessions"
        case totalSpendByCurrency = "total_spend_by_currency"
    }

    /// Stable currency-ascending order for display (e.g. Settings screen).
    public var sortedSpendByCurrency: [(currency: String, minorUnits: Int)] {
        totalSpendByCurrency.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }
}

nonisolated public struct Profile: Codable, Sendable, Equatable {
    public let id: String
    public let email: String?
    public let fullName: String?
    public let phone: String?
    public let marketingOptIn: Bool
    public let customerId: String?
    public let defaultPaymentMethod: PaymentMethodDTO?
    public let stats: ProfileStats

    enum CodingKeys: String, CodingKey {
        case id, email
        case fullName = "full_name"
        case phone
        case marketingOptIn = "marketing_opt_in"
        case customerId = "customer_id"
        case defaultPaymentMethod = "default_payment_method"
        case stats
    }
}

// MARK: - Auth (app/api/routes_mobile_auth.py::_shape / register / me --
// Stevaris-exclusive; same shape as the legacy, web-shared app/api/routes_auth.py)
nonisolated public struct AuthUserSummary: Codable, Sendable, Equatable {
    public let id: String?
    public let email: String?
    public let role: String?

    enum CodingKeys: String, CodingKey {
        case id, email, role
    }
}

/// `POST /v1/mobile/auth/login`, `/register`, `/apple`, `/google`, `/refresh`.
/// Tokens are always issued now (register/apple/google no longer withhold
/// them pending verification, see routes_auth.py::_finish_auth_response) --
/// `verificationRequired` is the signal to gate the main app behind
/// `IdentityVerificationView` until an email/mobile OTP is confirmed.
nonisolated public struct AuthTokenResponse: Codable, Sendable, Equatable {
    public let accessToken: String?
    public let refreshToken: String?
    public let tokenType: String?
    public let expiresIn: Int?
    public let user: AuthUserSummary?
    public let customerId: String?
    public let verificationRequired: Bool?

    enum CodingKeys: String, CodingKey {
        case accessToken = "access_token"
        case refreshToken = "refresh_token"
        case tokenType = "token_type"
        case expiresIn = "expires_in"
        case user
        case customerId = "customer_id"
        case verificationRequired = "verification_required"
    }
}

// MARK: - Identity verification OTP (app/api/routes_mobile_auth.py::otp/*)
/// `POST /v1/mobile/auth/otp/email/send`, `/otp/mobile/send`.
nonisolated public struct OtpSendResponse: Codable, Sendable, Equatable {
    public let status: String
    public let channel: String
    public let destination: String?
}

/// `POST /v1/mobile/auth/otp/email/verify`, `/otp/mobile/verify`.
nonisolated public struct OtpVerifyResponse: Codable, Sendable, Equatable {
    public let status: String
    public let channel: String
    public let customerId: String?

    enum CodingKeys: String, CodingKey {
        case status, channel
        case customerId = "customer_id"
    }
}

/// `GET /v1/mobile/auth/me` (app/api/routes_mobile_auth.py::me)
nonisolated public struct MeResponse: Codable, Sendable, Equatable {
    public let id: String
    public let email: String?
    public let role: String?
    public let isAdmin: Bool
    /// Re-derives whether the mandatory OTP gate still applies -- consulted
    /// by `AuthManager.restoreSession()` so a cold-launch after a
    /// force-quit mid-verification lands back on `IdentityVerificationView`
    /// rather than skipping straight into the main app.
    public let verificationRequired: Bool?

    enum CodingKeys: String, CodingKey {
        case id, email, role
        case isAdmin = "is_admin"
        case verificationRequired = "verification_required"
    }
}

// MARK: - Vehicles (app/api/routes_vehicles.py::_public)
// Optional, skippable profile used only for connector-compatibility /
// cable-reach guidance -- never read by the money or charging path.
nonisolated public struct Vehicle: Codable, Sendable, Identifiable, Equatable {
    public let id: String
    public let nickname: String?
    public let make: String?
    public let model: String?
    public let modelYear: Int?
    public let connectorType: String?
    public let maxAcKw: Double?
    public let chargePortLocation: String?
    public let isDefault: Bool

    enum CodingKeys: String, CodingKey {
        case id, nickname, make, model
        case modelYear = "model_year"
        case connectorType = "connector_type"
        case maxAcKw = "max_ac_kw"
        case chargePortLocation = "charge_port_location"
        case isDefault = "is_default"
    }
}

/// `GET /v1/vehicles` (app/api/routes_vehicles.py::list_vehicles)
nonisolated public struct VehiclesList: Codable, Sendable, Equatable {
    public let vehicles: [Vehicle]
}

// MARK: - Error envelope (app/api/errors.py::_envelope -- every non-2xx
// response from payment-api, no exceptions)
nonisolated public struct APIErrorBody: Codable, Sendable, Equatable {
    public let code: String
    public let message: String
    public let details: JSONValue?
}

nonisolated public struct APIErrorEnvelope: Codable, Sendable, Equatable {
    public let error: APIErrorBody
}
