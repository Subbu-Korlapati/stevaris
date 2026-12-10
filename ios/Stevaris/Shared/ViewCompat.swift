import SwiftUI

extension View {
    /// Thin wrapper over the two-parameter `onChange(of:)` (iOS 17+, matching
    /// this app's deployment target) for call sites that only care about the
    /// new value -- keeps `onChange(of:perform:)`'s old single-parameter feel
    /// without the deprecation warning.
    func onChangeCompat<V: Equatable>(of value: V, perform action: @escaping (V) -> Void) -> some View {
        onChange(of: value) { _, newValue in action(newValue) }
    }
}
