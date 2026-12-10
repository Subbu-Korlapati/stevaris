import Foundation

/// Typed call sites for every `payment-api` route Stevaris uses, grouped to
/// match `docs/API_CONTRACTS.md` / the README's screen<->API map. Kept as
/// one file (rather than one type per feature) since the underlying
/// `APIClient` is the single shared dependency every feature's view model
/// injects -- see each Feature's `*ViewModel` for the actual call sites.
public extension APIClient {

    // MARK: - Auth (app/api/routes_mobile_auth.py)
    //
    // Stevaris-EXCLUSIVE namespace -- `/v1/mobile/auth/*`, never `/v1/auth/*`
    // (that legacy surface is shared with the web app / back-office portal;
    // see app/api/routes_mobile_auth.py's module doc for the full isolation
    // rationale). Every call below hits the mobile router even where the
    // underlying behavior is identical to the legacy one.

    func register(email: String, password: String, fullName: String? = nil) async throws -> AuthTokenResponse {
        try await request("/v1/mobile/auth/register", body: RegisterRequest(
            email: email, password: password, fullName: fullName
        ), authenticated: false)
    }

    func login(email: String, password: String) async throws -> AuthTokenResponse {
        try await request("/v1/mobile/auth/login", body: LoginRequest(email: email, password: password), authenticated: false)
    }

    func refresh(refreshToken: String) async throws -> AuthTokenResponse {
        try await request("/v1/mobile/auth/refresh", body: RefreshRequest(refreshToken: refreshToken), authenticated: false)
    }

    func resendVerification(email: String) async throws {
        try await requestNoContent("/v1/mobile/auth/resend-verification", body: ResendVerificationRequest(email: email), authenticated: false)
    }

    func me() async throws -> MeResponse {
        try await request("/v1/mobile/auth/me")
    }

    /// `identityToken` is `ASAuthorizationAppleIDCredential.identityToken`
    /// (UTF-8-decoded); `fullName` is only ever non-nil on the very first
    /// Apple sign-in for a given user (see AppleSignInRequest's doc comment).
    func appleSignIn(identityToken: String, fullName: String? = nil) async throws -> AuthTokenResponse {
        try await request("/v1/mobile/auth/apple", body: AppleSignInRequest(
            identityToken: identityToken, fullName: fullName
        ), authenticated: false)
    }

    /// `idToken` is `GIDGoogleUser.idToken.tokenString` from the native
    /// Google Sign-In SDK (see AuthManager.signInWithGoogle). Unlike Apple,
    /// Google's token already carries name/email on every sign-in, so
    /// there's no one-time-only field to relay here.
    func googleSignIn(idToken: String) async throws -> AuthTokenResponse {
        try await request("/v1/mobile/auth/google", body: GoogleSignInRequest(idToken: idToken), authenticated: false)
    }

    func forgotPassword(email: String) async throws {
        try await requestNoContent("/v1/mobile/auth/forgot-password", body: ForgotPasswordRequest(email: email), authenticated: false)
    }

    /// Completes the forgot-password flow. Requires the bearer token from
    /// the reset email's deep link (`type=recovery` -- see
    /// `AuthManager.handleAuthCallback`/`.pendingPasswordReset`), which
    /// `request`'s default `authenticated: true` already sends.
    func resetPassword(newPassword: String) async throws {
        try await requestNoContent("/v1/mobile/auth/reset-password", body: ResetPasswordRequest(newPassword: newPassword))
    }

    /// Changes the password of an already-signed-in session (as opposed to
    /// `resetPassword`, which trusts a recovery-link token instead). Requires
    /// `currentPassword` -- see `app/api/routes_mobile_auth.py::change_password`.
    func changePassword(currentPassword: String, newPassword: String) async throws {
        try await requestNoContent("/v1/mobile/auth/change-password", body: ChangePasswordRequest(
            currentPassword: currentPassword, newPassword: newPassword
        ))
    }

