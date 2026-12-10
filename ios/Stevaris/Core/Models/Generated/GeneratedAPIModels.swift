// GENERATED FILE -- DO NOT EDIT BY HAND.
//
// Produced by ios/Scripts/generate_openapi_models.py from
// docs/openapi.json (spec version: 0.1.0).
// Re-run that script after any backend API/schema change and commit the
// diff -- do not hand-patch this file, the next run will silently discard
// hand edits.
//
// Generated: 2026-07-22T19:42:32.819227+00:00

import Foundation

/// Permissive fallback for OpenAPI shapes this generator can't map to a
/// concrete Swift type yet (untyped `additionalProperties`, a >1-branch
/// `anyOf` union, ...). Decodes/encodes any JSON value without crashing;
/// prefer a concrete generated/hand-authored type wherever one exists.
///
/// `nonisolated` -- see APIModels.swift's file-header comment: DTOs must
/// not inherit MainActor isolation from a target's default-actor-isolation
/// build setting, or their Decodable conformance can't satisfy
/// `Page<Item: Codable & Sendable>`'s generic constraint.
nonisolated public enum JSONValue: Codable, Sendable, Equatable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null; return }
        if let v = try? c.decode(Bool.self) { self = .bool(v); return }
        if let v = try? c.decode(Double.self) { self = .number(v); return }
        if let v = try? c.decode(String.self) { self = .string(v); return }
        if let v = try? c.decode([String: JSONValue].self) { self = .object(v); return }
        if let v = try? c.decode([JSONValue].self) { self = .array(v); return }
        self = .null
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let v): try c.encode(v)
        case .number(let v): try c.encode(v)
        case .bool(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .null: try c.encodeNil()
        }
    }

    // Written by hand rather than derived: the compiler-synthesized `==` for
    // an enum can end up inheriting MainActor isolation from a target's
    // default-actor-isolation build setting even though the type itself is
    // `nonisolated`, which trips "Main actor-isolated conformance ... cannot
    // be used in nonisolated context" wherever `Page<Item>`/other generics
    // require `Equatable` from a nonisolated context. An explicit
    // `nonisolated` operator has no such ambiguity.
    nonisolated public static func == (lhs: JSONValue, rhs: JSONValue) -> Bool {
        switch (lhs, rhs) {
        case (.string(let a), .string(let b)): return a == b
        case (.number(let a), .number(let b)): return a == b
        case (.bool(let a), .bool(let b)): return a == b
        case (.object(let a), .object(let b)): return a == b
        case (.array(let a), .array(let b)): return a == b
        case (.null, .null): return true
        default: return false
        }
    }
}


nonisolated public enum AmenityTag: String, Codable, CaseIterable, Sendable {
    case restroom = "restroom"
    case cafe = "cafe"
    case shopping = "shopping"
    case wifi = "wifi"
    case covered = "covered"
    case _247 = "24_7"
    case wellLit = "well_lit"
    case cctv = "cctv"
    case seating = "seating"
    case accessible = "accessible"
}

nonisolated public enum ChargerUseCase: String, Codable, CaseIterable, Sendable {
    case home = "home"
    case fleet = "fleet"
    case commercial = "commercial"
}

nonisolated public struct AppleSignInRequest: Codable, Sendable, Equatable {
    public let identityToken: String
    public let fullName: String?

    public enum CodingKeys: String, CodingKey {
        case identityToken = "identity_token"
        case fullName = "full_name"
    }

    public init(
        identityToken: String,
        fullName: String?
    ) {
        self.identityToken = identityToken
        self.fullName = fullName
    }
}

nonisolated public struct AuthorizeRequest: Codable, Sendable, Equatable {
    public let chargePointIdentifier: String
    public let connectorId: Int?
    public let estKwh: Double
    public let paymentMethodId: String?
    public let stripeCustomerId: String?
    public let customerId: String?
    public let receiptEmail: String?
    public let locationType: String?
    public let preferWallet: Bool?

    public enum CodingKeys: String, CodingKey {
        case chargePointIdentifier = "charge_point_identifier"
        case connectorId = "connector_id"
        case estKwh = "est_kwh"
        case paymentMethodId = "payment_method_id"
        case stripeCustomerId = "stripe_customer_id"
        case customerId = "customer_id"
        case receiptEmail = "receipt_email"
        case locationType = "location_type"
        case preferWallet = "prefer_wallet"
    }

    public init(
        chargePointIdentifier: String,
        connectorId: Int?,
        estKwh: Double,
        paymentMethodId: String?,
        stripeCustomerId: String?,
        customerId: String?,
        receiptEmail: String?,
        locationType: String?,
        preferWallet: Bool?
    ) {
        self.chargePointIdentifier = chargePointIdentifier
        self.connectorId = connectorId
        self.estKwh = estKwh
        self.paymentMethodId = paymentMethodId
        self.stripeCustomerId = stripeCustomerId
        self.customerId = customerId
        self.receiptEmail = receiptEmail
        self.locationType = locationType
        self.preferWallet = preferWallet
    }
}

