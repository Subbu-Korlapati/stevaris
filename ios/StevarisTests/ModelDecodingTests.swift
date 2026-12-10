import XCTest
@testable import Stevaris

/// Decodes fixtures shaped exactly like real payment-api responses (copied
/// from this repo's own test suite / route source, not invented) -- catches
/// drift between `APIModels.swift`'s hand-authored DTOs and the backend
/// before it ever reaches a device.
final class ModelDecodingTests: XCTestCase {
    private let decoder = JSONDecoder()

    func testAuthorizeResponseDecodesRequiresActionShape() throws {
        // Mirrors AuthorizeResponse in app/api/schemas.py with the ad-hoc
        // requires_action branch (see authorization_service.authorize_session).
        let json = """
        {
            "payment_intent_id": "pi-local-1",
            "status": "requires_action",
            "amount_authorized": 750,
            "currency": "EUR",
            "id_tag": null,
            "correlation_id": null,
            "client_secret": "pi_guest_1_secret",
            "charge_point_identifier": "STV_CP1P",
            "connector_id": 1,
            "requires_action": true
        }
        """
        let response = try decoder.decode(AuthorizeResponse.self, from: Data(json.utf8))
        XCTAssertEqual(response.status, "requires_action")
        XCTAssertTrue(response.requiresAction ?? false)
        XCTAssertEqual(response.clientSecret, "pi_guest_1_secret")
        XCTAssertNil(response.idTag)
    }

    func testStationDecodesListShapeWithoutTariff() throws {
        // Mirrors app/api/routes_discovery.py::_station -- `tariff` is only
        // added by station_detail(), so list rows never have that key.
        let json = """
        {
            "charge_point_identifier": "STV_CP1P",
            "site_name": "Dundrum Retail Park",
            "address": "Dundrum, Dublin",
            "latitude": 53.29,
            "longitude": -6.24,
            "location_type": "retail",
            "max_power_kw": 22.0,
            "connectors": [{"connector_id": 1, "type": "Type2", "max_power_kw": 22.0}],
            "live_status": "available",
            "live_status_at": "2026-07-18T10:00:00Z",
            "distance_km": 1.234
        }
        """
        let station = try decoder.decode(Station.self, from: Data(json.utf8))
        XCTAssertEqual(station.id, "STV_CP1P")
        XCTAssertEqual(station.connectors.first?.type, "Type2")
        XCTAssertNil(station.tariff)
        // Real rows always carry these keys (app/api/routes_discovery.py::_station
        // always emits them), but decoding must not choke if an older cached
        // response is missing them -- see testStationDecodesRichnessDefaultsWhenAbsent.
        XCTAssertEqual(station.photoUrls, [])
        XCTAssertEqual(station.amenities, [])
        XCTAssertNil(station.openingHours)
        XCTAssertNil(station.confidenceScore)
        // No `status`/`status_at` key in this fixture (an older cached
        // response, from before migration 0029) -- must default to
        // "unknown" rather than fail to decode. See
        // testStationConnectorDecodesPerConnectorStatus for the populated case.
        XCTAssertEqual(station.connectors.first?.status, "unknown")
        XCTAssertNil(station.connectors.first?.statusAt)
    }

    func testStationConnectorDecodesPerConnectorStatus() throws {
        // Mirrors app/api/routes_discovery.py::_with_connector_status
        // (migration 0029) -- each connector carries its OWN live status,
        // distinct from the station's charge-point-level `live_status`.
        let json = """
        {
            "charge_point_identifier": "STV_CP2P",
            "connectors": [
                {"connector_id": 1, "type": "Type2", "max_power_kw": 22.0,
                 "status": "Charging", "status_at": "2026-07-26T15:00:00Z"},
                {"connector_id": 2, "type": "CCS", "max_power_kw": 50.0,
                 "status": "Available", "status_at": "2026-07-26T15:01:00Z"}
            ],
            "live_status": "Charging"
        }
        """
        let station = try decoder.decode(Station.self, from: Data(json.utf8))
        let connectors = Dictionary(uniqueKeysWithValues: station.connectors.map { ($0.connectorId, $0) })
        XCTAssertEqual(connectors[1]?.status, "Charging")
        XCTAssertEqual(connectors[2]?.status, "Available")
        XCTAssertEqual(connectors[2]?.statusAt, "2026-07-26T15:01:00Z")
    }

