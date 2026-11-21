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

/// One EQ band. Keeps a local draft while dragging; every change is sent and
/// the equalizer feature coalesces the burst.
struct EQRow: View {
    let band: Equalizer.Band
    let commit: (Int) -> Void
    @State private var draft: Double

    init(band: Equalizer.Band, commit: @escaping (Int) -> Void) {
        self.band = band
        self.commit = commit
        _draft = State(initialValue: Double(band.value))
    }

    var body: some View {
        HStack(spacing: 10) {
            Text(band.name).font(.callout).frame(width: 52, alignment: .leading)
            Slider(value: $draft,
                   in: Double(band.range.lowerBound)...Double(band.range.upperBound),
                   step: 1)
                .controlSize(.small)
                .accessibilityLabel(band.name)
                .accessibilityValue("\(Int(draft))")
            Text(Int(draft) > 0 ? "+\(Int(draft))" : "\(Int(draft))")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 28, alignment: .trailing)
        }
        .onChange(of: draft) { _, value in
            if Int(value) != band.value { commit(Int(value)) }
        }
        .onChange(of: band.value) { _, value in draft = Double(value) }
    }
}
