import Foundation

nonisolated public enum HTTPMethod: String {
    case get = "GET"
    case post = "POST"
    case put = "PUT"
    case patch = "PATCH"
    case delete = "DELETE"
}

/// Supplies the bearer token for authenticated calls and reacts to a 401.
/// Implemented by `AuthManager` -- kept as a protocol here so `Core/Networking`
/// never needs to import `Core/Auth` (the dependency runs the other way:
/// AuthManager owns/uses an APIClient).
///
/// Deliberately NOT `nonisolated` -- every requirement is `async`, so
/// `APIClient` (nonisolated) can call through this protocol from any
/// isolation domain regardless; but marking the PROTOCOL itself
/// `nonisolated` would force every conforming implementation (i.e.
/// `AuthManager`, which is `@MainActor`) to also become nonisolated,
/// breaking its access to its own main-actor-isolated properties
/// (`accessToken`, `keychain`, ...). Async requirements never need this.
public protocol AuthTokenProviding: AnyObject {
    func currentAccessToken() async -> String?
    /// Attempt a refresh-token exchange. Returns the new access token, or
    /// nil if the refresh itself failed (caller should treat as signed out).
    func refreshAccessToken() async -> String?
    /// The refresh attempt above also failed (or there was no refresh token
    /// to try) -- the caller is now definitively signed out.
    func handleSessionExpired() async
}

