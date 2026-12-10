import Foundation

/// What `StationDetailView`'s primary button should show/do, given the
/// SELECTED connector's live status (and its own reported age), and
/// whatever session THIS app most recently ran on this exact
/// charger+connector (`ActiveSessionStore`), if any.
///
/// Mirrors TWO distinct backend allowances in
/// `authorization_service._ensure_charger_available`, checked in the same
/// order the backend checks them (both scoped to "Finishing" ONLY --
/// "Preparing" is never blocking at all any more, on either side; see
/// `StationAvailability.allowsNewSession`):
///   1. `_is_stale_transient_status` -- a Finishing report older than
///      `connector_status_stale_after_minutes` (server default 10 min)
///      almost certainly means the charger simply failed to send its
///      follow-up StatusNotification (the "STV_761206344P stuck in
///      Finishing" incident this exists to route around) -- so ANYONE may
///      start a new session, not just the previous customer. Before this
///      case existed, a stuck charger's "Finishing up" button stayed
///      disabled forever client-side even once the backend itself would
///      already accept a fresh authorize call.
///   2. `_is_same_customers_recent_session` -- while a connector this app
///      just used is still FRESH (non-stale) Finishing, the SAME customer
///      may start a brand-new session right away (e.g. the cable is still
///      plugged in) rather than being routed back to the OLD, finishing-up
///      one.
/// Everyone else, on a still-fresh report, sees the ordinary blocked
/// "Finishing up" state (`StationAvailability.label`).
nonisolated public enum StationStartCTA: Equatable {
    /// Own session, but genuinely still charging (or otherwise not in the
    /// Finishing wrap-up window) -- go back to it, don't offer a second one
    /// on top of an active charge.
    case viewActiveSession(ActiveSessionRef)
    /// Own session is in the (still-fresh) Finishing wrap-up window --
    /// start a NEW session on this same connector instead of viewing the
    /// old one.
    case startAnotherSession
    /// No session ownership in play here -- the ordinary, pre-existing
    /// "Start charging"/blocked-with-status-label behavior. This is also
    /// where Preparing always ends up (`blocked: false`, same as
    /// Available), and where a Finishing report goes once it's stale,
    /// regardless of whose session it was.
    case ordinary(blocked: Bool, blockedLabel: String)

    /// MUST be kept in sync with the backend's own
    /// `Settings.connector_status_stale_after_minutes` (`app/config.py`,
    /// env `CONNECTOR_STATUS_STALE_MINUTES`, default 10) -- this is a
    /// client-side UX mirror of that server-side allowance, not a second
    /// source of truth; the backend guard is what actually decides whether
    /// an authorize call succeeds either way.
    static let staleAfterMinutes: TimeInterval = 10

    /// - Parameters:
    ///   - resumableRef: This app's own `ActiveSessionStore` pointer, already
    ///     filtered to this exact charger+connector by the caller (see
    ///     `StationDetailView.resumableSessionRef(for:)`) -- `nil` means no
    ///     session-ownership signal applies here at all.
    ///   - availability: The SELECTED connector's own resolved availability
    ///     (`StationDetailView.connectorAvailability(for:station:)`).
    ///   - statusAt: That SAME connector's own reported-at timestamp
    ///     (`StationDetailView.connectorAvailabilityTimestamp(for:station:)`)
    ///     -- `nil`/unparseable fails CLOSED (treated as NOT stale, i.e.
    ///     still blocking), same posture as the backend's own
    ///     `_is_stale_transient_status`.
    public static func resolve(
        resumableRef: ActiveSessionRef?,
        availability: StationAvailability,
        statusAt: String? = nil,
        now: Date = Date()
    ) -> StationStartCTA {
        // "Preparing" is deliberately NOT transient here -- it already
        // `allowsNewSession` unconditionally (see `StationAvailability`),
        // so it falls straight into the `.ordinary`/`.viewActiveSession`
        // branches below exactly like `.available`/`.unknown` do, with no
        // staleness or ownership check needed.
        let isTransient: Bool
        switch availability {
        case .finishing:
            isTransient = true
        default:
            isTransient = false
        }

        if isTransient && isStale(statusAt, now: now) {
            return .ordinary(blocked: false, blockedLabel: availability.label)
        }
        guard let ref = resumableRef else {
            return .ordinary(blocked: !availability.allowsNewSession, blockedLabel: availability.label)
        }
        return isTransient ? .startAnotherSession : .viewActiveSession(ref)
    }

    /// Fails CLOSED (never stale) on a missing/unparseable timestamp --
    /// mirrors `authorization_service._is_stale_transient_status`'s own
    /// posture: staleness is an extra ALLOWANCE on top of the normal block,
    /// not something a malformed value should be able to bypass.
    static func isStale(_ statusAt: String?, now: Date) -> Bool {
        guard let date = parseDate(statusAt) else { return false }
        return now.timeIntervalSince(date) > staleAfterMinutes * 60
    }

    private static func parseDate(_ value: String?) -> Date? {
        guard let value else { return nil }
        let withFractionalSeconds = ISO8601DateFormatter()
        withFractionalSeconds.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFractionalSeconds.date(from: value) { return date }
        return ISO8601DateFormatter().date(from: value)
    }

    public var label: String {
        switch self {
        case .viewActiveSession:
            return "View active session"
        case .startAnotherSession:
            return "Start another session"
        case .ordinary(let blocked, let blockedLabel):
            return blocked ? blockedLabel : "Start charging"
        }
    }

    public var isBlocked: Bool {
        if case .ordinary(let blocked, _) = self {
            return blocked
        }
        return false
    }
}
