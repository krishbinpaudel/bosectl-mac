import BoseKit
import BoseSystem
import SwiftUI

/// Paired devices as Control Center Bluetooth rows: a filled disc means the
/// device holds one of the headphones' audio connections; click a row to
/// connect or disconnect it.
struct DevicesSection: View {
    let model: AppModel
    let snapshot: DeviceSnapshot

    private var peers: [Peer] { snapshot[PairedDevices.self]?.peers ?? [] }

    private var visible: (shown: [Peer], hiddenCount: Int) {
        PanelText.visiblePeers(peers, showDisconnected: model.preferences.showDisconnectedDevices,
                               showUnnamed: model.preferences.showUnnamedDevices)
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
                } else if peers.isEmpty {
                    Footnote("No devices are paired with the headphones.")
                } else {
                    ForEach(visible.shown) { peer in
                        PeerRow(model: model, snapshot: snapshot, peer: peer)
                            .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                    DisconnectedToggle(preferences: model.preferences, hiddenCount: visible.hiddenCount)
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

/// Reveals or hides devices that are paired but not connected.
struct DisconnectedToggle: View {
    let preferences: Preferences
    let hiddenCount: Int

    private var showing: Bool { preferences.showDisconnectedDevices }

    var body: some View {
        if showing || hiddenCount > 0 {
            Button {
                withAnimation(.smooth(duration: 0.25)) { preferences.showDisconnectedDevices.toggle() }
            } label: {
                HStack(spacing: 6) {
                    Text(showing ? "Hide Disconnected Devices" : "Show \(hiddenCount) Disconnected")
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .rotationEffect(.degrees(showing ? 180 : 0))
                    Spacer()
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .hoverHighlight()
            }
            .buttonStyle(.plain)
            .accessibilityLabel(showing ? "Hide disconnected devices" : "Show \(hiddenCount) disconnected devices")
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