    func testActiveSessionResponseDecodesOwnedNonTerminalSession() throws {
        // Mirrors app/api/routes_payments.py::get_active_session -- lets
        // AuthManager.reconcileActiveSession() repopulate ActiveSessionStore
        // from server truth after a fresh login, instead of relying solely
        // on the local, UserDefaults-only pointer that logout wipes.
        let json = """
        {
            "active": true,
            "session": {
                "id": "pi-live-1",
                "status": "active",
                "charge_point_identifier": "STV_CP1P",
                "connector_id": 1,
                "transaction_id": 555
            }
        }
        """
        let response = try decoder.decode(ActiveSessionResponse.self, from: Data(json.utf8))
        XCTAssertTrue(response.active)
        XCTAssertEqual(response.session?.id, "pi-live-1")
        XCTAssertEqual(response.session?.chargePointIdentifier, "STV_CP1P")
        XCTAssertEqual(response.session?.connectorId, 1)
    }

    func testActiveSessionResponseDecodesNoActiveSession() throws {
        let json = """
        {"active": false, "session": null}
        """
        let response = try decoder.decode(ActiveSessionResponse.self, from: Data(json.utf8))
        XCTAssertFalse(response.active)
        XCTAssertNil(response.session)
    }

    func testStationDecodesRichnessFieldsWhenPresent() throws {
        // Mirrors app/api/routes_discovery.py::_station's Arrival Mode fields
        // (migration 0014) once an operator has entered them.
        let json = """
        {
            "charge_point_identifier": "STV_CP1P",
            "connectors": [{"connector_id": 1, "type": "Type2", "max_power_kw": 22.0}],
            "live_status": "available",
            "photo_urls": ["https://cdn.example.com/cp1-bay1.jpg"],
            "amenities": ["restroom", "wifi"],
            "opening_hours": {"is_24_7": false, "hours": {"mon": "08:00-22:00", "sun": "10:00-18:00"}},
            "access_notes": "Bays are behind the store.",
            "confidence_score": 96.5,
            "confidence_sample_size": 42
        }
        """
        let station = try decoder.decode(Station.self, from: Data(json.utf8))
        XCTAssertEqual(station.photoUrls, ["https://cdn.example.com/cp1-bay1.jpg"])
        XCTAssertEqual(station.amenities, ["restroom", "wifi"])
        XCTAssertEqual(station.accessNotes, "Bays are behind the store.")
        XCTAssertEqual(station.confidenceScore, 96.5)
        XCTAssertEqual(station.confidenceSampleSize, 42)
        let hours = try XCTUnwrap(station.openingHours)
        XCTAssertFalse(hours.is24x7)
        XCTAssertEqual(hours.orderedHours.map(\.day), ["mon", "sun"])
        XCTAssertEqual(hours.orderedHours.first?.value, "08:00-22:00")
    }

    func testStationDecodesRichnessDefaultsWhenAbsent() throws {
        // Older/cached responses (or a pre-migration-0014 backend) may omit
        // these keys entirely -- must decode to safe empty/nil, not throw.
        let json = """
        {"charge_point_identifier": "STV_CP1P", "connectors": [], "live_status": "available"}
        """
        let station = try decoder.decode(Station.self, from: Data(json.utf8))
        XCTAssertEqual(station.photoUrls, [])
        XCTAssertEqual(station.amenities, [])
        XCTAssertNil(station.openingHours)
        XCTAssertNil(station.accessNotes)
        XCTAssertNil(station.confidenceScore)
        XCTAssertNil(station.confidenceSampleSize)
        XCTAssertNil(station.geofenceRadiusM)
        XCTAssertNil(station.site)
    }

    func testStationDecodesGeofenceRadiusAndNestedSite() throws {
        // Mirrors app/api/routes_discovery.py::_station's geolocation-mapping
        // plan §3 Phase 2/5 fields -- `geofence_radius_m` is always present on
        // a real response (falls back to the platform default), `site` is
        // additive nesting alongside the existing flat siteName/address/etc.
        let json = """
        {
            "charge_point_identifier": "STV_CP1P",
            "connectors": [],
            "live_status": "available",
            "geofence_radius_m": 150,
            "site": {
                "id": "11111111-1111-1111-1111-111111111111",
                "external_site_id": "site-42",
                "name": "Dundrum Retail Park",
                "photo_urls": ["https://cdn.example.com/site-42.jpg"],
                "amenities": ["wifi"],
                "opening_hours": {"is_24_7": true},
                "access_notes": "Enter via the north gate.",
                "connectors_available": 2,
                "connectors_total": 4,
                "geofence_radius_m": 150
            }
        }
        """
        let station = try decoder.decode(Station.self, from: Data(json.utf8))
        XCTAssertEqual(station.geofenceRadiusM, 150)
        let site = try XCTUnwrap(station.site)
        XCTAssertEqual(site.externalSiteId, "site-42")
        XCTAssertEqual(site.name, "Dundrum Retail Park")
        XCTAssertEqual(site.connectorsAvailable, 2)
        XCTAssertEqual(site.connectorsTotal, 4)
        XCTAssertEqual(site.geofenceRadiusM, 150)
        XCTAssertTrue(site.openingHours?.is24x7 ?? false)
    }

