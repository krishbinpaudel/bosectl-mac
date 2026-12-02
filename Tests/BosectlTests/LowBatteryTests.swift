import BMAP
import BoseKit
import BoseSystem
import Foundation
import Testing
@testable import BosectlCore

@Suite struct LowBatteryAlertsTests {
    /// Feeds levels in order; returns the thresholds alerted.
    func run(_ levels: [Int], charging: Set<Int> = [], from alerted: Int? = nil) -> [Int] {
        var alerted = alerted
        var alerts: [Int] = []
        for (step, percent) in levels.enumerated() {
            let next = LowBatteryAlerts.next(percent: percent, charging: charging.contains(step), alerted: alerted)
            if let alert = next.alert { alerts.append(alert) }
            alerted = next.alerted
        }
        return alerts
    }

    @Test func alertsAtTwentyThenTen() {
        #expect(run([40, 21, 20, 19, 15, 11, 10, 9, 5]) == [20, 10])
    }

    @Test func connectingWhenAlreadyLowAlertsOnceForTheLowestLevel() {
        #expect(run([8, 7]) == [10])
    }

    @Test func aWobbleDoesNotRepeatTheAlert() {
        #expect(run([20, 21, 20, 22, 20]) == [20])
    }

    @Test func chargingSilencesAlertsAndRechargingResetsThem() {
        #expect(run([20, 18, 30, 20], charging: [1, 2]) == [20, 20])
    }

    @Test func pluggedInWhileLowIsQuiet() {
        #expect(run([15, 10], charging: [0, 1]) == [])
    }

    @Test func rememberedAlertIsNotRepeatedAfterRelaunch() {
        #expect(run([15], from: 20) == [])
        #expect(run([9], from: 20) == [10])
    }
}

@Suite @MainActor struct LowBatteryNotificationTests {
    final class Recorder: BatteryNotifier {
        var posted: [(title: String, body: String)] = []
        func post(title: String, body: String) async { posted.append((title, body)) }
    }

    func app(battery: UInt8, enabled: Bool = true) -> (AppModel, ConnectionCoordinator, Recorder, Preferences) {
        let model = PreviewFixtures.QCModel()
        model.update { $0.battery = battery }
        let env = FakeEnvironment(model: model)
        let preferences = Preferences(defaults: UserDefaults(suiteName: "BosectlTests.\(UUID().uuidString)")!)
        preferences.lowBatteryNotifications = enabled
        let coordinator = ConnectionCoordinator(environment: env)
        let app = AppModel(preferences: preferences, coordinator: coordinator, environment: env)
        let recorder = Recorder()
        app.batteryNotifier = recorder
        return (app, coordinator, recorder, preferences)
    }

    @Test func notifiesWhenLowAndRemembersIt() async {
        let (model, coordinator, recorder, preferences) = app(battery: 10)
        coordinator.start()
        #expect(await eventually { !recorder.posted.isEmpty })
        #expect(recorder.posted.first?.title == "Low Battery")
        #expect(recorder.posted.first?.body == "Bose QC Headphones: 10% battery remaining.")
        #expect(preferences.lowBatteryAlerted[FakeEnvironment.headphonesAddress.description] == 10)
        withExtendedLifetime(model) {}
    }

    @Test func staysQuietWhenTurnedOffOrNotLow() async throws {
        let (quietModel, quiet, offRecorder, _) = app(battery: 10, enabled: false)
        quiet.start()
        let (healthyModel, healthy, healthyRecorder, _) = app(battery: 60)
        healthy.start()
        #expect(await eventually { quiet.snapshot?.phase == .ready && healthy.snapshot?.phase == .ready })
        try await Task.sleep(for: .milliseconds(100))
        #expect(offRecorder.posted.isEmpty)
        #expect(healthyRecorder.posted.isEmpty)
        withExtendedLifetime((quietModel, healthyModel)) {}
    }
}
