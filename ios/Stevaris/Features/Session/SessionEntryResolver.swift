import Foundation

/// What to do when a session screen appears again (tab change, returning
/// from a notification, or the view being recreated). Pure so the two
/// reported paths — a brief Pay & charge flash, and staying on that screen
/// until "View active session" — can be locked in without a UI harness.
nonisolated public enum SessionEntry: Equatable, Sendable {
    /// No session yet. Fetch a quote.
    case loadEstimate
    /// This charger already has a non-terminal session. Attach to it.
    case resume(intentId: String)
    /// The screen is already showing the right phase. Do not reset it.
    case keep
}

nonisolated public enum SessionEntryResolver {
    public enum PhaseKind: Equatable, Sendable {
        case estimating
        case reviewing
        case authorizing
        case confirmingPayment
        case active
        case stopping
        case finished
        case failed
    }

    public static func resolve(
        phase: PhaseKind,
        chargePointIdentifier: String,
        connectorId: Int?,
        stored: ActiveSessionRef?,
        pollingIntentId: String?,
        pollLoopRunning: Bool
    ) -> SessionEntry {
        // A hold or the Apple Pay sheet is in flight. Reloading the quote
        // here is what dismissed that step when the view reappeared.
        switch phase {
        case .authorizing, .confirmingPayment, .finished:
            return .keep
        default:
            break
        }
        if let stored, stored.matches(chargePointIdentifier: chargePointIdentifier, connectorId: connectorId) {
            // Already polling this exact session. Starting again cancels the
            // in-flight status request, and that cancellation was being shown
            // as the word "cancelled".
            if pollLoopRunning, pollingIntentId == stored.intentId {
                return .keep
            }
            return .resume(intentId: stored.intentId)
        }
        // A quote already on screen must stay there across a tab change.
        // Reloading it is the "Getting a quote…" / Pay & charge flash.
        if phase == .estimating {
            return .loadEstimate
        }
        return .keep
    }
}