nonisolated public struct AuthorizeResponse: Codable, Sendable, Equatable {
    public let paymentIntentId: String
    public let status: String
    public let amountAuthorized: Int
    public let currency: String
    public let idTag: String?
    public let correlationId: String?
    public let clientSecret: String?
    public let chargePointIdentifier: String
    public let connectorId: Int?
    public let requiresAction: Bool?

    public enum CodingKeys: String, CodingKey {
        case paymentIntentId = "payment_intent_id"
        case status = "status"
        case amountAuthorized = "amount_authorized"
        case currency = "currency"
        case idTag = "id_tag"
        case correlationId = "correlation_id"
        case clientSecret = "client_secret"
        case chargePointIdentifier = "charge_point_identifier"
        case connectorId = "connector_id"
        case requiresAction = "requires_action"
    }

    public init(
        paymentIntentId: String,
        status: String,
        amountAuthorized: Int,
        currency: String,
        idTag: String?,
        correlationId: String?,
        clientSecret: String?,
        chargePointIdentifier: String,
        connectorId: Int?,
        requiresAction: Bool?
    ) {
        self.paymentIntentId = paymentIntentId
        self.status = status
        self.amountAuthorized = amountAuthorized
        self.currency = currency
        self.idTag = idTag
        self.correlationId = correlationId
        self.clientSecret = clientSecret
        self.chargePointIdentifier = chargePointIdentifier
        self.connectorId = connectorId
        self.requiresAction = requiresAction
    }
}

nonisolated public struct ChangePasswordRequest: Codable, Sendable, Equatable {
    public let currentPassword: String
    public let newPassword: String

    public enum CodingKeys: String, CodingKey {
        case currentPassword = "current_password"
        case newPassword = "new_password"
    }

    public init(
        currentPassword: String,
        newPassword: String
    ) {
        self.currentPassword = currentPassword
        self.newPassword = newPassword
    }
}

nonisolated public struct DeviceTokenRequest: Codable, Sendable, Equatable {
    public let deviceToken: String
    public let environment: String?

    public enum CodingKeys: String, CodingKey {
        case deviceToken = "device_token"
        case environment = "environment"
    }

    public init(
        deviceToken: String,
        environment: String?
    ) {
        self.deviceToken = deviceToken
        self.environment = environment
    }
}

nonisolated public struct EmailOtpVerifyRequest: Codable, Sendable, Equatable {
    public let code: String

    public enum CodingKeys: String, CodingKey {
        case code = "code"
    }

    public init(
        code: String
    ) {
        self.code = code
    }
}

nonisolated public struct EstimateRequest: Codable, Sendable, Equatable {
    public let chargePointIdentifier: String
    public let connectorId: Int?
    public let estKwh: Double
    public let locationType: String?

    public enum CodingKeys: String, CodingKey {
        case chargePointIdentifier = "charge_point_identifier"
        case connectorId = "connector_id"
        case estKwh = "est_kwh"
        case locationType = "location_type"
    }

    public init(
        chargePointIdentifier: String,
        connectorId: Int?,
        estKwh: Double,
        locationType: String?
    ) {
        self.chargePointIdentifier = chargePointIdentifier
        self.connectorId = connectorId
        self.estKwh = estKwh
        self.locationType = locationType
    }
}

nonisolated public struct ForgotPasswordRequest: Codable, Sendable, Equatable {
    public let email: String

    public enum CodingKeys: String, CodingKey {
        case email = "email"
    }

    public init(
        email: String
    ) {
        self.email = email
    }
}

