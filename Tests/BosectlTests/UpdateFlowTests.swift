import BoseSystem
import Foundation
import Testing
@testable import BosectlCore

@Suite @MainActor struct UpdateFlowTests {
    let release = Updater.Release(version: "2.5.0", zipName: "bosectl-mac-2.5.0.zip",
                                  zip: URL(string: "https://x.invalid/a.zip")!,
                                  checksums: URL(string: "https://x.invalid/SHA256SUMS.txt")!,
                                  page: URL(string: "https://x.invalid/v2.5.0")!)

    func app(current: String = "2.4.0", latest: Result<Updater.Release, Error>,
             steps: Steps = Steps()) -> AppModel {
        let env = FakeEnvironment(connected: false)
        let model = AppModel(preferences: Preferences(defaults: UserDefaults(suiteName: "BosectlTests.\(UUID().uuidString)")!),
                             coordinator: ConnectionCoordinator(environment: env), environment: env)
        model.updates = UpdateActions(
            currentVersion: current,
            installedApp: URL(fileURLWithPath: "/Applications/bosectl.app"),
            latest: { try latest.get() },
            download: { _ in steps.log.append("download"); if let e = steps.downloadError { throw e }; return URL(fileURLWithPath: "/tmp/new.app") },
            replace: { _, _ in steps.log.append("replace") },
            relaunch: { _ in steps.log.append("relaunch") },
            quit: { steps.log.append("quit") }
        )
        return model
    }

    final class Steps {
        var log: [String] = []
        var downloadError: Error?
    }

    @Test func offersANewerRelease() async {
        let model = app(latest: .success(release))
        await model.checkForUpdates()
        #expect(model.update == .available(release))
    }

    @Test func saysWhenUpToDate() async {
        let model = app(current: "2.5.0", latest: .success(release))
        await model.checkForUpdates()
        #expect(model.update == .idle)
        #expect(model.message == .upToDate("2.5.0"))
    }

    @Test func reportsAFailedCheck() async {
        let model = app(latest: .failure(Updater.Failure.badResponse("HTTP 500")))
        await model.checkForUpdates()
        #expect(model.update == .idle)
        guard case .updateFailed = model.message else { Issue.record("no failure shown"); return }
    }

    @Test func installsThenRelaunches() async {
        let steps = Steps()
        let model = app(latest: .success(release), steps: steps)
        await model.checkForUpdates()
        await model.installUpdate()
        #expect(steps.log == ["download", "replace", "relaunch", "quit"])
    }

    @Test func aFailedDownloadChangesNothing() async {
        let steps = Steps()
        steps.downloadError = Updater.Failure.checksumMismatch
        let model = app(latest: .success(release), steps: steps)
        await model.checkForUpdates()
        await model.installUpdate()
        #expect(steps.log == ["download"])
        #expect(model.update == .available(release))
        #expect(model.message == .updateFailed(Updater.Failure.checksumMismatch.localizedDescription))
    }
}
