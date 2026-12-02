import BoseKit

/// Wording and symbols the panel derives from device state. Kept out of the
/// views so the rules are unit-tested.
enum PanelText {
    static func subtitle(attached: Bool, playing: Peer?, connectedCount: Int) -> String {
        guard attached else { return "Not Connected" }
        if let playing { return "Playing from \(rowTitle(for: playing))" }
        return "Connected"
    }

    static func rowTitle(for peer: Peer) -> String {
        peer.isLocal ? "This Mac" : peer.displayName
    }

    /// Secondary text under a device row; nil when there's nothing to add.
    static func rowStatus(for peer: Peer, holdsAudio: Bool, isPlaying: Bool) -> String? {
        if isPlaying { return "Playing" }
        if peer.isLocal { return holdsAudio ? "Connected" : "Control only" }
        return holdsAudio ? "Connected" : nil
    }

    /// The device rows to list. This Mac and connected devices always show;
    /// disconnected ones only on request (and unnamed ones only with their
    /// own setting). `hiddenCount` is how many the first rule hid.
    static func visiblePeers(_ peers: [Peer], showDisconnected: Bool,
                             showUnnamed: Bool) -> (shown: [Peer], hiddenCount: Int) {
        let eligible = peers.filter { $0.isLocal || $0.connected || showUnnamed || !$0.isUnnamed }
        let shown = eligible.filter { $0.isLocal || $0.connected || showDisconnected }
        return (shown, eligible.count - shown.count)
    }

    /// What clicking a device row does, shown while the pointer is over it.
    static func rowAction(for peer: Peer, holdsAudio: Bool) -> String {
        if holdsAudio { return "Disconnect" }
        return peer.isLocal ? "Use for Audio" : "Connect"
    }

    /// An entry in the headphones picker.
    static func headphonesMenuItem(name: String, available: Bool) -> String {
        available ? name : "\(name) — Not Connected"
    }

    static func classicLevel(_ level: ClassicNoiseCancelling.Level) -> String {
        switch level {
        case .off: "Off"
        case .low: "Low"
        case .high: "High"
        }
    }

    static func title(for action: ShortcutButton.Action) -> String {
        switch action {
        case .immersiveAudio: "Immersive Audio"
        case .voiceAssistant: "Voice Assistant"
        case .spotifyTap: "Spotify Tap"
        case .off: "Off"
        case .other(let raw): "Other (0x\(String(raw, radix: 16, uppercase: true)))"
        }
    }

    /// SF Symbol for a mode: the built-in names first, then by how much the
    /// mode cancels (full cancellation = level 0).
    /// A choice in the Auto-Off menu, worded like the Bose app.
    static func autoOff(_ minutes: Int) -> String {
        switch minutes {
        case 0: "Never"
        case let m where m >= 60 && m % 60 == 0: m == 60 ? "1 Hour" : "\(m / 60) Hours"
        default: "\(minutes) Minutes"
        }
    }

    static func symbol(for mode: NoiseModes.Mode) -> String {
        switch CommandResolver.normalized(mode.name) {
        case "quiet": "person.and.background.dotted"
        case "aware": "person.wave.2.fill"
        case "immersion": "person.spatialaudio.fill"
        case "cinema": "film.fill"
        default: mode.cncLevel == 0 ? "waveform.slash" : "ear.fill"
        }
    }
}

/// Public access to panel wording for other targets (App Intents dialogs).
public enum PanelTitles {
    public static func shortcut(_ action: ShortcutButton.Action) -> String {
        PanelText.title(for: action)
    }
}
