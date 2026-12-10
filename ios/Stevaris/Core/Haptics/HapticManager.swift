import UIKit

/// Centralized `UIFeedbackGenerator` wrapper -- the single place Stevaris
/// triggers haptics from, mirroring `PushManager.shared`/`KeychainStore.shared`'s
/// singleton convention (Core/Push/PushManager.swift, Core/Auth/KeychainStore.swift)
/// rather than every Feature view constructing its own generator ad hoc.
///
/// One instance per generator "kind" is reused across calls (rather than
/// created fresh each time) since `prepare()`-ing a generator right before
/// use measurably reduces the latency of the actual haptic -- see each
/// method's `prepare()` call below.
///
/// `@MainActor` -- `UIFeedbackGenerator` subclasses are UIKit main-thread
/// types; every call site here is already on the main actor (SwiftUI view
/// code / `@MainActor` view models), so this never needs an explicit hop.
@MainActor
public final class HapticManager {
    public static let shared = HapticManager()

    private let notification = UINotificationFeedbackGenerator()
    private let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private let mediumImpact = UIImpactFeedbackGenerator(style: .medium)
    private let selection = UISelectionFeedbackGenerator()

    private init() {}

    /// A positive/successful outcome -- e.g. charging confirmed, payment
    /// captured, a saved card added or set as default.
    public func success() {
        notification.prepare()
        notification.notificationOccurred(.success)
    }

    /// Something needs the user's attention but isn't a hard failure --
    /// e.g. a session paused, or a payment that needs an updated card.
    public func warning() {
        notification.prepare()
        notification.notificationOccurred(.warning)
    }

    /// A hard failure -- e.g. the charger never confirmed start, or a
    /// generic session/API error.
    public func error() {
        notification.prepare()
        notification.notificationOccurred(.error)
    }

    /// A light, everyday confirmation that a tap registered -- primary CTAs
    /// (Start/Stop charging, Navigate) and destructive confirmations.
    public func tap() {
        lightImpact.prepare()
        lightImpact.impactOccurred()
    }

    /// A firmer confirmation for a more consequential action than `tap()`
    /// -- e.g. arriving at a charger (Arrival Mode auto-trigger).
    public func impact() {
        mediumImpact.prepare()
        mediumImpact.impactOccurred()
    }

    /// Picking between discrete options -- e.g. choosing a map provider or
    /// switching the preferred payment method.
    public func select() {
        selection.prepare()
        selection.selectionChanged()
    }
}