nonisolated public struct GeoReviewDismissRequest: Codable, Sendable, Equatable {
    public let note: String?

    public enum CodingKeys: String, CodingKey {
        case note = "note"
    }

    public init(
        note: String?
    ) {
        self.note = note
    }
}

nonisolated public struct GeoReviewResolveRequest: Codable, Sendable, Equatable {
    public let latitude: Double?
    public let longitude: Double?
    public let note: String?

    public enum CodingKeys: String, CodingKey {
        case latitude = "latitude"
        case longitude = "longitude"
        case note = "note"
    }

    public init(
        latitude: Double?,
        longitude: Double?,
        note: String?
    ) {
        self.latitude = latitude
        self.longitude = longitude
        self.note = note
    }
}

nonisolated public struct GoogleSignInRequest: Codable, Sendable, Equatable {
    public let idToken: String

    public enum CodingKeys: String, CodingKey {
        case idToken = "id_token"
    }

    public init(
        idToken: String
    ) {
        self.idToken = idToken
    }
}

nonisolated public struct LiveActivityTokenRequest: Codable, Sendable, Equatable {
    public let pushToken: String
    public let environment: String?

    public enum CodingKeys: String, CodingKey {
        case pushToken = "push_token"
        case environment = "environment"
    }

    public init(
        pushToken: String,
        environment: String?
    ) {
        self.pushToken = pushToken
        self.environment = environment
    }
}

nonisolated public struct LoginRequest: Codable, Sendable, Equatable {
    public let email: String
    public let password: String

    public enum CodingKeys: String, CodingKey {
        case email = "email"
        case password = "password"
    }

    public init(
        email: String,
        password: String
    ) {
        self.email = email
        self.password = password
    }
}

nonisolated public struct MobileOtpSendRequest: Codable, Sendable, Equatable {
    public let phone: String

    public enum CodingKeys: String, CodingKey {
        case phone = "phone"
    }

    public init(
        phone: String
    ) {
        self.phone = phone
    }
}

nonisolated public struct MobileOtpVerifyRequest: Codable, Sendable, Equatable {
    public let phone: String
    public let code: String

    public enum CodingKeys: String, CodingKey {
        case phone = "phone"
        case code = "code"
    }

    public init(
        phone: String,
        code: String
    ) {
        self.phone = phone
        self.code = code
    }
}

nonisolated public struct MobileProfileUpdateRequest: Codable, Sendable, Equatable {
    public let fullName: String?
    public let marketingOptIn: Bool?

    public enum CodingKeys: String, CodingKey {
        case fullName = "full_name"
        case marketingOptIn = "marketing_opt_in"
    }

    public init(
        fullName: String?,
        marketingOptIn: Bool?
    ) {
        self.fullName = fullName
        self.marketingOptIn = marketingOptIn
    }
}

nonisolated public struct ProfileUpdateRequest: Codable, Sendable, Equatable {
    public let fullName: String?
    public let phone: String?
    public let marketingOptIn: Bool?

    public enum CodingKeys: String, CodingKey {
        case fullName = "full_name"
        case phone = "phone"
        case marketingOptIn = "marketing_opt_in"
    }

    public init(
        fullName: String?,
        phone: String?,
        marketingOptIn: Bool?
    ) {
        self.fullName = fullName
        self.phone = phone
        self.marketingOptIn = marketingOptIn
    }
}

nonisolated public struct RefreshRequest: Codable, Sendable, Equatable {
    public let refreshToken: String

    public enum CodingKeys: String, CodingKey {
        case refreshToken = "refresh_token"
    }

    public init(
        refreshToken: String
    ) {
        self.refreshToken = refreshToken
    }
}

nonisolated public struct RefundRequest: Codable, Sendable, Equatable {
    public let paymentIntentId: String
    public let amount: Int?
    public let reason: String?

    public enum CodingKeys: String, CodingKey {
        case paymentIntentId = "payment_intent_id"
        case amount = "amount"
        case reason = "reason"
    }

    public init(
        paymentIntentId: String,
        amount: Int?,
        reason: String?
    ) {
        self.paymentIntentId = paymentIntentId
        self.amount = amount
        self.reason = reason
    }
}

nonisolated public struct RegisterRequest: Codable, Sendable, Equatable {
    public let email: String
    public let password: String
    public let fullName: String?

    public enum CodingKeys: String, CodingKey {
        case email = "email"
        case password = "password"
        case fullName = "full_name"
    }

    public init(
        email: String,
        password: String,
        fullName: String?
    ) {
        self.email = email
        self.password = password
        self.fullName = fullName
    }
}

