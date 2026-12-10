import Foundation

/// Every error this app surfaces from the network layer. `.api` wraps
/// payment-api's stable `{"error": {"code","message","details"}}` envelope
/// (see app/api/errors.py::_envelope) -- UI code should switch on
/// `APIError.code` for known codes (e.g. "payment_required", "rate_limited")
/// rather than pattern-matching human-readable `message` strings.
///
/// `nonisolated` -- thrown across `APIClient`'s nonisolated async calls and
/// embeds `JSONValue` (see `APIModels.swift`'s file header for why plain
/// Sendable payload types must never inherit MainActor isolation from a
/// project's default-actor-isolation setting).
nonisolated public enum APIError: Error, LocalizedError, Sendable {
    case api(status: Int, code: String, message: String, details: JSONValue?)
    case unauthorized
    case decoding(Error)
    case transport(Error)
    case invalidResponse

    public var errorDescription: String? {
        switch self {
        case .api(_, _, let message, _): return message
        case .unauthorized: return "Your session has expired. Please log in again."
        case .decoding: return "The server returned an unexpected response."
        case .transport(let e): return e.localizedDescription
        case .invalidResponse: return "The server returned an unexpected response."
        }
    }

    /// Stable machine-readable code from the backend envelope, when present.
    /// See `_STATUS_CODE` in app/api/errors.py for the full known set
    /// (e.g. "payment_required", "rate_limited", "validation_error").
    public var code: String? {
        if case .api(_, let code, _, _) = self { return code }
        return nil
    }

    public var httpStatus: Int? {
        if case .api(let status, _, _, _) = self { return status }
        return nil
    }
}

public extension Error {
    /// The caller aborted this request — tab change, a newer poll replacing
    /// this one, or the app suspending the task. iOS surfaces that as
    /// `URLError.cancelled`, and `APIClient` wraps it as `.transport`, whose
    /// `localizedDescription` is the literal word "cancelled".
    ///
    /// That word is not a payment-intent status. `SessionStateMachine` renders
    /// a real `canceled` intent as "Session canceled". Matching on the message
    /// string would hide a genuine API error that happened to say "cancelled".
    var isRequestCancellation: Bool {
        RequestCancellation.matches(self)
    }

    /// The phone's path to the API dropped for a moment. iOS reports that as
    /// "The network connection was lost." The charger session is unchanged.
    /// An active-session poll must keep the charging screen and try again.
    var isTransientConnection: Bool {
        TransientConnection.matches(self)
    }
}

public enum RequestCancellation {
    public static func matches(_ error: Error) -> Bool {
        if error is CancellationError { return true }
        if let urlError = error as? URLError, urlError.code == .cancelled { return true }
        if let apiError = error as? APIError, case .transport(let underlying) = apiError {
            return matches(underlying)
        }
        let nsError = error as NSError
        return nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled
    }
}

public enum TransientConnection {
    public static func matches(_ error: Error) -> Bool {
        if let apiError = error as? APIError, case .transport(let underlying) = apiError {
            return matches(underlying)
        }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .networkConnectionLost, .notConnectedToInternet, .timedOut,
                 .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed,
                 .internationalRoamingOff, .dataNotAllowed, .callIsActive,
                 .secureConnectionFailed, .cannotLoadFromNetwork:
                return true
            default:
                return false
            }
        }
        let nsError = error as NSError
        guard nsError.domain == NSURLErrorDomain else { return false }
        return matches(URLError(_nsError: nsError))
    }
}