/// Thin async/await wrapper over `URLSession` for payment-api.
///
/// Every non-2xx response is decoded against the stable `{"error": {...}}`
/// envelope (app/api/errors.py) rather than assumed to be a particular
/// shape, and a single automatic-refresh-then-retry is attempted on 401
/// before giving up -- so a normal API call transparently survives an
/// access token expiring mid-session without every call site re-implementing
/// that dance.
///
/// `nonisolated` -- a network client has no UI state and must not be
/// pinned to the main actor (whether by an explicit annotation or a
/// project's default-actor-isolation build setting); see
/// `KeychainStore`/`APIModels.swift` for the same rationale.
nonisolated public final class APIClient {
    public weak var tokenProvider: AuthTokenProviding?
    public let baseURL: URL

    private let session: URLSession
    private let decoder: JSONDecoder
    private let encoder: JSONEncoder

    public init(baseURL: URL = AppConfig.apiBaseURL, session: URLSession = .shared) {
        self.baseURL = baseURL
        self.session = session
        self.decoder = JSONDecoder()
        self.encoder = JSONEncoder()
    }

    /// Exposes the current bearer token for callers that need to authenticate
    /// something other than an `APIClient.request` call -- today just
    /// `LiveSessionSocket`'s `?token=` query param (see its doc comment for
    /// why the WS handshake can't just reuse an `Authorization` header the
    /// way REST calls do).
    public func currentAccessToken() async -> String? {
        await tokenProvider?.currentAccessToken()
    }

    // MARK: - No request body

    public func request<Response: Decodable>(
        _ path: String,
        method: HTTPMethod = .get,
        query: [String: String?] = [:],
        authenticated: Bool = true,
        attachTokenIfAvailable: Bool = false,
        idempotencyKey: String? = nil
    ) async throws -> Response {
        let data = try await requestRaw(
            path, method: method, query: query, bodyData: nil,
            authenticated: authenticated, attachTokenIfAvailable: attachTokenIfAvailable,
            idempotencyKey: idempotencyKey
        )
        return try decode(Response.self, from: data)
    }

    /// For endpoints with no response body (e.g. `DELETE /v1/methods/{id}` -> 204).
    public func requestNoContent(
        _ path: String,
        method: HTTPMethod = .get,
        query: [String: String?] = [:],
        authenticated: Bool = true,
        idempotencyKey: String? = nil
    ) async throws {
        _ = try await requestRaw(
            path, method: method, query: query, bodyData: nil,
            authenticated: authenticated, idempotencyKey: idempotencyKey
        )
    }

    // MARK: - JSON request body

    /// - Parameter idempotencyKey: Required by payment-api for money-moving
    ///   / session-starting calls (`POST /v1/sessions/authorize`,
    ///   `/v1/sessions/{id}/stop`, ad-hoc `/pay`) -- see
    ///   app/api/idempotency.py. Pass a fresh UUID per LOGICAL user action
    ///   (generate it once per tap, reuse it across automatic retries of
    ///   that same tap).
    public func request<Body: Encodable, Response: Decodable>(
        _ path: String,
        method: HTTPMethod = .post,
        body: Body,
        query: [String: String?] = [:],
        authenticated: Bool = true,
        idempotencyKey: String? = nil
    ) async throws -> Response {
        let bodyData: Data
        do {
            bodyData = try encoder.encode(body)
        } catch {
            throw APIError.decoding(error)
        }
        let data = try await requestRaw(
            path, method: method, query: query, bodyData: bodyData,
            authenticated: authenticated, idempotencyKey: idempotencyKey
        )
        return try decode(Response.self, from: data)
    }

    public func requestNoContent<Body: Encodable>(
        _ path: String,
        method: HTTPMethod = .post,
        body: Body,
        query: [String: String?] = [:],
        authenticated: Bool = true,
        idempotencyKey: String? = nil
    ) async throws {
        let bodyData: Data
        do {
            bodyData = try encoder.encode(body)
        } catch {
            throw APIError.decoding(error)
        }
        _ = try await requestRaw(
            path, method: method, query: query, bodyData: bodyData,
            authenticated: authenticated, idempotencyKey: idempotencyKey
        )
    }

    // MARK: - Core

    private func decode<Response: Decodable>(_ type: Response.Type, from data: Data) throws -> Response {
        do {
            return try decoder.decode(type, from: data)
        } catch let decodeError {
            throw APIError.decoding(decodeError)
        }
    }

    private func requestRaw(
        _ path: String,
        method: HTTPMethod,
        query: [String: String?],
        bodyData: Data?,
        authenticated: Bool,
        // Opportunistic auth (2026-09-27): for endpoints that must stay
        // reachable with NO token at all (anonymous discovery, e.g.
        // `stationDetail`) but should be personalized when the caller IS
        // signed in -- attaches the bearer token if one is available,
        // WITHOUT the `authenticated: true` behavior of throwing
        // `.unauthorized` when there isn't one, and without the 401
        // refresh-then-retry dance below (this path is never expected to
        // 401 for auth reasons, since the backend never requires the
        // token here -- see `routes_discovery.py::get_current_user_optional`).
        // Ignored when `authenticated` is already true.
        attachTokenIfAvailable: Bool = false,
        idempotencyKey: String?,
        isRetryAfterRefresh: Bool = false
    ) async throws -> Data {
        var request = try buildRequest(path: path, method: method, query: query, bodyData: bodyData)

        if authenticated {
            guard let token = await tokenProvider?.currentAccessToken() else {
                throw APIError.unauthorized
            }
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        } else if attachTokenIfAvailable, let token = await freshAccessTokenForOptionalAuth() {
            // Discovery stays 200 when this token is missing or rejected, and
            // the server then returns only public chargers. Refresh an
            // expired access token first so an employee is not silently
            // treated as signed out. A failed refresh does not sign them
            // out: the public list is still a valid map.
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let idempotencyKey {
            request.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key")
        }

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw APIError.transport(error)
        }

        guard let http = response as? HTTPURLResponse else {
            throw APIError.invalidResponse
        }

        if http.statusCode == 401 && authenticated && !isRetryAfterRefresh {
            if let newToken = await tokenProvider?.refreshAccessToken() {
                var retried = try buildRequest(path: path, method: method, query: query, bodyData: bodyData)
                retried.setValue("Bearer \(newToken)", forHTTPHeaderField: "Authorization")
                if let idempotencyKey {
                    retried.setValue(idempotencyKey, forHTTPHeaderField: "Idempotency-Key")
                }
                return try await requestRaw(
                    path, method: method, query: query, bodyData: bodyData,
                    authenticated: authenticated, idempotencyKey: idempotencyKey,
                    isRetryAfterRefresh: true
                )
            }
            await tokenProvider?.handleSessionExpired()
            throw APIError.unauthorized
        }

        guard (200..<300).contains(http.statusCode) else {
            if let envelope = try? decoder.decode(APIErrorEnvelope.self, from: data) {
                throw APIError.api(status: http.statusCode, code: envelope.error.code,
                                   message: envelope.error.message, details: envelope.error.details)
            }
            throw APIError.api(status: http.statusCode, code: "unknown_error",
                               message: "Request failed with status \(http.statusCode).", details: nil)
        }

        return data
    }

    /// Access token to attach on an optional-auth call (`GET /v1/stations`).
    /// Nil means "browse as signed out".
    private func freshAccessTokenForOptionalAuth() async -> String? {
        guard let current = await tokenProvider?.currentAccessToken() else { return nil }
        guard AccessTokenExpiry.isExpired(current) else { return current }
        return await tokenProvider?.refreshAccessToken()
    }

    private func buildRequest(
        path: String, method: HTTPMethod, query: [String: String?], bodyData: Data?
    ) throws -> URLRequest {
        var components = URLComponents(url: baseURL.appendingPathComponent(path), resolvingAgainstBaseURL: false)
        let items = query.compactMap { key, value -> URLQueryItem? in
            guard let value else { return nil }
            return URLQueryItem(name: key, value: value)
        }
        if !items.isEmpty { components?.queryItems = items }
        guard let url = components?.url else { throw APIError.invalidResponse }

        var request = URLRequest(url: url)
        request.httpMethod = method.rawValue
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let bodyData {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = bodyData
        }
        return request
    }
}

/// `exp` on a Supabase access token. A token we cannot read is treated as
/// still usable; the server, not this check, is the authority.
enum AccessTokenExpiry {
    static func isExpired(_ token: String, skew: TimeInterval = 60) -> Bool {
        let parts = token.split(separator: ".")
        guard parts.count >= 2 else { return false }
        var base64 = String(parts[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = base64.count % 4
        if remainder > 0 {
            base64 += String(repeating: "=", count: 4 - remainder)
        }
        guard let data = Data(base64Encoded: base64),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return false
        }
        let exp: TimeInterval?
        if let number = json["exp"] as? TimeInterval {
            exp = number
        } else if let number = json["exp"] as? Int {
            exp = TimeInterval(number)
        } else {
            exp = nil
        }
        guard let exp else { return false }
        return exp <= Date().timeIntervalSince1970 + skew
    }
}

/// Convenience for calls with neither a request body nor a decoded response
/// (none needed today, but keeps the generic-inference story simple if one
/// shows up).
nonisolated public struct EmptyBody: Encodable, Sendable {}
nonisolated public struct EmptyResponse: Decodable, Sendable {}
