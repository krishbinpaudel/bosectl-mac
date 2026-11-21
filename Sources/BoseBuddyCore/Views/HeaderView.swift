import BoseKit
import SwiftUI

/// Device name, connection status, battery and the settings menu.
struct HeaderView: View {
    let model: AppModel
    let actions: PopoverActions
    @Binding var confirmPowerOff: Bool

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "headphones")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(isConnected ? Color.accentColor : .secondary)
                .frame(width: 40, height: 40)
                .glassEffect(.regular, in: .rect(cornerRadius: 12))

            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(.headline)
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: 5) {
                    Circle().fill(statusColor).frame(width: 6, height: 6)
                    Text(statusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 4)

            if let battery = model.snapshot?[Battery.self], isConnected {
                BatteryLabel(state: battery)
            }
            SettingsMenu(model: model, actions: actions, confirmPowerOff: $confirmPowerOff)
        }
    }

    private var isConnected: Bool { model.coordinator.session != nil }

    private var name: String {
        model.snapshot?[ProductInfo.self]?.name
            ?? model.coordinator.headphones?.name
            ?? "Bose headphones"
    }

    private var statusColor: Color {
        switch model.coordinator.state {
        case .attached: .green
        case .attaching: .orange
        case .idle, .failed: .secondary
        }
    }

    private var statusText: String {
        switch model.coordinator.state {
        case .attaching: return "Connecting…"
        case .idle, .failed: return "Not connected"
        case .attached:
            let names = model.audioSlotsInUse.map { $0.isLocal ? "Mac" : $0.displayName }
            return names.isEmpty ? "Connected" : "Connected · \(names.joined(separator: ", "))"
        }
    }
}

struct BatteryLabel: View {
    let state: Battery.State

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
            Text("\(state.percent)%").monospacedDigit()
        }
        .font(.callout.weight(.medium))
        .foregroundStyle(state.percent <= 15 && !state.charging ? .red : .primary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Battery")
        .accessibilityValue("\(state.percent) percent\(state.charging ? ", charging" : "")")
    }

    private var symbol: String {
        if state.charging { return "battery.100percent.bolt" }
        switch state.percent {
        case ..<13: return "battery.0percent"
        case ..<38: return "battery.25percent"
        case ..<63: return "battery.50percent"
        case ..<88: return "battery.75percent"
        default: return "battery.100percent"
        }
    }
}
