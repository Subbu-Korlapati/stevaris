import Foundation

/// The minimum needed to resume monitoring an authorized/active session
/// after the app is killed or the phone restarts mid-charge (plan §4's
/// "app closed/phone died" failure case). Deliberately NOT a cache of
/// `SessionStatus` itself -- a persisted money/energy state could be stale
/// or simply wrong by the time the app relaunches; `SessionViewModel.resume`
/// always re-fetches fresh truth from the API using just this pointer.
nonisolated public struct ActiveSessionRef: Codable, Sendable, Hashable {
    public let intentId: String
    public let chargePointIdentifier: String
    public let connectorId: Int?

    public init(intentId: String, chargePointIdentifier: String, connectorId: Int?) {
        self.intentId = intentId
        self.chargePointIdentifier = chargePointIdentifier
        self.connectorId = connectorId
    }

    /// Same rule `StationDetailView` uses before it offers "View active
    /// session": this charger, and this connector when both sides named one.
    /// A stored ref with no connector still matches, so older saves keep working.
    public func matches(chargePointIdentifier: String, connectorId: Int?) -> Bool {
        self.chargePointIdentifier == chargePointIdentifier
            && (self.connectorId == nil || connectorId == nil || self.connectorId == connectorId)
    }
}

/// `UserDefaults`-backed, not Keychain -- this is a display/routing hint
/// (which session to ask about), not a credential, so it doesn't need
/// Keychain's stronger protection or its survive-past-reinstall behavior.
///
/// `nonisolated` -- see `KeychainStore`'s doc comment for why plain,
/// non-UI singletons must not inherit MainActor isolation.
nonisolated public final class ActiveSessionStore {
    public static let shared = ActiveSessionStore()

    private let key = "stevaris.active_session"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func save(_ ref: ActiveSessionRef) {
        guard let data = try? JSONEncoder().encode(ref) else { return }
        defaults.set(data, forKey: key)
    }

    public func load() -> ActiveSessionRef? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(ActiveSessionRef.self, from: data)
    }

    public func clear() {
        defaults.removeObject(forKey: key)
    }
}
