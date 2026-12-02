import CryptoKit
import Foundation
import Testing
@testable import BoseSystem

@Suite struct UpdaterTests {
    static let releaseJSON = """
    {"tag_name": "v2.5.0", "html_url": "https://github.com/krishbinpaudel/bosectl-mac/releases/tag/v2.5.0",
     "assets": [
       {"name": "bosectl-mac-2.5.0.dmg", "browser_download_url": "https://example.invalid/bosectl-mac-2.5.0.dmg"},
       {"name": "bosectl-mac-2.5.0.zip", "browser_download_url": "https://example.invalid/bosectl-mac-2.5.0.zip"},
       {"name": "SHA256SUMS.txt", "browser_download_url": "https://example.invalid/SHA256SUMS.txt"}
     ]}
    """

    @Test func comparesVersionsNumerically() {
        #expect(Updater.isNewer("2.10.0", than: "2.9.1"))
        #expect(Updater.isNewer("v2.5", than: "2.4.9"))
        #expect(!Updater.isNewer("2.4.0", than: "2.4.0"))
        #expect(!Updater.isNewer("2.3.0", than: "2.4.0"))
        #expect(Updater.isNewer("3", than: "2.99.99"))
    }

    @Test func readsTheLatestRelease() throws {
        let release = try Updater.release(from: Data(Self.releaseJSON.utf8))
        #expect(release.version == "2.5.0")
        #expect(release.zip.absoluteString.hasSuffix("bosectl-mac-2.5.0.zip"))
        #expect(release.checksums.absoluteString.hasSuffix("SHA256SUMS.txt"))
        #expect(release.page.absoluteString.hasSuffix("/v2.5.0"))
    }

    @Test func aReleaseWithoutTheZipIsRejected() {
        let json = #"{"tag_name": "v2.5.0", "html_url": "https://x.invalid", "assets": []}"#
        #expect(throws: Updater.Failure.self) { try Updater.release(from: Data(json.utf8)) }
    }

    @Test func findsTheChecksumForAFile() {
        let sums = """
        aaa  bosectl-mac-2.5.0-source.zip
        bbb  bosectl-mac-2.5.0.zip
        """
        #expect(Updater.checksum(for: "bosectl-mac-2.5.0.zip", in: sums) == "bbb")
        #expect(Updater.checksum(for: "missing.zip", in: sums) == nil)
    }

    @Test func checksIntegrity() throws {
        let data = Data("hello".utf8)
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        #expect(Updater.matches(data, sha256: digest))
        #expect(Updater.matches(data, sha256: digest.uppercased()))
        #expect(!Updater.matches(data, sha256: String(repeating: "0", count: 64)))
    }

    @Test func swapsTheAppAndKeepsTheOldOneOnFailure() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("UpdaterTests-\(UUID().uuidString)")
        let installed = root.appendingPathComponent("Applications/bosectl.app")
        let downloaded = root.appendingPathComponent("new/bosectl.app")
        for (app, marker) in [(installed, "old"), (downloaded, "new")] {
            try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
            try marker.write(to: app.appendingPathComponent("marker"), atomically: true, encoding: .utf8)
        }
        try Updater.replace(installed, with: downloaded)
        #expect(try String(contentsOf: installed.appendingPathComponent("marker"), encoding: .utf8) == "new")
        #expect(try FileManager.default.contentsOfDirectory(atPath: installed.deletingLastPathComponent().path) == ["bosectl.app"])

        // A missing download leaves the installed app alone.
        #expect(throws: (any Error).self) { try Updater.replace(installed, with: root.appendingPathComponent("nope.app")) }
        #expect(try String(contentsOf: installed.appendingPathComponent("marker"), encoding: .utf8) == "new")
    }
}