    /// Changes the account's login email. Applies immediately server-side;
    /// the OLD address gets a fraud-signal notice (see
    /// `app/services/auth_email_service.py::send_email_changed_email`).
    func updateEmail(currentPassword: String, newEmail: String) async throws {
        try await requestNoContent("/v1/mobile/auth/update-email", body: UpdateEmailRequest(
            currentPassword: currentPassword, newEmail: newEmail
        ))
    }

    /// Revokes the current session server-side (GoTrue `scope=global` --
    /// see `app/api/routes_mobile_auth.py::logout`'s doc comment). Call
    /// this BEFORE `AuthManager.logout()` clears the local Keychain -- once
    /// the token is gone locally, there's nothing left to authenticate the
    /// revoke call with.
    func logout() async throws {
        try await requestNoContent("/v1/mobile/auth/logout", body: EmptyBody())
    }

    // MARK: - Mandatory identity verification (app/api/routes_mobile_auth.py::otp/*)
    //
    // Gates the main app after any sign-up method -- see AuthManager's
    // `AuthState.pendingIdentityVerification` and `Features/Onboarding/
    // IdentityVerificationView.swift`. All four calls are authenticated:
    // the token pair from register/login/apple/google is issued regardless
    // of verification status, exactly so these can be called. Also reused
    // post-verification by `Features/Settings/UpdateMobileNumberView.swift`
    // to change an already-verified account's phone number.

    /// (Re)sends a 6-digit code to the caller's own email (the one already
    /// on their token) -- there is no email parameter, it can't be pointed
    /// at anyone else's address.
    func sendEmailOtp() async throws -> OtpSendResponse {
        try await request("/v1/mobile/auth/otp/email/send", body: EmptyBody())
    }

    func verifyEmailOtp(code: String) async throws -> OtpVerifyResponse {
        try await request("/v1/mobile/auth/otp/email/verify", body: EmailOtpVerifyRequest(code: code))
    }

    func sendMobileOtp(phone: String) async throws -> OtpSendResponse {
        try await request("/v1/mobile/auth/otp/mobile/send", body: MobileOtpSendRequest(phone: phone))
    }

    func verifyMobileOtp(phone: String, code: String) async throws -> OtpVerifyResponse {
        try await request("/v1/mobile/auth/otp/mobile/verify", body: MobileOtpVerifyRequest(phone: phone, code: code))
    }

    /// Self-service account deletion (App Store Review Guideline 5.1.1(v)).
    func deleteAccount() async throws {
        try await requestNoContent("/v1/mobile/auth/account", method: .delete)
    }

    // MARK: - Discovery (app/api/routes_discovery.py) -- public, no auth

    func stations(
        near coordinate: (lat: Double, lng: Double)? = nil,
        radiusKm: Double = 10,
        bbox: String? = nil,
        connectorType: String? = nil,
        availableOnly: Bool = false,
        cursor: String? = nil,
        limit: Int = 20
    ) async throws -> Page<Station> {
        var query: [String: String?] = [
            "limit": String(limit),
            "cursor": cursor,
            "connector_type": connectorType,
            "available_only": availableOnly ? "true" : nil,
        ]
        if let bbox {
            query["bbox"] = bbox
        } else if let coordinate {
            query["lat"] = String(coordinate.lat)
            query["lng"] = String(coordinate.lng)
            query["radius_km"] = String(radiusKm)
        }
        // Same rule as stationDetail: anonymous browsing stays possible,
        // and a signed-in driver sends the token so the backend can add
        // that driver's private fleet chargers. The server decides the set.
        return try await request(
            "/v1/stations", query: query, authenticated: false, attachTokenIfAvailable: true
        )
    }

