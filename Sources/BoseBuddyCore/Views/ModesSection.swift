import BoseKit
import SwiftUI

/// Noise control as a row of round glass buttons, like the AirPods module in
/// Control Center. The active mode is tinted.
struct ModesSection: View {
    let model: AppModel
    let snapshot: DeviceSnapshot

    private var state: NoiseModes.State? { snapshot[NoiseModes.self] }
    private var busy: Bool { model.pending.contains(.mode) }

    var body: some View {
        PanelSection("Noise Control") {
            if busy { ProgressView().controlSize(.mini) }
        } content: {
            if let state {
                GlassEffectContainer(spacing: 10) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 12) {
                        ForEach(state.modes) { mode in
                            ModeButton(mode: mode, selected: mode.index == state.current, disabled: busy) {
                                Task { await model.selectMode(mode.index) }
                            }
                        }
                    }
                }
            }
        }
    }
}

struct ModeButton: View {
    let mode: NoiseModes.Mode
    let selected: Bool
    let disabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: PanelText.symbol(for: mode))
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(selected ? Color.white : Color.primary)
                    .frame(width: 48, height: 48)
                    .background(Circle().fill(Color.accentColor).opacity(selected ? 1 : 0))
                    .glassEffect(selected ? .identity : .regular.interactive(), in: .circle)
                Text(mode.name)
                    .font(.caption)
                    .foregroundStyle(selected ? .primary : .secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .animation(.smooth(duration: 0.25), value: selected)
        .accessibilityLabel(mode.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
