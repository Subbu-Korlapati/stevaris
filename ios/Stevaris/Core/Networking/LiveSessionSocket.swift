import Foundation

/// One snapshot pushed by `WS /v1/sessions/{id}/live`
/// (app/api/routes_sessions.py::live_session, sourced from the settlement
/// worker's Redis `live:session:{intent_id}` key). The exact payload shape
/// is whatever the settlement worker last wrote there -- decoded
/// permissively since this is the highest-churn wire format in the API
/// (no Pydantic model backs it on the wire today).
nonisolated public struct LiveSessionSnapshot: Codable, Sendable, Equatable {
    public let intentId: String?
    public let status: String?
    public let state: String?
    public let energyKwh: Double?
    public let powerKw: Double?
    public let runningCost: Int?
    public let currency: String?

    enum CodingKeys: String, CodingKey {
        case intentId = "intent_id"
        case status, state
        case energyKwh = "energy_kwh"
        case powerKw = "power_kw"
        case runningCost = "running_cost"
        case currency
    }
}

/// Streams `LiveSessionSnapshot`s for one payment intent over the
/// authenticated WebSocket the backend exposes at
/// `/v1/sessions/{intent_id}/live`. The server closes the socket once the
/// session reaches a terminal state (see live_session's break conditions) --
/// callers should observe `AsyncThrowingStream`'s natural termination as
/// "session finished", not as an error to retry.
///
/// `nonisolated` -- see `APIClient`'s doc comment; a WebSocket client has
/// no UI state and must not be pinned to the main actor.
nonisolated public final class LiveSessionSocket {
    private var task: URLSessionWebSocketTask?
    private let session: URLSession
    private let decoder = JSONDecoder()

    public init(session: URLSession = .shared) {
        self.session = session
    }

    /// The backend authenticates the WS handshake via a `?token=` query
    /// param (see `_authenticate_ws` in routes_sessions.py) since browsers'
    /// `WebSocket` API can't set an `Authorization` header -- `URLSession`
    /// *can*, but we match the query-param form here so the same URL works
    /// from a plain browser deep link too (e.g. a shared "watch my session"
    /// link), and so a token refresh mid-session doesn't require tearing
    /// down and re-authenticating the socket differently than a web client would.
    public func connect(intentId: String, accessToken: String, baseURL: URL = AppConfig.apiBaseURL) -> AsyncThrowingStream<LiveSessionSnapshot, Error> {
        AsyncThrowingStream { continuation in
            var components = URLComponents(url: baseURL.appendingPathComponent("/v1/sessions/\(intentId)/live"), resolvingAgainstBaseURL: false)
            let isHTTPS = components?.scheme == "https"
            components?.scheme = isHTTPS ? "wss" : "ws"
            components?.queryItems = [URLQueryItem(name: "token", value: accessToken)]
            guard let url = components?.url else {
                continuation.finish(throwing: APIError.invalidResponse)
                return
            }

            let task = session.webSocketTask(with: url)
            self.task = task
            task.resume()

            Task {
                await self.receiveLoop(task: task, continuation: continuation)
            }

            continuation.onTermination = { [weak task] _ in
                task?.cancel(with: .goingAway, reason: nil)
            }
        }
    }

    private func receiveLoop(
        task: URLSessionWebSocketTask,
        continuation: AsyncThrowingStream<LiveSessionSnapshot, Error>.Continuation
    ) async {
        while true {
            do {
                let message = try await task.receive()
                switch message {
                case .string(let text):
                    if let data = text.data(using: .utf8),
                       let snapshot = try? decoder.decode(LiveSessionSnapshot.self, from: data) {
                        continuation.yield(snapshot)
                    }
                case .data(let data):
                    if let snapshot = try? decoder.decode(LiveSessionSnapshot.self, from: data) {
                        continuation.yield(snapshot)
                    }
                @unknown default:
                    break
                }
            } catch {
                // The backend closes the socket itself once the session
                // reaches a terminal state (live_session's `break`
                // conditions) -- that surfaces here as `receive()` throwing,
                // but a clean/expected close code means "session finished",
                // not a transport failure worth surfacing as an error.
                let closeCode = task.closeCode
                if closeCode == .normalClosure || closeCode == .goingAway {
                    continuation.finish()
                } else {
                    continuation.finish(throwing: error)
                }
                return
            }
        }
    }

    public func disconnect() {
        task?.cancel(with: .goingAway, reason: nil)
        task = nil
    }
}
