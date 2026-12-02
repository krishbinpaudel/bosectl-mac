import CryptoKit
import Foundation

/// Manual updates from GitHub Releases. Nothing runs on its own: bosectl only
/// contacts GitHub when the user chooses Check for Updates.
///
/// Installing downloads the release's zip, checks it against the release's
/// SHA256SUMS.txt, checks that the app inside is bosectl at that version with
/// an intact code signature, then swaps it in for the running app.
public enum Updater {
    public static let latestURL = URL(string: "https://api.github.com/repos/krishbinpaudel/bosectl-mac/releases/latest")!
    public static let bundleID = "io.github.krishbinpaudel.bosectl"

    public struct Release: Sendable, Equatable {
        public let version: String
        public let zipName: String
        public let zip: URL
        public let checksums: URL
        public let page: URL

        public init(version: String, zipName: String, zip: URL, checksums: URL, page: URL) {
            self.version = version
            self.zipName = zipName
            self.zip = zip
            self.checksums = checksums
            self.page = page
        }
    }

    public enum Failure: Error, LocalizedError, Equatable {
        case badResponse(String)
        case missingAsset(String)
        case checksumMismatch
        case notBosectl
        case badSignature
        case notWritable(String)

        public var errorDescription: String? {
            switch self {
            case .badResponse(let detail): "GitHub didn't answer as expected (\(detail))."
            case .missingAsset(let name): "The release has no \(name)."
            case .checksumMismatch: "The download doesn't match the release's checksum."
            case .notBosectl: "The download isn't the expected version of bosectl."
            case .badSignature: "The downloaded app's code signature is broken."
            case .notWritable(let path): "bosectl can't replace itself in \(path). Download the new version instead."
            }
        }
    }

    // MARK: Checking

    /// Asks GitHub for the latest release.
    public static func latest() async throws -> Release {
        try release(from: try await fetch(latestURL))
    }

    static func release(from data: Data) throws -> Release {
        struct Payload: Decodable {
            struct Asset: Decodable {
                let name: String
                let browser_download_url: URL
            }
            let tag_name: String
            let html_url: URL
            let assets: [Asset]
        }
        let payload: Payload
        do { payload = try JSONDecoder().decode(Payload.self, from: data) } catch {
            throw Failure.badResponse("unreadable release")
        }
        let version = payload.tag_name.hasPrefix("v") ? String(payload.tag_name.dropFirst()) : payload.tag_name
        let zipName = "bosectl-mac-\(version).zip"
        guard let zip = payload.assets.first(where: { $0.name == zipName }) else { throw Failure.missingAsset(zipName) }
        guard let sums = payload.assets.first(where: { $0.name == "SHA256SUMS.txt" }) else {
            throw Failure.missingAsset("SHA256SUMS.txt")
        }
        return Release(version: version, zipName: zipName, zip: zip.browser_download_url,
                       checksums: sums.browser_download_url, page: payload.html_url)
    }

    /// Numeric comparison of dotted versions; a leading "v" is ignored.
    public static func isNewer(_ candidate: String, than current: String) -> Bool {
        func parts(_ version: String) -> [Int] {
            let trimmed = version.hasPrefix("v") ? String(version.dropFirst()) : version
            return trimmed.split(separator: ".").map { Int($0) ?? 0 }
        }
        let a = parts(candidate), b = parts(current)
        for index in 0..<max(a.count, b.count) {
            let x = index < a.count ? a[index] : 0
            let y = index < b.count ? b[index] : 0
            if x != y { return x > y }
        }
        return false
    }

    // MARK: Installing

    /// Downloads and checks the release. Returns the verified app, in a
    /// temporary folder.
    @concurrent public static func download(_ release: Release) async throws -> URL {
        let sums = String(decoding: try await fetch(release.checksums), as: UTF8.self)
        guard let expected = checksum(for: release.zipName, in: sums) else {
            throw Failure.missingAsset("checksum for \(release.zipName)")
        }
        let zip = try await fetch(release.zip)
        guard matches(zip, sha256: expected) else { throw Failure.checksumMismatch }

        let work = FileManager.default.temporaryDirectory.appendingPathComponent("bosectl-update-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        let archive = work.appendingPathComponent(release.zipName)
        try zip.write(to: archive)
        try run("/usr/bin/ditto", ["-x", "-k", archive.path, work.path])
        let app = work.appendingPathComponent("bosectl.app")

        let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        guard info?["CFBundleIdentifier"] as? String == bundleID,
              info?["CFBundleShortVersionString"] as? String == release.version else { throw Failure.notBosectl }
        do {
            try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path])
        } catch {
            throw Failure.badSignature
        }
        return app
    }

    /// Replaces `installed` with `downloaded`. If anything fails, the
    /// installed app is left (or put back) as it was.
    public static func replace(_ installed: URL, with downloaded: URL) throws {
        let files = FileManager.default
        let folder = installed.deletingLastPathComponent()
        guard files.isWritableFile(atPath: folder.path) else { throw Failure.notWritable(folder.path) }
        let staged = folder.appendingPathComponent(".bosectl-update-\(UUID().uuidString)")
        let backup = folder.appendingPathComponent(".bosectl-previous-\(UUID().uuidString)")
        try files.moveItem(at: downloaded, to: staged)   // same volume as the final location
        do {
            try files.moveItem(at: installed, to: backup)
        } catch {
            try? files.removeItem(at: staged)
            throw error
        }
        do {
            try files.moveItem(at: staged, to: installed)
        } catch {
            try? files.moveItem(at: backup, to: installed)
            try? files.removeItem(at: staged)
            throw error
        }
        try? files.removeItem(at: backup)
    }

    /// Opens `app` once this process has quit. Call, then terminate.
    public static func relaunchAfterExit(_ app: URL) throws {
        let pid = ProcessInfo.processInfo.processIdentifier
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$0\"", app.path]
        try process.run()
    }

    // MARK: Helpers

    static func checksum(for name: String, in sums: String) -> String? {
        for line in sums.split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: " ", omittingEmptySubsequences: true)
            if fields.count == 2, fields[1] == name { return String(fields[0]) }
        }
        return nil
    }

    static func matches(_ data: Data, sha256 expected: String) -> Bool {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() == expected.lowercased()
    }

    private static func fetch(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        request.setValue("bosectl/\(version)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession(configuration: .ephemeral).data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw Failure.badResponse("HTTP \((response as? HTTPURLResponse)?.statusCode ?? 0)")
        }
        return data
    }

    private static func run(_ tool: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw Failure.badResponse("\(tool) failed") }
    }
}