    /// `attachTokenIfAvailable: true` (2026-09-27): this stays reachable
    /// with NO signed-in user (anonymous map browsing keeps working exactly
    /// as before), but now personalizes `Station.tariff` to the caller's
    /// employee/public audience when they ARE signed in -- see
    /// `routes_discovery.py::station_detail`'s optional-auth dependency.
    /// Previously always `authenticated: false` with no token sent at all,
    /// which meant a logged-in employee could never see their real rate on
    /// this screen (they'd still see the correct rate at checkout, since
    /// `/v1/sessions/authorize` was already fixed separately).
    func stationDetail(chargePointIdentifier: String) async throws -> Station {
        try await request(
            "/v1/stations/\(chargePointIdentifier)",
            authenticated: false,
            attachTokenIfAvailable: true
        )
    }

    // MARK: - Pricing / sessions (app/api/routes_payments.py, routes_sessions.py)

    func estimate(chargePointIdentifier: String, connectorId: Int?, estKwh: Double, locationType: String? = nil) async throws -> EstimateResponse {
        try await request("/v1/estimate", body: EstimateRequest(
            chargePointIdentifier: chargePointIdentifier, connectorId: connectorId,
            estKwh: estKwh, locationType: locationType
        ))
    }

    /// `idempotencyKey` should be a fresh UUID generated once per user tap
    /// of "Start charging" -- see APIClient.request's doc comment.
    ///
    /// - Parameter preferWallet: Skip the caller's saved default card and
    ///   leave the hold unconfirmed so Apple Pay (`ApplePayService`) can
    ///   confirm it. Saved-card checkout passes false. See
    ///   `app/api/schemas.py::AuthorizeRequest.prefer_wallet`.
    func authorize(
        chargePointIdentifier: String, connectorId: Int?, estKwh: Double,
        paymentMethodId: String? = nil, receiptEmail: String? = nil, locationType: String? = nil,
        preferWallet: Bool = false, idempotencyKey: String
    ) async throws -> AuthorizeResponse {
        try await request("/v1/sessions/authorize", body: AuthorizeRequest(
            chargePointIdentifier: chargePointIdentifier, connectorId: connectorId, estKwh: estKwh,
            paymentMethodId: paymentMethodId, stripeCustomerId: nil, customerId: nil,
            receiptEmail: receiptEmail, locationType: locationType, preferWallet: preferWallet
        ), idempotencyKey: idempotencyKey)
    }

    func sessionStatus(intentId: String) async throws -> SessionStatus {
        try await request("/v1/sessions/\(intentId)")
    }

    /// `GET /v1/sessions/active` (app/api/routes_payments.py::get_active_session)
    /// -- does the AUTHENTICATED customer currently own a non-terminal
    /// session, regardless of which device/login started it? Called by
    /// `AuthManager.reconcileActiveSession()` right after every successful
    /// sign-in/app-launch token restore to repopulate `ActiveSessionStore`
    /// from server truth, instead of trusting whatever local, UserDefaults-
    /// only pointer happened to survive (which `logout()` deliberately
    /// wipes -- see that method's own comment for why, and
    /// `AuthManager.reconcileActiveSession`'s doc comment for the bug this
    /// closes: re-logging into the account that started a still-active
    /// session used to show no way back into it).
    func activeSession() async throws -> ActiveSessionResponse {
        try await request("/v1/sessions/active")
    }

    func stopSession(intentId: String, idempotencyKey: String) async throws -> StopSessionResponse {
        try await request("/v1/sessions/\(intentId)/stop", body: EmptyBody(), idempotencyKey: idempotencyKey)
    }

    /// "Session Proof" (plan §6 Phase 2 `session-proof`): the curated,
    /// plain-language timeline for one session -- see
    /// `Features/History/SessionProofView.swift`. Available for every
    /// terminal outcome, not just captured ones, so a driver can see *why*
    /// e.g. a hold was released with no charge.
    func sessionProof(intentId: String) async throws -> SessionProof {
        try await request("/v1/sessions/\(intentId)/proof")
    }

    /// Live session updates: `WS /v1/sessions/{id}/live` (app/api/routes_sessions.py).
    /// See `Core/Networking/LiveSessionSocket.swift` for the WebSocket client.

