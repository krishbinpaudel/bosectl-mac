import BoseKit
import SwiftUI

/// The headphones' paired devices, with connect / disconnect / switch.
struct DevicesSection: View {
    let model: AppModel
    let snapshot: DeviceSnapshot

    private var peers: [Peer] { snapshot[PairedDevices.self]?.peers ?? [] }

    private var visiblePeers: [Peer] {
        peers.filter { model.preferences.showUnnamedDevices || $0.isLocal || $0.connected || !$0.isUnnamed }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader("Devices") {
                HStack(spacing: 8) {
                    Text("\(model.audioSlotsInUse.count)/\(PeerSwitchPolicy.audioSlots) audio")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    if let multipoint = snapshot[Multipoint.self] {
                        Toggle("Multipoint", isOn: Binding(
                            get: { multipoint.enabled },
                            set: { enabled in Task { await model.setMultipoint(enabled) } }
                        ))
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .font(.caption)
                        .disabled(model.pending.contains(.multipoint))
                    }
                }
            }

            if let prompt = model.pendingSwitch {
                SwitchPrompt(model: model, prompt: prompt)
            }

            if snapshot[PairedDevices.self] == nil {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.mini)
                    Text("Reading paired devices…").font(.callout).foregroundStyle(.secondary)
                }
            } else if visiblePeers.isEmpty {
                Text(peers.isEmpty
                     ? "No devices paired with the headphones."
                     : "No named devices are paired. Turn on “Show unnamed devices” in the gear menu.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(visiblePeers.enumerated()), id: \.element.id) { index, peer in
                        if index > 0 { Divider().padding(.leading, 30) }
                        PeerRow(model: model, snapshot: snapshot, peer: peer)
                    }
                }
            }

            if model.audioSlotsInUse.count >= PeerSwitchPolicy.audioSlots {
                Footnote(model.preferences.confirmBeforeSwitch
                         ? "Both audio slots are in use. Switching asks which device to disconnect."
                         : "Both audio slots are in use. Switching disconnects the non-Mac device automatically.")
            }
        }
        .glassCard()
    }
}

/// Choose which device to drop so `prompt.target` can connect.
struct SwitchPrompt: View {
    let model: AppModel
    let prompt: PeerSwitchPrompt

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Both audio slots are in use").font(.callout.weight(.semibold))
            Text("Disconnect which device to connect \(prompt.target.displayName)?")
                .font(.caption)
                .foregroundStyle(.secondary)
            ForEach(prompt.candidates) { candidate in
                HStack {
                    Label(candidate.isLocal ? "This Mac" : candidate.displayName,
                          systemImage: PeerIcon.symbol(for: candidate))
                        .font(.callout)
                    Spacer()
                    Button("Disconnect") { Task { await model.confirmSwitch(dropping: candidate) } }
                        .buttonStyle(.glass)
                        .controlSize(.small)
                }
            }
            HStack {
                Spacer()
                Button("Cancel") { model.cancelSwitch() }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
            }
        }
        .padding(10)
        .glassEffect(.regular.tint(Color.orange.opacity(0.12)), in: .rect(cornerRadius: 12))
    }
}
