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
            if busy {
                ProgressView().controlSize(.mini)
            } else if state?.current == nil, state?.modes.isEmpty == false {
                // Live settings changed (e.g. Immersive Audio) so no saved mode matches.
                Text("Custom")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))
                    .help("Your settings don't match a saved mode")
                    .transition(.opacity)
            }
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
            if let cancelling = snapshot[NoiseCancelling.self] {
                NoiseCancellingRow(model: model, state: cancelling)
                    .padding(.top, 4)
            }
            if let immersive = snapshot[ImmersiveAudio.self] {
                ImmersiveAudioRow(model: model, setting: immersive.setting)
                    .padding(.top, 4)
            }
        }
        .animation(.smooth(duration: 0.25), value: state?.current)
    }
}

/// Noise cancelling on/off and strength, from Less (the Aware end) to More.
struct NoiseCancellingRow: View {
    let model: AppModel
    let state: NoiseCancelling.State
    @State private var draft: SliderDraft

    init(model: AppModel, state: NoiseCancelling.State) {
        self.model = model
        self.state = state
        _draft = State(initialValue: SliderDraft(value: state.strength))
    }

    private var busy: Bool { model.pending.contains(.cancelling) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Noise Cancelling")
                if state.enabled {
                    Text("\(draft.value)")
                        .font(.callout.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .contentTransition(.numericText(value: Double(draft.value)))
                        .animation(.snappy, value: draft.value)
                        .accessibilityHidden(true)
                }
                Spacer(minLength: 8)
                if busy { ProgressView().controlSize(.mini) }
                Toggle("Noise Cancelling", isOn: Binding(
                    get: { state.enabled },
                    set: { value in Task { await model.setNoiseCancellingEnabled(value) } }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            }
            HStack(spacing: 8) {
                Text("Less").font(.caption).foregroundStyle(.secondary)
                Slider(value: Binding(get: { Double(draft.value) }, set: moved),
                       in: 0...Double(NoiseCancelling.maxStrength)) { editing in
                    if editing { draft.beginEditing() } else { draft.endEditing() }
                }
                .controlSize(.small)
                .accessibilityLabel("Noise cancelling strength")
                .accessibilityValue("\(draft.value) of \(NoiseCancelling.maxStrength)")
                Text("More").font(.caption).foregroundStyle(.secondary)
            }
            .disabled(!state.enabled)
            .opacity(state.enabled ? 1 : 0.4)
        }
        .onChange(of: state.strength) { _, value in draft.snapshotChanged(to: value) }
    }

    private func moved(_ value: Double) {
        if let send = draft.userMoved(to: Int(value.rounded())) {
            Task { await model.setNoiseCancellingStrength(send) }
        }
    }
}

/// Bose Immersive Audio: off, fixed in the room, or following your head.
struct ImmersiveAudioRow: View {
    let model: AppModel
    let setting: ImmersiveAudio.Setting

    private static let labels: [(setting: ImmersiveAudio.Setting, title: String)] = [
        (.off, "Off"), (.still, "Still"), (.motion, "Motion"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("Immersive Audio")
                Spacer(minLength: 8)
                if model.pending.contains(.immersive) {
                    ProgressView().controlSize(.mini)
                } else {
                    Text("Spatial sound").font(.caption).foregroundStyle(.secondary)
                }
            }
            Picker("Immersive Audio", selection: Binding(
                get: { setting },
                set: { value in Task { await model.setImmersiveAudio(value) } }
            )) {
                ForEach(Self.labels, id: \.setting) { Text($0.title).tag($0.setting) }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(maxWidth: .infinity)
            .disabled(model.pending.contains(.immersive))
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
        .opacity(disabled && !selected ? 0.55 : 1)
        .animation(.smooth(duration: 0.25), value: selected)
        .accessibilityLabel(mode.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