    func testStationDecodesNullSiteForStationsWithoutOne() throws {
        // `_station()` explicitly emits `"site": null` (never omits the key)
        // for a catalog row with no site_pk -- must decode to nil, not throw.
        let json = """
        {
            "charge_point_identifier": "STV_CP1P",
            "connectors": [],
            "live_status": "available",
            "geofence_radius_m": 150,
            "site": null
        }
        """
        let station = try decoder.decode(Station.self, from: Data(json.utf8))
        XCTAssertNil(station.site)
        XCTAssertEqual(station.geofenceRadiusM, 150)
    }

    func testOpeningHoursIs24x7DecodesWithoutHoursKey() throws {
        let json = """
        {"is_24_7": true}
        """
        let hours = try decoder.decode(OpeningHours.self, from: Data(json.utf8))
        XCTAssertTrue(hours.is24x7)
        XCTAssertTrue(hours.orderedHours.isEmpty)
    }

    func testPageEnvelopeDecodesNextCursor() throws {
        // Invoice rows are the raw `payment.invoices` table shape (see
        // migrations/0001_payment_schema.sql) -- amount_net/tax/gross, not a
        // single "amount" key.
        let json = """
        {
            "items": [{
                "id": "inv_1", "payment_intent_id": "pi_1", "invoice_number": "INV-0001",
                "currency": "EUR", "amount_net": 3500, "amount_tax": 320, "amount_gross": 3820,
                "tax_country": "IE", "tax_rate_bp": 900, "status": "finalized"
            }],
            "next_cursor": "b2Zmc2V0OjIw"
        }
        """
        let page = try decoder.decode(Page<Invoice>.self, from: Data(json.utf8))
        XCTAssertEqual(page.items.count, 1)
        XCTAssertEqual(page.nextCursor, "b2Zmc2V0OjIw")
        let invoice = page.items[0]
        XCTAssertEqual(invoice.paymentIntentId, "pi_1")
        XCTAssertEqual(invoice.amountGross, 3820)
        XCTAssertEqual(invoice.amountNet, 3500)
        XCTAssertEqual(invoice.amountTax, 320)
        XCTAssertEqual(invoice.taxRateBp, 900)
    }

    func testAPIErrorEnvelopeDecodesBackendShape() throws {
        // Exact shape of app/api/errors.py::_envelope.
        let json = """
        {"error": {"code": "payment_required", "message": "No valid payment method.", "details": {}}}
        """
        let envelope = try decoder.decode(APIErrorEnvelope.self, from: Data(json.utf8))
        XCTAssertEqual(envelope.error.code, "payment_required")
    }

    func testStationDetailDecodesTariffAndConvertsPriceToMinorUnits() throws {
        // Mirrors app/api/routes_discovery.py::_station's tariff shape
        // (price_per_kwh is already major-unit, e.g. 0.35 EUR -- see
        // StationDetailView.swift's use of Money.minorUnits(fromMajor:)).
        let json = """
        {
            "charge_point_identifier": "STV_CP1P",
            "connectors": [{"connector_id": 1, "type": "Type2", "max_power_kw": 22.0}],
            "live_status": "available",
            "tariff": {"currency": "EUR", "price_per_kwh": 0.35, "session_fee_cents": 50}
        }
        """
        let station = try decoder.decode(Station.self, from: Data(json.utf8))
        let tariff = try XCTUnwrap(station.tariff)
        XCTAssertEqual(Money.minorUnits(fromMajor: tariff.pricePerKwh, currency: tariff.currency), 35)
        XCTAssertEqual(tariff.sessionFeeCents, 50)
    }