    // MARK: - Ad-hoc / guest QR checkout (unauthenticated)

    func adhocQuote(chargePointIdentifier: String, connectorId: Int, estKwh: Double = 20) async throws -> EstimateResponse {
        try await request("/v1/adhoc/\(chargePointIdentifier)/\(connectorId)",
                          query: ["est_kwh": String(estKwh)], authenticated: false)
    }

    func adhocPay(chargePointIdentifier: String, connectorId: Int, estKwh: Double, receiptEmail: String? = nil) async throws -> AuthorizeResponse {
        try await request("/v1/adhoc/\(chargePointIdentifier)/\(connectorId)/pay", body: AuthorizeRequest(
            chargePointIdentifier: chargePointIdentifier, connectorId: connectorId, estKwh: estKwh,
            paymentMethodId: nil, stripeCustomerId: nil, customerId: nil,
            receiptEmail: receiptEmail, locationType: nil, preferWallet: false
        ), authenticated: false)
    }

    func adhocSessionStatus(intentId: String) async throws -> AdhocSessionStatus {
        try await request("/v1/adhoc/sessions/\(intentId)", authenticated: false)
    }

    // MARK: - History (app/api/routes_history.py)

    func chargingHistory(cursor: String? = nil, limit: Int = 20) async throws -> Page<ChargingHistoryItem> {
        try await request("/v1/history/charging", query: ["limit": String(limit), "cursor": cursor])
    }

    func paymentHistory(cursor: String? = nil, limit: Int = 20) async throws -> Page<PaymentHistoryItem> {
        try await request("/v1/history/payments", query: ["limit": String(limit), "cursor": cursor])
    }

    // MARK: - Invoices (app/api/routes_payments.py)

    func invoices(cursor: String? = nil, limit: Int = 20) async throws -> Page<Invoice> {
        try await request("/v1/invoices", query: ["limit": String(limit), "cursor": cursor])
    }

    func invoice(id: String) async throws -> Invoice {
        try await request("/v1/invoices/\(id)")
    }

    /// The backend redirects (302) to the hosted PDF -- `URLSession` follows
    /// redirects by default, so callers that just need the final PDF URL
    /// should open this directly in `SFSafariViewController`/`Link` rather
    /// than routing it through `APIClient.request`.
    func invoicePDFURL(id: String) -> URL {
        AppConfig.apiBaseURL.appendingPathComponent("/v1/invoices/\(id)/pdf")
    }

    // MARK: - Payment methods / wallet (app/api/routes_methods.py)

    func createSetupIntent() async throws -> SetupIntentResponse {
        try await request("/v1/methods/setup-intent", body: SetupIntentRequest())
    }

    func savePaymentMethod(paymentMethodId: String, setDefault: Bool = true) async throws -> PaymentMethodDTO {
        try await request("/v1/methods", method: .post, body: SavePaymentMethodRequest(
            paymentMethodId: paymentMethodId, setDefault: setDefault
        ))
    }

    func paymentMethods() async throws -> [PaymentMethodDTO] {
        let list: PaymentMethodsList = try await request("/v1/methods")
        return list.paymentMethods
    }

    func setDefaultPaymentMethod(id: String) async throws -> PaymentMethodDTO {
        try await request("/v1/methods/\(id)/default", body: EmptyBody())
    }

    func deletePaymentMethod(id: String) async throws {
        try await requestNoContent("/v1/methods/\(id)", method: .delete)
    }

    /// Swap a saved card for a new one in a single call (carries over the old
    /// card's default status server-side) -- use this instead of a manual
    /// add-then-delete when a card is expiring or was reissued. See
    /// `Features/Wallet/WalletView.swift`'s "Replace" action and
    /// app/api/routes_methods.py::replace_payment_method.
    func replacePaymentMethod(id: String, newPaymentMethodId: String) async throws -> PaymentMethodDTO {
        try await request("/v1/methods/\(id)/replace", body: ReplacePaymentMethodRequest(
            newPaymentMethodId: newPaymentMethodId
        ))
    }

