import BoseKit
import SwiftUI

/// The headphones at a glance: a glass disc with a battery ring, the name,
/// what's playing, the battery level and the settings menu.
struct HeaderView: View {
    let model: AppModel
    let actions: PopoverActions
    @Binding var confirmPowerOff: Bool

    private var isAttached: Bool { model.coordinator.session != nil }
    private var battery: Battery.State? { isAttached ? model.snapshot?[Battery.self] : nil }

    var body: some View {
        HStack(spacing: 12) {
            BatteryDisc(battery: battery, active: isAttached)

            VStack(alignment: .leading, spacing: 2) {
                Text(model.headphonesName == "Your headphones" ? "Bose Headphones" : model.headphonesName)
                    .font(.title3.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                HStack(spacing: 6) {
                    if let battery { BatteryLabel(state: battery) }
                    Text(subtitle)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .contentTransition(.opacity)
                }
                .font(.callout)
            }

            Spacer(minLength: 4)

            SettingsMenu(model: model, actions: actions, confirmPowerOff: $confirmPowerOff)
        }
        .padding(.horizontal, Panel.inset)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    private var subtitle: String {
        if case .attaching = model.coordinator.state { return "Connecting…" }
        let peers = model.snapshot?[PairedDevices.self]?.peers ?? []
        let source = model.snapshot?[AudioSource.self]?.activeAddress
        let playing = peers.first { $0.address == source && (!$0.isLocal || model.macAudioAvailable) }
        return PanelText.subtitle(attached: isAttached, playing: playing, connectedCount: model.audioSlotsInUse.count)
    }
}

/// The headphone glyph on glass, ringed by the battery level.
struct BatteryDisc: View {
    let battery: Battery.State?
    let active: Bool

    var body: some View {
        ZStack {
            Image(systemName: "headphones")
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(active ? Color.primary : Color.secondary)
                .frame(width: 46, height: 46)
                .glassEffect(.regular, in: .circle)
            Circle()
                .stroke(Color.primary.opacity(0.08), lineWidth: 3)
            Circle()
                .trim(from: 0, to: CGFloat(battery?.percent ?? 0) / 100)
                .stroke(ringColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.smooth, value: battery?.percent)
        }
        .frame(width: 54, height: 54)
        .accessibilityHidden(true)
    }

    private var ringColor: Color {
        guard let battery else { return .clear }
        if battery.charging { return .green }
        switch battery.percent {
        case ..<11: return .red
        case ..<21: return .orange
        default: return .green
        }
    }
}

struct BatteryLabel: View {
    let state: Battery.State

    var body: some View {
        HStack(spacing: 3) {
            if state.charging {
                Image(systemName: "bolt.fill").font(.caption).foregroundStyle(.green)
            }
            Text("\(state.percent)%")
                .fontWeight(.semibold)
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .foregroundStyle(state.percent <= 10 && !state.charging ? .red : .primary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Battery")
        .accessibilityValue("\(state.percent) percent\(state.charging ? ", charging" : "")")
    }
}
