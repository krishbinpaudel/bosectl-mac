import AppKit
import BoseSystem
import Foundation

/// Where an update check stands.
public enum UpdateState: Equatable, Sendable {
    case idle
    case checking
    case available(Updater.Release)
    case installing
}

/// The steps of a manual update, replaceable in tests.
public struct UpdateActions {
    var currentVersion: String
    var installedApp: URL
    var latest: () async throws -> Updater.Release
    var download: (Updater.Release) async throws -> URL
    var replace: (URL, URL) throws -> Void
    var relaunch: (URL) throws -> Void
    var quit: @MainActor () -> Void

    @MainActor static let live = UpdateActions(
        currentVersion: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0",
        installedApp: Bundle.main.bundleURL,
        latest: { try await Updater.latest() },
        download: { try await Updater.download($0) },
        replace: { try Updater.replace($0, with: $1) },
        relaunch: { try Updater.relaunchAfterExit($0) },
        quit: { NSApp.terminate(nil) }
    )
}

extension AppModel {
    /// Asks GitHub for a newer release. Only runs when the user asks.
    public func checkForUpdates() async {
        guard update == .idle || isAvailable else { return }
        message = nil
        update = .checking
        do {
            let release = try await updates.latest()
            if Updater.isNewer(release.version, than: updates.currentVersion) {
                Log.record("Update available: \(release.version)")
                update = .available(release)
            } else {
                update = .idle
                message = .upToDate(updates.currentVersion)
            }
        } catch {
            update = .idle
            message = .updateFailed(error.localizedDescription)
        }
    }

    /// Downloads, checks and installs the available release, then relaunches.
    public func installUpdate() async {
        guard case .available(let release) = update else { return }
        guard updates.installedApp.pathExtension == "app" else {
            message = .updateFailed("Only an installed bosectl.app can update itself.")
            return
        }
        message = nil
        update = .installing
        do {
            let app = try await updates.download(release)
            try updates.replace(updates.installedApp, app)
            Log.record("Updated to \(release.version); relaunching")
            try updates.relaunch(updates.installedApp)
            updates.quit()
        } catch {
            Log.record("Update to \(release.version) failed: \(error.localizedDescription)", level: .error)
            update = .available(release)
            message = .updateFailed(error.localizedDescription)
        }
    }

    public func dismissUpdate() {
        if isAvailable { update = .idle }
    }

    private var isAvailable: Bool {
        if case .available = update { true } else { false }
    }
}
