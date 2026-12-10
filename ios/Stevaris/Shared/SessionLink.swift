import Foundation

/// `stevaris://session?intent_id=…&charge_point_identifier=…` — the URL a
/// Live Activity tap and a charging-alert tap both turn into "open this
/// session". Distinct from `stevaris://auth-callback`, which carries the
/// sign-in token pair in the fragment and must not be parsed as a session.
///
/// `nonisolated` for the same reason as the other Shared types: the widget
/// extension and the app both compile this file.
nonisolated public struct SessionOpenRequest: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let intentId: String
    public let chargePointIdentifier: String?
    public let connectorId: Int?

    public init(id: UUID = UUID(), intentId: String, chargePointIdentifier: String?, connectorId: Int?) {
        self.id = id
        self.intentId = intentId
        self.chargePointIdentifier = chargePointIdentifier
        self.connectorId = connectorId
    }
}

nonisolated public enum SessionLink {
    public static func url(intentId: String, chargePointIdentifier: String, connectorId: Int? = nil) -> URL? {
        var components = URLComponents()
        components.scheme = "stevaris"
        components.host = "session"
        var items = [
            URLQueryItem(name: "intent_id", value: intentId),
            URLQueryItem(name: "charge_point_identifier", value: chargePointIdentifier),
        ]
        if let connectorId {
            items.append(URLQueryItem(name: "connector_id", value: String(connectorId)))
        }
        components.queryItems = items
        return components.url
    }

    public static func parse(url: URL) -> SessionOpenRequest? {
        guard url.scheme == "stevaris", url.host == "session" else { return nil }
        var values: [String: String] = [:]
        for item in URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [] {
            if let value = item.value { values[item.name] = value }
        }
        return parse(values: values)
    }

    /// Alert pushes put `payment_intent_id` at the top level of the APNs
    /// payload (`push_service._send_alert`'s `custom` dict). Live Activity
    /// taps arrive as a URL instead, via `SessionLink.url`.
    public static func parse(userInfo: [AnyHashable: Any]) -> SessionOpenRequest? {
        var values: [String: String] = [:]
        for (key, value) in userInfo {
            guard let name = key as? String else { continue }
            if let string = value as? String {
                values[name] = string
            } else if let number = value as? Int {
                values[name] = String(number)
            } else if let number = value as? NSNumber {
                values[name] = number.stringValue
            }
        }
        return parse(values: values)
    }

    private static func parse(values: [String: String]) -> SessionOpenRequest? {
        let intentId = values["intent_id"] ?? values["payment_intent_id"]
        guard let intentId, !intentId.isEmpty else { return nil }
        return SessionOpenRequest(
            intentId: intentId,
            chargePointIdentifier: values["charge_point_identifier"],
            connectorId: values["connector_id"].flatMap(Int.init)
        )
    }
}
