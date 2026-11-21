import BoseKit
import SwiftUI

/// Equalizer and sidetone, folded away by default: set once, rarely touched.
struct SoundSection: View {
    let model: AppModel
    let snapshot: DeviceSnapshot
    @AppStorage("soundSectionExpanded") private var expanded = false

    /// Bose sidetone levels: 1 is the strongest, 3 the weakest.
    private static let sidetoneChoices: [(label: String, level: Int)] = [("Off", 0), ("Low", 3), ("Medium", 2), ("High", 1)]

    private var bands: [Equalizer.Band] { snapshot[Equalizer.self]?.bands ?? [] }
    private var hasControls: Bool { snapshot.has(ShortcutButton.self) }
    private var eqBusy: Bool { model.pending.contains { if case .eq = $0 { true } else { false } } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.smooth(duration: 0.25)) { expanded.toggle() }
            } label: {
                HStack {
                    Text(hasControls ? "Sound & Controls" : "Sound").font(.subheadline.weight(.semibold))
                    Spacer()
                    if eqBusy { ProgressView().controlSize(.mini) }
                    if !expanded { Text(summary).font(.caption).foregroundStyle(.secondary) }
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Sound settings")
            .accessibilityValue(expanded ? "Expanded" : "Collapsed")

            if expanded {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(bands) { band in
                        EQRow(band: band) { value in Task { await model.setEQ(band: band.id, value: value) } }
                    }
                    if !bands.isEmpty {
                        Button("Reset Equalizer") {
                            Task { for band in bands where band.value != 0 { await model.setEQ(band: band.id, value: 0) } }
                        }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                        .disabled(bands.allSatisfy { $0.value == 0 } || eqBusy)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    }
                    if let sidetone = snapshot[Sidetone.self] {
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Sidetone")
                                Text("Hear your voice on calls").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 8)
                            Picker("Sidetone", selection: Binding(
                                get: { sidetone.level },
                                set: { level in Task { await model.setSidetone(level) } }
                            )) {
                                ForEach(Self.sidetoneChoices, id: \.level) { Text($0.label).tag($0.level) }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                            .fixedSize()
                            .disabled(model.pending.contains(.sidetone))
                        }
                        .padding(.top, 4)
                    }
                    if let shortcut = snapshot[ShortcutButton.self] {
                        ShortcutRow(model: model, action: shortcut.action)
                            .padding(.top, 4)
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, Panel.inset)
        .padding(.vertical, 12)
    }

    /// One-line state shown while collapsed, e.g. "Flat" or "Bass +3".
    private var summary: String {
        let changed = bands.filter { $0.value != 0 }
        guard !changed.isEmpty else { return "Flat" }
        return changed.map { "\($0.name) \($0.value > 0 ? "+" : "")\($0.value)" }.joined(separator: ", ")
    }
}

/// What the Shortcut button on the headphones does.
struct ShortcutRow: View {
    let model: AppModel
    let action: ShortcutButton.Action

    /// Known actions, plus the current one if it's something we don't recognise.
    private var choices: [ShortcutButton.Action] {
        ShortcutButton.Action.known.contains(action) ? ShortcutButton.Action.known : ShortcutButton.Action.known + [action]
    }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text("Shortcut Button")
                Text("Press and hold").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Picker("Shortcut Button", selection: Binding(
                get: { action },
                set: { value in Task { await model.setShortcutAction(value) } }
            )) {
                ForEach(choices, id: \.self) { choice in
                    Text(PanelText.title(for: choice)).tag(choice)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
            .disabled(model.pending.contains(.shortcut))
        }
    }
}

/// Slider state (an EQ band, the cancelling level), kept apart from the view so it can be tested.
///
/// The thumb follows the user while dragging and the device otherwise. A
/// value is sent whenever it differs from the last one sent (not from the
/// snapshot, which lags behind a drag), so a drag that returns to its start
/// still sends the final value.
struct SliderDraft: Equatable {
    private(set) var value: Int
    private(set) var isEditing = false
    private var lastSent: Int

    init(value: Int) {
        self.value = value
        lastSent = value
    }

    mutating func beginEditing() { isEditing = true }
    mutating func endEditing() { isEditing = false }

    /// The user moved the thumb. Returns the value to send, if any.
    mutating func userMoved(to newValue: Int) -> Int? {
        value = newValue
        guard newValue != lastSent else { return nil }
        lastSent = newValue
        return newValue
    }

    /// The device reported a value. Ignored mid-drag so the thumb doesn't jump.
    mutating func snapshotChanged(to deviceValue: Int) {
        guard !isEditing else { return }
        value = deviceValue
        lastSent = deviceValue
    }
}

/// One EQ band. Every distinct value is sent; the equalizer feature coalesces
/// the burst so the device sees at most one write in flight plus the latest.
struct EQRow: View {
    let band: Equalizer.Band
    let commit: (Int) -> Void
    @State private var draft: SliderDraft

    init(band: Equalizer.Band, commit: @escaping (Int) -> Void) {
        self.band = band
        self.commit = commit
        _draft = State(initialValue: SliderDraft(value: band.value))
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(band.name).frame(width: 52, alignment: .leading)
            Slider(value: Binding(get: { Double(draft.value) }, set: moved),
                   in: Double(band.range.lowerBound)...Double(band.range.upperBound)) { editing in
                if editing { draft.beginEditing() } else { draft.endEditing() }
            }
            .controlSize(.small)
            .accessibilityLabel(band.name)
            .accessibilityValue("\(draft.value)")
            Text(draft.value > 0 ? "+\(draft.value)" : "\(draft.value)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 28, alignment: .trailing)
        }
        .onChange(of: band.value) { _, value in draft.snapshotChanged(to: value) }
    }

    private func moved(_ value: Double) {
        if let send = draft.userMoved(to: Int(value.rounded())) { commit(send) }
    }
}
