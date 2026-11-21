import BoseKit
import SwiftUI

/// Equalizer bands and sidetone.
struct SoundSection: View {
    let model: AppModel
    let snapshot: DeviceSnapshot

    /// Bose sidetone levels: 1 is the strongest, 3 the weakest.
    private static let sidetoneChoices: [(label: String, level: Int)] = [("Off", 0), ("High", 1), ("Med", 2), ("Low", 3)]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader("Equalizer") {
                if model.pending.contains(where: { if case .eq = $0 { true } else { false } }) {
                    ProgressView().controlSize(.mini)
                }
            }
            if let bands = snapshot[Equalizer.self]?.bands {
                ForEach(bands) { band in
                    EQRow(band: band) { value in Task { await model.setEQ(band: band.id, value: value) } }
                }
            }
            if let sidetone = snapshot[Sidetone.self] {
                HStack {
                    Text("Sidetone").font(.callout)
                    Spacer()
                    Picker("Sidetone", selection: Binding(
                        get: { sidetone.level },
                        set: { level in Task { await model.setSidetone(level) } }
                    )) {
                        ForEach(Self.sidetoneChoices, id: \.level) { Text($0.label).tag($0.level) }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 200)
                    .disabled(model.pending.contains(.sidetone))
                }
            }
        }
        .glassCard()
    }
}

/// Slider state for one EQ band, kept apart from the view so it can be tested.
///
/// The thumb follows the user while dragging and the device otherwise. A
/// value is sent whenever it differs from the last one sent (not from the
/// snapshot, which lags behind a drag), so a drag that returns to its start
/// still sends the final value.
struct EQDraft: Equatable {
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
    @State private var draft: EQDraft

    init(band: Equalizer.Band, commit: @escaping (Int) -> Void) {
        self.band = band
        self.commit = commit
        _draft = State(initialValue: EQDraft(value: band.value))
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(band.name).font(.callout).frame(width: 52, alignment: .leading)
            Slider(value: Binding(get: { Double(draft.value) }, set: moved),
                   in: Double(band.range.lowerBound)...Double(band.range.upperBound),
                   step: 1) { editing in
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