    // MARK: - Vehicles (app/api/routes_vehicles.py) -- optional, skippable

    func addVehicle(
        nickname: String? = nil, make: String? = nil, model: String? = nil,
        modelYear: Int? = nil, connectorType: String = "Type2", maxAcKw: Double? = nil,
        chargePortLocation: String? = nil, isDefault: Bool = false
    ) async throws -> Vehicle {
        try await request("/v1/vehicles", method: .post, body: VehicleCreateRequest(
            nickname: nickname, make: make, model: model, modelYear: modelYear,
            connectorType: connectorType, maxAcKw: maxAcKw,
            chargePortLocation: chargePortLocation, isDefault: isDefault
        ))
    }

    func vehicles() async throws -> [Vehicle] {
        let list: VehiclesList = try await request("/v1/vehicles")
        return list.vehicles
    }

    func updateVehicle(
        id: String, nickname: String? = nil, make: String? = nil, model: String? = nil,
        modelYear: Int? = nil, connectorType: String? = nil, maxAcKw: Double? = nil,
        chargePortLocation: String? = nil, isDefault: Bool? = nil
    ) async throws -> Vehicle {
        try await request("/v1/vehicles/\(id)", method: .patch, body: VehicleUpdateRequest(
            nickname: nickname, make: make, model: model, modelYear: modelYear,
            connectorType: connectorType, maxAcKw: maxAcKw,
            chargePortLocation: chargePortLocation, isDefault: isDefault
        ))
    }

    func deleteVehicle(id: String) async throws {
        try await requestNoContent("/v1/vehicles/\(id)", method: .delete)
    }

    // MARK: - Push notifications / Live Activities (app/api/routes_devices.py, routes_sessions.py)

    /// Call on every app launch/foreground once signed in (and whenever
    /// `PushManager.didRegister(deviceToken:)` fires with a fresh token) --
    /// the backend upserts keyed on the token itself, so re-registering is
    /// always safe/idempotent. See `Core/Push/PushManager.swift`.
    func registerDevice(deviceToken: String, environment: String) async throws {
        try await requestNoContent("/v1/devices", method: .post, body: DeviceTokenRequest(
            deviceToken: deviceToken, environment: environment
        ))
    }

    /// Call on logout so a signed-out device stops receiving another
    /// user's alerts.
    func unregisterDevice(deviceToken: String) async throws {
        try await requestNoContent("/v1/devices/\(deviceToken)", method: .delete)
    }

    /// Registers this session's ActivityKit push-to-update token so
    /// `push_service._update_live_activity` can reach the Lock Screen /
    /// Dynamic Island Live Activity directly via APNs -- see
    /// `PushManager.startActivity`.
    func registerLiveActivityToken(intentId: String, pushToken: String, environment: String) async throws {
        try await requestNoContent("/v1/sessions/\(intentId)/live-activity-token", method: .post, body: LiveActivityTokenRequest(
            pushToken: pushToken, environment: environment
        ))
    }

    // MARK: - Profile (app/api/routes_mobile_profile.py)
    //
    // Stevaris-exclusive `/v1/mobile/profile`, not the legacy, web-shared
    // `/v1/profile`. Deliberately has NO `phone` parameter on the update
    // call -- unlike the legacy route, a verified phone number can only
    // change via `sendMobileOtp`/`verifyMobileOtp` above (see
    // `UpdateMobileNumberView.swift`), never a silent, unverified PATCH.

    func profile() async throws -> Profile {
        try await request("/v1/mobile/profile")
    }

    func updateProfile(fullName: String? = nil, marketingOptIn: Bool? = nil) async throws -> Profile {
        try await request("/v1/mobile/profile", method: .patch, body: MobileProfileUpdateRequest(
            fullName: fullName, marketingOptIn: marketingOptIn
        ))
    }
}
