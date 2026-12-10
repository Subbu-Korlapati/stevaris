import Foundation
import Security

/// Minimal Keychain wrapper for the access/refresh token pair. No third-party
/// dependency -- this app stores exactly one small Codable value, which
/// doesn't warrant pulling in a wrapper library.
///
/// `nonisolated` -- the underlying `Security` framework calls are
/// synchronous and thread-safe from any context; this must NOT inherit
/// MainActor isolation (whether from an explicit annotation or an Xcode
/// project's default-actor-isolation setting), or referencing `.shared` as
/// a default parameter value elsewhere (e.g. `AuthManager.init`) fails to
/// compile with "main actor-isolated static property 'shared' can not be
/// referenced from a nonisolated context".
nonisolated public final class KeychainStore {
    public static let shared = KeychainStore()

    private let service: String
    private let account = "stevaris.session"

    public init(service: String = AppConfig.bundleIdentifier) {
        self.service = service
    }

    public func save<T: Codable>(_ value: T) throws {
        let data = try JSONEncoder().encode(value)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        // Overwrite semantics: delete-then-add rather than SecItemUpdate, so
        // a value written with a different (or first-time) accessibility
        // attribute doesn't fail with errSecItemNotFound from an update path.
        SecItemDelete(query as CFDictionary)

        var attributes = query
        attributes[kSecValueData as String] = data
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw KeychainError.unhandled(status)
        }
    }

    public func load<T: Codable>(_ type: T.Type) -> T? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    public func clear() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}

nonisolated public enum KeychainError: Error {
    case unhandled(OSStatus)
}

/// What's actually persisted -- deliberately just the two opaque GoTrue
/// tokens (see app/api/routes_auth.py::_shape), never the password.
nonisolated public struct StoredSession: Codable, Sendable, Equatable {
    public let accessToken: String
    public let refreshToken: String

    public init(accessToken: String, refreshToken: String) {
        self.accessToken = accessToken
        self.refreshToken = refreshToken
    }
}
