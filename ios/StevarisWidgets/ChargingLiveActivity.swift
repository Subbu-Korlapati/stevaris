import ActivityKit
import SwiftUI
import WidgetKit

/// Lock Screen + Dynamic Island presentation for `ChargingActivityAttributes`
/// (see `Shared/LiveActivityAttributes.swift`'s doc comment for the
/// content-state contract with the backend). Pure presentation only -- every
/// value rendered here originates either from `PushManager.startActivity`'s
/// initial state or a backend APNs push
/// (`app/services/push_service.py::_update_live_activity`); this extension
/// never makes a network call itself (nor could it cheaply -- widget
/// extension processes are heavily time/resource constrained).
struct ChargingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ChargingActivityAttributes.self) { context in
            LockScreenView(attributes: context.attributes, state: context.state)
                .activityBackgroundTint(Color.black)
                .activitySystemActionForegroundColor(Color.white)
                .widgetURL(context.attributes.sessionOpenURL)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(ChargingPresentation.statusTitle(context.state.status),
                          systemImage: ChargingPresentation.statusIcon(context.state.status))
                        .font(.caption)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(ChargingPresentation.energyText(context.state))
                        .font(.caption.monospacedDigit())
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.attributes.chargePointIdentifier)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            } compactLeading: {
                Image(systemName: "bolt.fill")
            } compactTrailing: {
                Text(ChargingPresentation.energyText(context.state))
                    .font(.caption2.monospacedDigit())
            } minimal: {
                Image(systemName: "bolt.fill")
            }
            .widgetURL(context.attributes.sessionOpenURL)
        }
    }
}

private struct LockScreenView: View {
    let attributes: ChargingActivityAttributes
    let state: ChargingActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(ChargingPresentation.statusTitle(state.status),
                      systemImage: ChargingPresentation.statusIcon(state.status))
                    .font(.headline)
                Spacer()
                Text(attributes.chargePointIdentifier)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 16) {
                metric(value: ChargingPresentation.energyText(state), label: "Energy")
                if let power = state.powerKw {
                    metric(value: String(format: "%.1f kW", power), label: "Power")
                }
                if let cost = ChargingPresentation.costText(state) {
                    metric(value: cost, label: "Cost")
                }
            }
        }
        .padding()
        .foregroundStyle(.white)
    }

    private func metric(value: String, label: String) -> some View {
        VStack(alignment: .leading) {
            Text(value).font(.subheadline.monospacedDigit()).fontWeight(.semibold)
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

/// Shared status -> copy/icon mapping between the Lock Screen and Dynamic
/// Island layouts, keyed on the same `status` strings
/// `push_service.py`'s `notify_*` functions send (see
/// `Shared/LiveActivityAttributes.swift`).
enum ChargingPresentation {
    static func statusTitle(_ status: String) -> String {
        switch status {
        case "authorized": return "Getting ready"
        case "charging": return "Charging"
        case "paused": return "Paused"
        case "captured": return "Complete"
        case "canceled": return "Ended"
        case "incomplete": return "Needs attention"
        case "start_failed": return "Didn't start"
        default: return status.capitalized
        }
    }

    static func statusIcon(_ status: String) -> String {
        switch status {
        case "charging": return "bolt.fill"
        case "paused": return "pause.circle.fill"
        case "captured": return "checkmark.circle.fill"
        case "incomplete", "start_failed": return "exclamationmark.triangle.fill"
        default: return "bolt.horizontal.circle"
        }
    }

    static func energyText(_ state: ChargingActivityAttributes.ContentState) -> String {
        guard let kwh = state.energyKwh else { return "—" }
        return String(format: "%.2f kWh", kwh)
    }

    static func costText(_ state: ChargingActivityAttributes.ContentState) -> String? {
        guard let minorUnits = state.costMinorUnits, let currency = state.currency else { return nil }
        return Money.format(minorUnits, currency: currency)
    }
}
