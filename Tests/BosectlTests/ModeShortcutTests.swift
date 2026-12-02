import BMAP
import BoseKit
import BoseSystem
import Foundation
import Synchronization
import Testing
@testable import BosectlCore

@Suite struct NoiseModeCycleTests {
    let modes = [NoiseModes.Mode(index: 0, name: "Quiet", cncLevel: 0),
                 NoiseModes.Mode(index: 1, name: "Aware", cncLevel: 10),
                 NoiseModes.Mode(index: 4, name: "Commute", cncLevel: 3)]

    @Test func goesToTheNextModeAndWraps() {
        #expect(NoiseModeCycle.next(after: 0, in: modes)?.name == "Aware")
        #expect(NoiseModeCycle.next(after: 1, in: modes)?.name == "Commute")
        #expect(NoiseModeCycle.next(after: 4, in: modes)?.name == "Quiet")
    }

    @Test func customSettingsStartFromTheFirstMode() {
        #expect(NoiseModeCycle.next(after: nil, in: modes)?.name == "Quiet")
        #expect(NoiseModeCycle.next(after: 0, in: []) == nil)
    }

    @Test func classicGoesOffLowHigh() {
        #expect(NoiseModeCycle.next(after: .off) == .low)
        #expect(NoiseModeCycle.next(after: .low) == .high)
        #expect(NoiseModeCycle.next(after: .high) == .off)
    }
}

@Suite @MainActor struct CycleNoiseModeTests {
    @Test func switchesToTheNextModeAndNamesIt() async {
        let env = FakeEnvironment()
        let suite = "BosectlTests.\(UUID().uuidString)"
        let coordinator = ConnectionCoordinator(environment: env)
        let model = AppModel(preferences: Preferences(defaults: UserDefaults(suiteName: suite)!),
                             coordinator: coordinator, environment: env)
        coordinator.start()
        #expect(await eventually { coordinator.snapshot?.phase == .ready })
        let shown = await model.cycleNoiseMode()
        #expect(shown == "Aware")
        #expect(await eventually { model.snapshot?[NoiseModes.self]?.current == 1 })
    }

    @Test func saysWhenNotConnected() async {
        let env = FakeEnvironment(connected: false, audio: false)
        let coordinator = ConnectionCoordinator(environment: env)
        let model = AppModel(preferences: Preferences(defaults: UserDefaults(suiteName: "BosectlTests.\(UUID().uuidString)")!),
                             coordinator: coordinator, environment: env)
        #expect(await model.cycleNoiseMode() == "Not Connected")
    }
}
