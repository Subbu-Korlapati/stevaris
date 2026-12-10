import SwiftUI

/// Maps `Station.liveStatus`/OCPP `ChargePointStatus` (`ocpp_cpo_dev`'s
/// StatusNotification vocabulary -- "Available", "Preparing", "Charging",
/// "SuspendedEV", "SuspendedEVSE", "Finishing", "Reserved", "Unavailable",
/// "Faulted") to a driver-facing label + semantic color, in ONE place.
///
/// This replaces two previously-DUPLICATED, and subtly WRONG, inline
/// switches (`DiscoverMapView`'s `StationPin`/`StationSummaryChip`) that
/// matched against `"available"`/`"occupied"` -- lowercase strings that
/// never actually occur in a real backend response (the real values are
/// capitalized OCPP status strings, and there is no `"occupied"` OCPP
/// status at all), so every station was silently falling through to the
/// catch-all "unknown" gray pin. Case-insensitive matching against the
/// real vocabulary below fixes that same bug everywhere it was showing up,
/// not just in the one new call site (the pre-navigation confirmation
/// dialog) that prompted writing this.
nonisolated public enum StationAvailability {
    case available
    case preparing
    case inUse
    /// OCPP "Finishing" -- the transaction has already stopped but the
    /// connector is still occupied (e.g. the EV hasn't been unplugged yet).
    /// Deliberately its OWN case rather than folded into `.preparing`: the
    /// two sit at opposite ends of a session (about to start vs. just
    /// ended), and a driver navigating to a charger mid-`Finishing` should
    /// not be told "Preparing" as if a *new* session is about to begin.
    case finishing
    /// OCPP "Reserved" -- held for someone else, not a walk-up-and-charge
    /// case either, so it gets its own label rather than reusing
    /// `.preparing`'s (which would wrongly imply it's about to free up on
    /// its own).
    case reserved
    case unavailable
    /// NOT an OCPP `ChargePointStatus` -- the backend synthesises
    /// `live_status: "Offline"` when the charger is off the network
    /// (`payment.charger_catalog.connectivity_status`, migration 0038).
    ///
    /// Its own case rather than folded into `.unavailable`, because the two
    /// mean different things to a driver deciding whether to drive there:
    /// OCPP Unavailable/Faulted is a charger that is present and telling us
    /// it's out of service, while `.offline` is a charger we simply cannot
    /// reach -- it may well be fine, or the site may have lost power/network.
    ///
    /// Exists because the backend previously had NO way to express this: OCPP
    /// has no disconnect message, so `live_status` froze on whatever a charger
    /// last reported. `STV_761206344P` was served as "Available now" for ~24h
    /// after it dropped off the network, complete with an enabled "Start
    /// charging" button.
    case offline
    case unknown

    public init(liveStatus: String?) {
        switch (liveStatus ?? "").lowercased() {
        case "available":
            self = .available
        case "preparing":
            self = .preparing
        case "charging", "suspendedev", "suspendedevse":
            self = .inUse
        case "finishing":
            self = .finishing
        case "reserved":
            self = .reserved
        case "unavailable", "faulted":
            self = .unavailable
        case "offline":
            self = .offline
        default:
            self = .unknown
        }
    }

    /// Resolve from a station's full connectivity block rather than the
    /// status label alone, preferring the explicit `is_online` flag when the
    /// backend sends one.
    ///
    /// `live_status` already carries `"Offline"` for an unreachable charger,
    /// so this agrees with `init(liveStatus:)` in every normal case. It
    /// matters when a response is served by an older backend that hasn't
    /// been updated to subordinate `live_status` to connectivity but does
    /// expose `is_online` -- the flag is then the only correct signal, and a
    /// naive read of `live_status` would show the stale "Available now".
    public init(liveStatus: String?, isOnline: Bool?) {
        if isOnline == false {
            self = .offline
        } else {
            self.init(liveStatus: liveStatus)
        }
    }

    /// Short, driver-facing label -- e.g. for the pre-navigation
    /// confirmation dialog (`StationDetailView`) or a map pin's caption.
    public var label: String {
        switch self {
        case .available: return "Available now"
        case .preparing: return "Preparing"
        case .inUse: return "In use"
        case .finishing: return "Finishing up"
        case .reserved: return "Reserved"
        case .unavailable: return "Unavailable"
        case .offline: return "Offline"
        case .unknown: return "Status unknown"
        }
    }

    /// Secondary, explanatory line for the states where the short `label`
    /// alone would leave a driver guessing what to do -- `.offline` in
    /// particular reads as a defect ("is the app broken?") without it.
    public var detail: String? {
        switch self {
        case .offline:
            return "This charger isn't connected to the network right now, "
                 + "so a session can't be started."
        case .unavailable:
            return "This charger has reported itself out of service."
        default:
            return nil
        }
    }

    public var color: Color {
        switch self {
        // `.preparing` reads as success, not warning, now that it
        // `allowsNewSession` -- an orange/warning tint would wrongly signal
        // "wait" for a connector that's actually immediately startable.
        case .available, .preparing: return AppTheme.Colors.success
        case .inUse, .finishing, .reserved: return AppTheme.Colors.warning
        case .unavailable: return AppTheme.Colors.danger
        // Grey, not red: `.offline` is "we can't reach it", which is not the
        // same claim as `.unavailable`'s "it told us it's broken". A red pin
        // would over-state what we actually know.
        case .offline: return .gray
        case .unknown: return .gray
        }
    }

    /// Whether it's reasonable to invite a driver to START a NEW session on
    /// this charger right now (`StationDetailView`'s "Start charging" CTA).
    /// `.inUse`/`.finishing`/`.reserved`/`.unavailable` mean the connector is
    /// already occupied/reserved/faulted by *someone* -- tapping through
    /// would only place a real Stripe hold that the charger is essentially
    /// certain to reject a moment later (the payment backend enforces the
    /// same rule server-side, in
    /// `authorization_service._ensure_charger_available`, as defense in
    /// depth -- this is purely about not showing a misleading CTA in the
    /// meantime).
    ///
    /// `.preparing` is deliberately treated as ALLOWED, same as
    /// `.available`: per the OCPP vocabulary, Preparing means the connector
    /// is READY and waiting for a StartTransaction trigger (e.g. the cable
    /// is plugged in but no idTag has been presented yet) -- exactly the
    /// state our own "tap Start" flow is meant to act on, not a sign
    /// someone else has already claimed it (that's what `.reserved` is
    /// for). Blocking it would break the single most common real flow --
    /// plug in the cable, THEN open the app and tap Start. Mirrors the
    /// backend's own `_BLOCKING_LIVE_STATUSES`, which excludes "preparing"
    /// for the same reason.
    ///
    /// `.unknown` is likewise treated as allowed: no live status yet
    /// (brand new charger, or a StatusNotification simply hasn't landed)
    /// should not itself block a charge -- the backend guard is the actual
    /// source of truth and is equally permissive for the same reason.
    ///
    /// `.offline` is BLOCKED, and unlike `.finishing` it gets no staleness
    /// or session-ownership escape hatch (see `StationStartCTA`). Those
    /// exist to un-stick a charger that is present but under-reporting,
    /// where letting the driver try anyway is a reasonable bet. A charger
    /// that isn't connected can't be started by trying harder -- it would
    /// only place a real Stripe hold against a guaranteed-failed start,
    /// which is exactly what the backend now refuses with a 409.
    public var allowsNewSession: Bool {
        switch self {
        case .available, .unknown, .preparing: return true
        case .inUse, .finishing, .reserved, .unavailable, .offline: return false
        }
    }
}
