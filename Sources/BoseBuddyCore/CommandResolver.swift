import BoseKit
import Foundation

/// Turns what people type or say ("anc off", "quiet", "iphone") into the
/// device's own modes and paired devices. Pure, so every phrase rule is tested.
public enum CommandResolver {
    /// Words that mean "let sound in" — the least-cancelling mode.
    static let awareWords: Set<String> = ["off", "aware", "transparency", "transparent", "ambient", "hearthrough"]
    /// Words that mean "block sound" — the most-cancelling mode.
    static let quietWords: Set<String> = ["on", "quiet", "max", "maximum", "anc", "cancelling", "canceling", "cancellation"]
    /// Words that carry no meaning in a command.
    static let fillerWords: Set<String> = ["mode", "set", "to", "the", "bose", "noise", "please", "turn"]

    /// The mode a phrase names: an exact mode name first, then "on"/"off"
    /// style words by cancellation level, then a partial name match.
    public static func mode(for phrase: String, in modes: [NoiseModes.Mode]) -> NoiseModes.Mode? {
        let words = significantWords(phrase)
        let joined = words.joined(separator: " ")
        if let exact = modes.first(where: { normalized($0.name) == joined }) { return exact }
        // "off" anywhere wins over "anc"/"noise cancelling", so "anc off" means aware.
        if !awareWords.isDisjoint(with: words) { return ancMode(enabled: false, in: modes) }
        if !quietWords.isDisjoint(with: words) { return ancMode(enabled: true, in: modes) }
        return modes.first { mode in
            let name = normalized(mode.name)
            return !joined.isEmpty && (name.contains(joined) || joined.contains(name))
        }
    }

    /// The most-cancelling mode (lowest CNC level) when enabled, else the
    /// least-cancelling one. Ties go to the lower index, the device's own
    /// ordering (built-in modes first). nil when the modes can't tell on from off.
    public static func ancMode(enabled: Bool, in modes: [NoiseModes.Mode]) -> NoiseModes.Mode? {
        let ordered = modes.sorted { $0.index < $1.index }
        guard let quietest = ordered.min(by: { $0.cncLevel < $1.cncLevel }),
              let mostAware = ordered.max(by: { $0.cncLevel < $1.cncLevel }) else { return nil }
        if enabled { return quietest }
        return mostAware.cncLevel > quietest.cncLevel ? ordered.first { $0.cncLevel == mostAware.cncLevel } : nil
    }

    /// The paired device a phrase names: "mac" / "this mac" is this Mac;
    /// otherwise an exact name, then the first name containing the phrase.
    public static func peer(named phrase: String, in peers: [Peer]) -> Peer? {
        let wanted = normalized(phrase)
        guard !wanted.isEmpty else { return nil }
        if wanted == "mac" || wanted == "this mac", let local = peers.first(where: \.isLocal) { return local }
        if let exact = peers.first(where: { normalized($0.displayName) == wanted }) { return exact }
        return peers.first { normalized($0.displayName).contains(wanted) }
    }

    // MARK: - Normalisation

    static func normalized(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        let cleaned = folded.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        return String(cleaned).split(separator: " ").joined(separator: " ")
    }

    static func significantWords(_ phrase: String) -> [String] {
        normalized(phrase)
            .replacingOccurrences(of: "hear through", with: "hearthrough")
            .split(separator: " ")
            .map(String.init)
            .filter { !fillerWords.contains($0) }
    }
}