    func testSessionProofDecodesBackendShape() throws {
        // Mirrors app/api/routes_sessions.py::session_proof's response +
        // app/services/session_proof_service.py::build_proof's timeline
        // entry shape -- every field here is already curated/display-safe
        // on the backend, never a raw payment_audit_log row.
        let json = """
        {
            "payment_intent_id": "pi-1",
            "charge_point_identifier": "STV_CP1P",
            "connector_id": 1,
            "currency": "EUR",
            "status": "captured",
            "amount_authorized": 800,
            "amount_captured": 750,
            "timeline": [
                {
                    "action": "authorize", "label": "Hold placed",
                    "description": "A hold was placed on your payment method to start this session.",
                    "amount": 800, "previous_status": null, "new_status": "authorized",
                    "occurred_at": "2026-07-18T10:00:00Z"
                },
                {
                    "action": "capture", "label": "Payment captured",
                    "description": "You were charged for the energy delivered.",
                    "amount": 750, "previous_status": "active", "new_status": "captured",
                    "occurred_at": "2026-07-18T10:20:00Z"
                }
            ]
        }
        """
        let proof = try decoder.decode(SessionProof.self, from: Data(json.utf8))
        XCTAssertEqual(proof.paymentIntentId, "pi-1")
        XCTAssertEqual(proof.amountCaptured, 750)
        XCTAssertEqual(proof.timeline.count, 2)
        XCTAssertEqual(proof.timeline[0].label, "Hold placed")
        XCTAssertEqual(proof.timeline[1].amount, 750)
        XCTAssertEqual(proof.timeline[1].newStatus, "captured")
    }

    func testProfileStatsDecodesMultiCurrencySpendBreakdown() throws {
        // Mirrors app/repositories/payment_intents.py::customer_stats's
        // post-global-expansion-pilot shape: spend is a per-currency dict,
        // never a single summed number (see ProfileStats.totalSpendByCurrency).
        let json = """
        { "total_sessions": 12, "total_spend_by_currency": { "EUR": 4820, "GBP": 1250 } }
        """
        let stats = try decoder.decode(ProfileStats.self, from: Data(json.utf8))
        XCTAssertEqual(stats.totalSessions, 12)
        XCTAssertEqual(stats.totalSpendByCurrency, ["EUR": 4820, "GBP": 1250])
        XCTAssertEqual(
            stats.sortedSpendByCurrency.map { $0.currency },
            ["EUR", "GBP"]
        )
    }

    func testProfileStatsDecodesEmptySpendForNewCustomer() throws {
        let json = """
        { "total_sessions": 0, "total_spend_by_currency": {} }
        """
        let stats = try decoder.decode(ProfileStats.self, from: Data(json.utf8))
        XCTAssertTrue(stats.sortedSpendByCurrency.isEmpty)
    }

    func testAppleSignInRequestEncodesSnakeCaseKeysAndOmitsNilFullName() throws {
        let request = AppleSignInRequest(identityToken: "eyJ.fake.token", fullName: nil)
        let data = try JSONEncoder().encode(request)
        let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        XCTAssertEqual(obj?["identity_token"] as? String, "eyJ.fake.token")
        XCTAssertTrue(obj?["full_name"] is NSNull, "expected an explicit null, not an omitted key")
    }

    func testForgotPasswordRequestEncodesEmailKey() throws {
        let request = ForgotPasswordRequest(email: "driver@example.com")
        let data = try JSONEncoder().encode(request)
        let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        XCTAssertEqual(obj?["email"] as? String, "driver@example.com")
    }

    func testAuthTokenResponseDecodesAppleSignInShape() throws {
        // Mirrors app/api/routes_auth.py::apple_sign_in's shaped response
        // (via _shape() + _finish_auth_response, same envelope as /login
        // and /register).
        let json = """
        {
            "access_token": "at", "refresh_token": "rt", "token_type": "bearer",
            "expires_in": 3600,
            "user": {"id": "apple-user-1", "email": "hidden@privaterelay.appleid.com", "role": "user"},
            "customer_id": "cust-apple",
            "verification_required": false
        }
        """
        let response = try decoder.decode(AuthTokenResponse.self, from: Data(json.utf8))
        XCTAssertEqual(response.accessToken, "at")
        XCTAssertEqual(response.customerId, "cust-apple")
        XCTAssertEqual(response.verificationRequired, false)
    }

