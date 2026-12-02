import AppKit
import Foundation

/// Sets up the Hammerspoon helper (`extras/hammerspoon/bosectl.lua`, shipped
/// in the app's Resources) that runs bosectl only while the headphones are
/// connected: copies the script into Hammerspoon's config folder and adds
/// `require("bosectl").start()` to its config file unless it's already there.
/// Nothing else in the user's config is touched.
public struct HammerspoonHelper: Sendable {
    public enum Status: Equatable, Sendable {
        /// Hammerspoon isn't installed, or this build has no script to install.
        case unavailable
        case notInstalled
        /// Set up, but the script differs from the one this version ships.
        case outdated
        case installed
    }

    public static let bundleID = "org.hammerspoon.Hammerspoon"
    public static let requireLine = #"require("bosectl").start()"#
    static let scriptName = "bosectl.lua"

    /// The file Hammerspoon loads on start, normally `~/.hammerspoon/init.lua`.
    public let configFile: URL
    /// The script to install; nil when the app was built without it.
    public let script: URL?

    public var configDirectory: URL { configFile.deletingLastPathComponent() }
    var installedScript: URL { configDirectory.appendingPathComponent(Self.scriptName) }

    public init(configFile: URL = HammerspoonHelper.defaultConfigFile(),
                script: URL? = Bundle.main.url(forResource: "bosectl", withExtension: "lua")) {
        self.configFile = configFile
        self.script = script
    }

    public init(configDirectory: URL, script: URL?) {
        self.init(configFile: configDirectory.appendingPathComponent("init.lua"), script: script)
    }

    /// Hammerspoon's config file, honouring a custom location chosen with
    /// `defaults write org.hammerspoon.Hammerspoon MJConfigFile`.
    public static func defaultConfigFile() -> URL {
        let custom = UserDefaults(suiteName: bundleID)?.string(forKey: "MJConfigFile")
        return configFile(configFile: custom, home: FileManager.default.homeDirectoryForCurrentUser)
    }

    static func configFile(configFile custom: String?, home: URL) -> URL {
        guard let custom, !custom.isEmpty else {
            return home.appendingPathComponent(".hammerspoon/init.lua")
        }
        if custom.hasPrefix("~/") { return home.appendingPathComponent(String(custom.dropFirst(2))) }
        return URL(fileURLWithPath: custom)
    }

    static func configDirectory(configFile custom: String?, home: URL) -> URL {
        configFile(configFile: custom, home: home).deletingLastPathComponent()
    }

    /// Whether `config` already loads the helper (ignoring commented-out lines).
    static func loadsHelper(_ config: String) -> Bool {
        config.split(whereSeparator: \.isNewline).contains { line in
            let code = line.trimmingCharacters(in: .whitespaces)
            return !code.hasPrefix("--")
                && code.contains(/require\s*\(?\s*["']bosectl["']/)
        }
    }

    public func status(hammerspoonInstalled: Bool) -> Status {
        guard hammerspoonInstalled, let script, let wanted = try? Data(contentsOf: script) else {
            return .unavailable
        }
        let config = (try? String(contentsOf: configFile, encoding: .utf8)) ?? ""
        guard Self.loadsHelper(config), let current = try? Data(contentsOf: installedScript) else {
            return .notInstalled
        }
        return current == wanted ? .installed : .outdated
    }

    /// Copies the script (replacing an older copy) and adds the require line
    /// to the config file if it isn't there yet.
    public func install() throws {
        guard let script else { throw CocoaError(.fileNoSuchFile) }
        let files = FileManager.default
        try files.createDirectory(at: configDirectory, withIntermediateDirectories: true)

        let wanted = try Data(contentsOf: script)
        if (try? Data(contentsOf: installedScript)) != wanted {
            try wanted.write(to: installedScript, options: .atomic)
        }

        var config = (try? String(contentsOf: configFile, encoding: .utf8)) ?? ""
        guard !Self.loadsHelper(config) else { return }
        if !config.isEmpty, !config.hasSuffix("\n") { config += "\n" }
        config += "-- bosectl: show its menu bar icon only while the headphones are connected\n"
        config += Self.requireLine + "\n"
        try config.write(to: configFile, atomically: true, encoding: .utf8)
    }
}

/// The Hammerspoon app itself.
@MainActor
public enum HammerspoonApp {
    public static var isInstalled: Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: HammerspoonHelper.bundleID) != nil
    }

    /// Restarts Hammerspoon (or starts it) so it loads the changed config.
    public static func reload() async {
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: HammerspoonHelper.bundleID) {
            app.terminate()
            for _ in 0..<50 where !app.isTerminated { try? await Task.sleep(for: .milliseconds(100)) }
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: HammerspoonHelper.bundleID) else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
    }
}