nonisolated public struct ReplacePaymentMethodRequest: Codable, Sendable, Equatable {
    public let newPaymentMethodId: String

    public enum CodingKeys: String, CodingKey {
        case newPaymentMethodId = "new_payment_method_id"
    }

    public init(
        newPaymentMethodId: String
    ) {
        self.newPaymentMethodId = newPaymentMethodId
    }
}

nonisolated public struct ResendVerificationRequest: Codable, Sendable, Equatable {
    public let email: String

    public enum CodingKeys: String, CodingKey {
        case email = "email"
    }

    public init(
        email: String
    ) {
        self.email = email
    }
}

nonisolated public struct ResetPasswordRequest: Codable, Sendable, Equatable {
    public let newPassword: String

    public enum CodingKeys: String, CodingKey {
        case newPassword = "new_password"
    }

    public init(
        newPassword: String
    ) {
        self.newPassword = newPassword
    }
}

nonisolated public struct SavePaymentMethodRequest: Codable, Sendable, Equatable {
    public let paymentMethodId: String
    public let setDefault: Bool?

    public enum CodingKeys: String, CodingKey {
        case paymentMethodId = "payment_method_id"
        case setDefault = "set_default"
    }

    public init(
        paymentMethodId: String,
        setDefault: Bool?
    ) {
        self.paymentMethodId = paymentMethodId
        self.setDefault = setDefault
    }
}

nonisolated public struct SetupIntentRequest: Codable, Sendable, Equatable {

    public init(

    ) {
    }
}

nonisolated public struct UpdateEmailRequest: Codable, Sendable, Equatable {
    public let currentPassword: String
    public let newEmail: String

    public enum CodingKeys: String, CodingKey {
        case currentPassword = "current_password"
        case newEmail = "new_email"
    }

    public init(
        currentPassword: String,
        newEmail: String
    ) {
        self.currentPassword = currentPassword
        self.newEmail = newEmail
    }
}

nonisolated public struct VehicleCreateRequest: Codable, Sendable, Equatable {
    public let nickname: String?
    public let make: String?
    public let model: String?
    public let modelYear: Int?
    public let connectorType: String?
    public let maxAcKw: Double?
    public let chargePortLocation: String?
    public let isDefault: Bool?

    public enum CodingKeys: String, CodingKey {
        case nickname = "nickname"
        case make = "make"
        case model = "model"
        case modelYear = "model_year"
        case connectorType = "connector_type"
        case maxAcKw = "max_ac_kw"
        case chargePortLocation = "charge_port_location"
        case isDefault = "is_default"
    }

    public init(
        nickname: String?,
        make: String?,
        model: String?,
        modelYear: Int?,
        connectorType: String?,
        maxAcKw: Double?,
        chargePortLocation: String?,
        isDefault: Bool?
    ) {
        self.nickname = nickname
        self.make = make
        self.model = model
        self.modelYear = modelYear
        self.connectorType = connectorType
        self.maxAcKw = maxAcKw
        self.chargePortLocation = chargePortLocation
        self.isDefault = isDefault
    }
}

nonisolated public struct VehicleUpdateRequest: Codable, Sendable, Equatable {
    public let nickname: String?
    public let make: String?
    public let model: String?
    public let modelYear: Int?
    public let connectorType: String?
    public let maxAcKw: Double?
    public let chargePortLocation: String?
    public let isDefault: Bool?

    public enum CodingKeys: String, CodingKey {
        case nickname = "nickname"
        case make = "make"
        case model = "model"
        case modelYear = "model_year"
        case connectorType = "connector_type"
        case maxAcKw = "max_ac_kw"
        case chargePortLocation = "charge_port_location"
        case isDefault = "is_default"
    }

    public init(
        nickname: String?,
        make: String?,
        model: String?,
        modelYear: Int?,
        connectorType: String?,
        maxAcKw: Double?,
        chargePortLocation: String?,
        isDefault: Bool?
    ) {
        self.nickname = nickname
        self.make = make
        self.model = model
        self.modelYear = modelYear
        self.connectorType = connectorType
        self.maxAcKw = maxAcKw
        self.chargePortLocation = chargePortLocation
        self.isDefault = isDefault
    }
}
