import BMAP
import Foundation

/// Publishes the Bose headphones paired with this Mac to a small JSON file,
/// so other tools can recognise them without knowing their names:
///
///     ~/Library/Application Support/bosectl/headphones.json
///     {"headphones":[{"address":"68:F2:1F:D7:03:D0","name":"QC2"}],"version":1}
///
/// The Hammerspoon helper in `extras/hammerspoon` uses it to run bosectl only
/// while one of these headphones is connected. A CoreAudio device UID for
/// Bluetooth headphones contains the address, so matching by address survives
/// renames.
public enum HeadphonesList {
    public static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/bosectl/headphones.json")
    }

    private struct File: Encodable {
        struct Entry: Encodable { let address: String; let name: String }
        let headphones: [Entry]
        let version = 1
    }

    /// Writes the list. An empty list is ignored: a scan with Bluetooth off
    /// finds nothing, and that mustn't erase the headphones the file knows.
    /// An unchanged list leaves the file alone, so watchers only fire on change.
    public static func publish(_ paired: [PairedHeadphones], to url: URL = defaultURL) {
        guard !paired.isEmpty else { return }
        let file = File(headphones: paired.map { .init(address: $0.address.description, name: $0.name) })
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        guard let data = try? encoder.encode(file) else { return }
        if (try? Data(contentsOf: url)) == data { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try data.write(to: url, options: .atomic)
        } catch {
            Log.record("Couldn't write \(url.path): \(error.localizedDescription)", level: .error)
        }
    }
}
