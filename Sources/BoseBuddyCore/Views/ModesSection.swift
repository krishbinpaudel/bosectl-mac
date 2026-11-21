import BoseKit
import SwiftUI

/// Noise-control mode picker.
struct ModesSection: View {
    let model: AppModel
    let snapshot: DeviceSnapshot

    private var state: NoiseModes.State? { snapshot[NoiseModes.self] }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader("Noise control") {
                if model.pending.contains(.mode) {
                    ProgressView().controlSize(.mini)
                } else if let mode = currentMode {
                    // Lower CNC level = more cancellation; shown as ANC strength out of 10.
                    Text("ANC \(10 - min(10, max(0, mode.cncLevel)))/10")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
            if let state {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 76), spacing: 8)], spacing: 8) {
                    ForEach(state.modes) { mode in chip(mode, selected: mode.index == state.current) }
                }
            }
        }
        .glassCard()
    }

    private var currentMode: NoiseModes.Mode? {
        guard let state, let current = state.current else { return nil }
        return state.modes.first { $0.index == current }
    }

    @ViewBuilder
    private func chip(_ mode: NoiseModes.Mode, selected: Bool) -> some View {
        let button = Button {
            Task { await model.selectMode(mode.index) }
        } label: {
            Text(mode.name).lineLimit(1).frame(maxWidth: .infinity)
        }
        .controlSize(.regular)
        .disabled(model.pending.contains(.mode))
        .accessibilityAddTraits(selected ? .isSelected : [])

        if selected {
            button.buttonStyle(.glassProminent)
        } else {
            button.buttonStyle(.glass)
        }
    }
}