    func testAuthTokenResponseDecodesVerificationRequiredShape() throws {
        // Mirrors a brand-new account's response -- tokens ARE issued
        // (unlike the old magic-link flow), but the app must still show
        // IdentityVerificationView until an OTP is confirmed.
        let json = """
        {
            "access_token": "at", "refresh_token": "rt", "token_type": "bearer",
            "expires_in": 3600,
            "user": {"id": "u1", "email": "new@example.com", "role": "user"},
            "customer_id": "cust-1",
            "verification_required": true
        }
        """
        let response = try decoder.decode(AuthTokenResponse.self, from: Data(json.utf8))
        XCTAssertEqual(response.accessToken, "at")
        XCTAssertEqual(response.verificationRequired, true)
    }

    func testOtpSendResponseDecodesMaskedDestination() throws {
        let json = """
        { "status": "sent", "channel": "email", "destination": "a***@b.com" }
        """
        let response = try decoder.decode(OtpSendResponse.self, from: Data(json.utf8))
        XCTAssertEqual(response.status, "sent")
        XCTAssertEqual(response.channel, "email")
        XCTAssertEqual(response.destination, "a***@b.com")
    }

    func testOtpVerifyResponseDecodesCustomerId() throws {
        let json = """
        { "status": "verified", "channel": "mobile", "customer_id": "cust-9" }
        """
        let response = try decoder.decode(OtpVerifyResponse.self, from: Data(json.utf8))
        XCTAssertEqual(response.status, "verified")
        XCTAssertEqual(response.customerId, "cust-9")
    }

    func testEmailOtpVerifyRequestEncodesCodeKey() throws {
        let request = EmailOtpVerifyRequest(code: "135790")
        let data = try JSONEncoder().encode(request)
        let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        XCTAssertEqual(obj?["code"] as? String, "135790")
    }

    func testMobileOtpVerifyRequestEncodesPhoneAndCode() throws {
        let request = MobileOtpVerifyRequest(phone: "+15551234567", code: "246810")
        let data = try JSONEncoder().encode(request)
        let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        XCTAssertEqual(obj?["phone"] as? String, "+15551234567")
        XCTAssertEqual(obj?["code"] as? String, "246810")
    }

    func testGeneratedRegisterRequestEncodesSnakeCaseKeys() throws {
        let request = RegisterRequest(email: "driver@example.com", password: "supersecret", fullName: "Ada Lovelace")
        let data = try JSONEncoder().encode(request)
        let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        XCTAssertEqual(obj?["full_name"] as? String, "Ada Lovelace")
        XCTAssertEqual(obj?["email"] as? String, "driver@example.com")
    }

    func testVehicleDecodesRoutePublicShape() throws {
        // Mirrors app/api/routes_vehicles.py::_public.
        let json = """
        {
            "id": "veh_1", "nickname": "My EV", "make": "Kia", "model": "Niro",
            "model_year": 2023, "connector_type": "Type2", "max_ac_kw": 7.2,
            "charge_port_location": "rear_left", "is_default": true
        }
        """
        let vehicle = try decoder.decode(Vehicle.self, from: Data(json.utf8))
        XCTAssertEqual(vehicle.id, "veh_1")
        XCTAssertEqual(vehicle.connectorType, "Type2")
        XCTAssertEqual(vehicle.maxAcKw, 7.2)
        XCTAssertTrue(vehicle.isDefault)
    }

    func testVehiclesListDecodesWrapperShape() throws {
        // Mirrors app/api/routes_vehicles.py::list_vehicles's {"vehicles": [...]}.
        let json = """
        {"vehicles": [{"id": "veh_1", "connector_type": "Type1", "is_default": false}]}
        """
        let list = try decoder.decode(VehiclesList.self, from: Data(json.utf8))
        XCTAssertEqual(list.vehicles.count, 1)
        XCTAssertEqual(list.vehicles[0].connectorType, "Type1")
    }

    func testVehicleCreateRequestOmitsOptionalsAsExplicitNulls() throws {
        // VehicleCreateRequest's generated init takes every optional
        // positionally-required (not default-valued) -- confirms the
        // generated Codable twin still round-trips snake_case correctly
        // after regenerating GeneratedAPIModels.swift for this feature.
        let request = VehicleCreateRequest(
            nickname: nil, make: "Kia", model: "Niro", modelYear: 2023,
            connectorType: "Type2", maxAcKw: 7.2, chargePortLocation: "rear_left", isDefault: true
        )
        let data = try JSONEncoder().encode(request)
        let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        XCTAssertEqual(obj?["make"] as? String, "Kia")
        XCTAssertEqual(obj?["connector_type"] as? String, "Type2")
        XCTAssertEqual(obj?["model_year"] as? Int, 2023)
        XCTAssertTrue(obj?["nickname"] is NSNull)
    }
}
