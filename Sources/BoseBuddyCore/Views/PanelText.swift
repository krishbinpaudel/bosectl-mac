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
