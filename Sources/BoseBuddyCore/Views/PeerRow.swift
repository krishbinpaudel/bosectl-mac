import BoseKit
import SwiftUI

/// One paired device: icon, name, state and its action.
struct PeerRow: View {
    let model: AppModel
    let snapshot: DeviceSnapshot
    let peer: Peer

    private var isActiveSource: Bool { snapshot[AudioSource.self]?.activeAddress == peer.address }
    private var holdsAudio: Bool { peer.isLocal ? model.macAudioAvailable : peer.connected }
    private var isBusy: Bool {
        model.pending.contains(.peer(peer.address)) || (peer.isLocal && model.pending.contains(.macAudio))
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: PeerIcon.symbol(for: peer))
                .frame(width: 20)
                .foregroundStyle(holdsAudio ? Color.accentColor : .secondary)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(peer.displayName).lineLimit(1).truncationMode(.middle)
                    if holdsAudio {
                        Circle().fill(.green).frame(width: 6, height: 6).accessibilityHidden(true)
                    }
                }
                .font(.callout)
                Text(statusText).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 6)
            action
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var action: some View {
        if isBusy {
            ProgressView().controlSize(.small)
        } else if holdsAudio {
            Button("Disconnect") { Task { await model.disconnect(peer) } }
                .buttonStyle(.glass)
                .controlSize(.small)
        } else if !peer.isLocal, snapshot[Multipoint.self]?.enabled == false, !model.audioSlotsInUse.isEmpty {
            Text("Multipoint off").font(.caption).foregroundStyle(.tertiary)
        } else {
            Button(buttonTitle) { Task { await model.connect(peer) } }
                .buttonStyle(.glass)
                .controlSize(.small)
                .disabled(!model.pending.isEmpty)
        }
    }

    private var buttonTitle: String {
        if peer.isLocal { return "Connect audio" }
        return model.audioSlotsInUse.count >= PeerSwitchPolicy.audioSlots ? "Switch" : "Connect"
    }

    private var statusText: String {
        if peer.isLocal { return model.macAudioAvailable ? "This Mac · Control + Audio" : "This Mac · Control" }
        if peer.connected { return isActiveSource ? "Connected · Audio" : "Connected" }
        return "Not connected"
    }
}

/// SF Symbol for a paired device. Cosmetic only: the device list carries no
/// device class, so the name is the best hint available.
enum PeerIcon {
    static func symbol(for peer: Peer) -> String {
        if peer.isLocal { return "laptopcomputer" }
        if peer.isBoseProduct { return "headphones" }
        let name = (peer.name ?? "").lowercased()
        if name.contains("ipad") || name.contains("pad") { return "ipad" }
        if name.contains("iphone") || name.contains("phone") { return "iphone" }
        if name.contains("mac") { return "laptopcomputer" }
        if name.contains("tv") { return "appletv" }
        return "desktopcomputer"
    }
}
