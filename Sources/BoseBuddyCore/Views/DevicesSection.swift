import BoseKit
import SwiftUI

/// Paired devices as Control Center Bluetooth rows: a filled disc means the
/// device holds one of the headphones' audio connections; click a row to
/// connect or disconnect it.
struct DevicesSection: View {
    let model: AppModel
    let snapshot: DeviceSnapshot

    private var peers: [Peer] { snapshot[PairedDevices.self]?.peers ?? [] }

    private var visiblePeers: [Peer] {
        peers.filter { model.preferences.showUnnamedDevices || $0.isLocal || $0.connected || !$0.isUnnamed }
    }

    var body: some View {
        PanelSection("Devices") {
            Text("\(model.audioSlotsInUse.count) of \(PeerSwitchPolicy.audioSlots)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .help("Audio connections in use")
        } content: {
            VStack(spacing: 2) {
                if let prompt = model.pendingSwitch {
                    SwitchPrompt(model: model, prompt: prompt)
                        .padding(.bottom, 6)
                }
                if snapshot[PairedDevices.self] == nil {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.mini)
                        Text("Reading paired devices…").font(.callout).foregroundStyle(.secondary)
                    }
                } else if visiblePeers.isEmpty {
                    Footnote(peers.isEmpty
                             ? "No devices are paired with the headphones."
                             : "Only unnamed devices are paired. Show them from the settings menu.")
                } else {
                    ForEach(visiblePeers) { peer in
                        PeerRow(model: model, snapshot: snapshot, peer: peer)
                    }
                }
                if let multipoint = snapshot[Multipoint.self] {
                    MultipointRow(model: model, enabled: multipoint.enabled)
                        .padding(.top, 4)
                }
            }
            .padding(.horizontal, -8)
        }
    }
}

struct MultipointRow: View {
    let model: AppModel
    let enabled: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "point.3.connected.trianglepath.dotted")
                .font(.system(size: 13, weight: .medium))
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color.primary.opacity(0.1)))
            VStack(alignment: .leading, spacing: 1) {
                Text("Multipoint")
                Text("Stay connected to two devices").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 6)
            Toggle("Multipoint", isOn: Binding(get: { enabled }, set: { value in Task { await model.setMultipoint(value) } }))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .disabled(model.pending.contains(.multipoint))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
    }
}

/// Choose which device to drop so `prompt.target` can connect.
struct SwitchPrompt: View {
    let model: AppModel
    let prompt: PeerSwitchPrompt

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Make room for \(PanelText.rowTitle(for: prompt.target))")
                .font(.callout.weight(.semibold))
            Text("Both audio connections are in use. Disconnect one:")
                .font(.caption)
                .foregroundStyle(.secondary)
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    ForEach(prompt.candidates) { candidate in
                        Button {
                            Task { await model.confirmSwitch(dropping: candidate) }
                        } label: {
                            Label(PanelText.rowTitle(for: candidate), systemImage: PeerIcon.symbol(for: candidate))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.glass)
                    }
                }
            }
            Button("Cancel") { model.cancelSwitch() }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(12)
        .glassEffect(.regular.tint(Color.accentColor.opacity(0.12)), in: .rect(cornerRadius: 14))
        .padding(.horizontal, 8)
    }
}
