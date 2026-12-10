import SwiftUI
import WidgetKit

/// Extension entry point. Just one widget today (`ChargingLiveActivity`) --
/// a `WidgetBundle` is used anyway (rather than `@main` directly on the
/// widget) so a future home-screen widget (e.g. "nearest charger") can be
/// added here without restructuring.
@main
struct StevarisWidgetsBundle: WidgetBundle {
    var body: some Widget {
        ChargingLiveActivity()
    }
}
