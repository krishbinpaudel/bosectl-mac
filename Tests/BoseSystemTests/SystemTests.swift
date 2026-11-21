import BMAP
import Foundation
import Testing
@testable import BoseSystem

private func scratchDefaults() -> UserDefaults {
    let suite = "BoseBuddyTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    return defaults
}

private func scratchURL() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("BoseBuddyTests-\(UUID().uuidString)")
        .appendingPathComponent("BoseBuddy.log")
}

@Suite @MainActor struct PreferencesTests {
    @Test func preferencesDefaultsMatchLegacy() {
        let prefs = Preferences(defaults: scratchDefaults())
        #expect(prefs.showBatteryInMenuBar == true)
        #expect(prefs.confirmBeforeSwitch == false)
        #expect(prefs.hasCompletedOnboarding == false)
        #expect(prefs.showUnnamedDevices == false)
    }

    @Test func preferencesPersistUnderLegacyKeys() {
        let defaults = scratchDefaults()
        let prefs = Preferences(defaults: defaults)
        prefs.showBatteryInMenuBar = false
        prefs.confirmBeforeSwitch = true
        prefs.hasCompletedOnboarding = true
        prefs.showUnnamedDevices = true
        #expect(defaults.object(forKey: "showBatteryInMenuBar") as? Bool == false)
        #expect(defaults.object(forKey: "confirmBeforeSwitch") as? Bool == true)
        #expect(defaults.object(forKey: "hasCompletedOnboarding") as? Bool == true)
        #expect(defaults.object(forKey: "showUnnamedDevices") as? Bool == true)
        let reloaded = Preferences(defaults: defaults)
        #expect(reloaded.showBatteryInMenuBar == false)
        #expect(reloaded.confirmBeforeSwitch == true)
    }
}

@Suite struct FileLogSinkTests {
    @Test func fileSinkTail() {
        let sink = FileLogSink(url: scratchURL(), maxBytes: 10_000)
        for index in 1...5 { sink.write("line \(index)") }
        let tail = sink.tail(2)
        #expect(tail.count == 2)
        #expect(tail[0].hasSuffix("line 4"))
        #expect(tail[1].hasSuffix("line 5"))
    }

    @Test func fileSinkRotatesAtCap() throws {
        let url = scratchURL()
        let sink = FileLogSink(url: url, maxBytes: 200)
        for index in 1...40 { sink.write("rotation test line \(index)") }
        let size = try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int ?? 0
        #expect(size <= 200)
        #expect(FileManager.default.fileExists(atPath: url.path + ".1"))
        #expect(sink.tail(1).first?.hasSuffix("line 40") == true)
    }
}

@Suite struct AudioRouteMatchingTests {
    let address = BluetoothAddress(string: "AC:BF:71:12:34:56")!

    @Test func matchesBluetoothUIDWithDashes() {
        #expect(AudioRouteObserver.uid("AC-BF-71-12-34-56:output", matches: address))
        #expect(AudioRouteObserver.uid("ac-bf-71-12-34-56:input", matches: address))
    }

    @Test func matchesBluetoothUIDWithColons() {
        #expect(AudioRouteObserver.uid("AC:BF:71:12:34:56", matches: address))
    }

    @Test func rejectsOtherDevices() {
        #expect(!AudioRouteObserver.uid("BuiltInSpeakerDevice", matches: address))
        #expect(!AudioRouteObserver.uid("AC-BF-71-12-34-57:output", matches: address))
    }
}
