import BoseKit
import SwiftUI

/// One paired device. The whole row is the control: click to connect or
/// disconnect, with the same actions in a context menu.
struct PeerRow: View {
    let model: AppModel
    let snapshot: DeviceSnapshot
    let peer: Peer
    @State private var hovering = false

    private var holdsAudio: Bool { peer.isLocal ? model.macAudioAvailable : peer.connected }
    private var isPlaying: Bool { holdsAudio && snapshot[AudioSource.self]?.activeAddress == peer.address }
    private var isBusy: Bool {
        model.pending.contains(.peer(peer.address)) || (peer.isLocal && model.pending.contains(.macAudio))
    }
    /// Multipoint off and another device already connected: nothing to switch to.
    private var blockedByMultipoint: Bool {
        !holdsAudio && !peer.isLocal && snapshot[Multipoint.self]?.enabled == false && !model.audioSlotsInUse.isEmpty
    }

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 10) {
                Image(systemName: PeerIcon.symbol(for: peer))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(holdsAudio ? Color.white : Color.primary)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(holdsAudio ? Color.accentColor : Color.primary.opacity(0.1)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(PanelText.rowTitle(for: peer)).lineLimit(1).truncationMode(.middle)
                    if let status {
                        Text(status).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer(minLength: 6)
                trailing
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .hoverHighlight()
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .disabled(isBusy || blockedByMultipoint || (!model.pending.isEmpty && !isBusy))
        .help(helpText)
        .contextMenu {
            if holdsAudio {
                Button("Disconnect") { Task { await model.disconnect(peer) } }
            } else {
                Button(PanelText.rowAction(for: peer, holdsAudio: false)) { Task { await model.connect(peer) } }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(helpText)
    }

    @ViewBuilder
    private var trailing: some View {
        if isBusy {
            ProgressView().controlSize(.small)
        } else if hovering && !blockedByMultipoint {
            Text(PanelText.rowAction(for: peer, holdsAudio: holdsAudio))
                .font(.caption.weight(.medium))
                .foregroundStyle(holdsAudio ? Color.secondary : Color.accentColor)
                .transition(.opacity)
        } else if isPlaying {
            Image(systemName: "speaker.wave.2.fill").font(.caption).foregroundStyle(Color.accentColor)
                .symbolEffect(.variableColor.iterative, options: .repeating.speed(0.4))
        }
    }

    private var status: String? {
        if blockedByMultipoint { return "Turn on Multipoint to connect" }
        return PanelText.rowStatus(for: peer, holdsAudio: holdsAudio, isPlaying: isPlaying)
    }

    private var helpText: String {
        "\(PanelText.rowAction(for: peer, holdsAudio: holdsAudio)) \(PanelText.rowTitle(for: peer))"
    }

    private func toggle() {
        Task {
            if holdsAudio { await model.disconnect(peer) } else { await model.connect(peer) }
        }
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
