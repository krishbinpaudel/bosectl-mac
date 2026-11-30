import BMAP
@preconcurrency import IOBluetooth
import Foundation
import Testing
@testable import BoseSystem

private func scratchDefaults() -> UserDefaults {
    let suite = "BosectlTests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    return defaults
}

private func scratchURL() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("BosectlTests-\(UUID().uuidString)")
        .appendingPathComponent("bosectl.log")
}

@Suite @MainActor struct PreferencesTests {
    @Test func preferencesDefaultsMatchLegacy() {
        let prefs = Preferences(defaults: scratchDefaults())
        #expect(prefs.showBatteryInMenuBar == true)
        #expect(prefs.confirmBeforeSwitch == false)
        #expect(prefs.hasCompletedOnboarding == false)
        #expect(prefs.showUnnamedDevices == false)
        #expect(prefs.showCommandTip == true)
        #expect(prefs.showDisconnectedDevices == false)
    }

    @Test func showDisconnectedDevicesPersists() {
        let defaults = scratchDefaults()
        Preferences(defaults: defaults).showDisconnectedDevices = true
        #expect(Preferences(defaults: defaults).showDisconnectedDevices == true)
    }

    @Test func commandTipDismissalPersists() {
        let defaults = scratchDefaults()
        Preferences(defaults: defaults).showCommandTip = false
        #expect(Preferences(defaults: defaults).showCommandTip == false)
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

extension PreferencesTests {
    @Test func remembersTheLastModelAcrossLaunches() {
        let defaults = scratchDefaults()
        #expect(Preferences(defaults: defaults).lastModel == nil)
        Preferences(defaults: defaults).lastModel = "QC2"
        #expect(Preferences(defaults: defaults).lastModel == "QC2")
    }

    @Test func importsBoseBuddySettingsOnce() {
        let legacy = scratchDefaults()
        legacy.set(true, forKey: "hasCompletedOnboarding")
        legacy.set(false, forKey: "showBatteryInMenuBar")
        legacy.set("68:F2:1F:D7:03:D0", forKey: "preferredHeadphones")
        let current = scratchDefaults()
        current.set(true, forKey: "showBatteryInMenuBar")   // already chosen in bosectl: kept

        Preferences.importLegacySettings(from: legacy, into: current)
        let prefs = Preferences(defaults: current)
        #expect(prefs.hasCompletedOnboarding == true)
        #expect(prefs.showBatteryInMenuBar == true)
        #expect(prefs.preferredHeadphones == "68:F2:1F:D7:03:D0")

        // Later changes in BoseBuddy don't leak in again.
        legacy.set(true, forKey: "confirmBeforeSwitch")
        Preferences.importLegacySettings(from: legacy, into: current)
        #expect(Preferences(defaults: current).confirmBeforeSwitch == false)
    }
}

@Suite struct FileLogSinkTests {
    @Test func appLogFileIsOptIn() {
        // Library code and tests must not write the user's log unless the app enables it.
        #expect(Log.writesFile == false)
    }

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

@Suite struct PairedHeadphonesSelectionTests {
    let address = BluetoothAddress(string: "68:F2:1F:D7:03:D0")!
    let other = BluetoothAddress(string: "AC:BF:71:12:34:56")!

    @Test func mergesDuplicateEntriesForOneAddress() {
        // IOBluetooth lists dual-mode headphones twice under one address.
        let entries = [
            PairedHeadphones(address: address, name: "Bosekrish", connected: false, identity: nil),
            PairedHeadphones(address: address, name: "Bosekrish", connected: true,
                             identity: .init(vendorID: 0x9E, productID: 0x4083)),
        ]
        let merged = PairedHeadphonesLocator.merge(entries)
        #expect(merged.count == 1)
        #expect(merged.first?.connected == true)
        #expect(merged.first?.identity?.productID == 0x4083)
    }

    @Test func audioRouteCountsAsConnectedWhenFlagIsWrong() {
        // After pairedDevices(), IOBluetooth reports connected=false even for
        // connected headphones; a CoreAudio output for the address is the evidence.
        let list = [PairedHeadphones(address: address, name: "Bosekrish", connected: false, identity: nil)]
        let chosen = PairedHeadphonesLocator.attachable(list) { $0 == address }
        #expect(chosen?.address == address)
    }

    @Test func prefersReportedConnectionThenAudio() {
        let list = [
            PairedHeadphones(address: other, name: "A", connected: false, identity: nil),
            PairedHeadphones(address: address, name: "B", connected: true, identity: nil),
        ]
        #expect(PairedHeadphonesLocator.attachable(list) { $0 == other }?.address == address)
    }

    @Test func rememberedHeadphonesWinWhenConnected() {
        let list = [
            PairedHeadphones(address: other, name: "A", connected: true, identity: nil),
            PairedHeadphones(address: address, name: "B", connected: true, identity: nil),
        ]
        #expect(PairedHeadphonesLocator.attachable(list, preferred: address) { _ in false }?.address == address)
    }

    @Test func rememberedHeadphonesWithoutConnectionFallBack() {
        let list = [
            PairedHeadphones(address: other, name: "A", connected: true, identity: nil),
            PairedHeadphones(address: address, name: "B", connected: false, identity: nil),
        ]
        #expect(PairedHeadphonesLocator.attachable(list, preferred: address) { _ in false }?.address == other)
    }

    @Test func noEvidenceMeansNoCandidate() {
        let list = [PairedHeadphones(address: address, name: "Bosekrish", connected: false, identity: nil)]
        #expect(PairedHeadphonesLocator.attachable(list) { _ in false } == nil)
    }
}

/// macOS 26 delivers IOBluetooth connect/disconnect callbacks on its own
/// coordinator queue, not the main thread (crash reports 2026-11-21).
@Suite struct BluetoothConnectionObserverTests {
    @Test func acceptsCallbacksOnABackgroundQueue() async throws {
        let observer = BluetoothConnectionObserver()
        // An address no real device has. Registering also reports devices that
        // are already connected, so other events may arrive first.
        let device = try #require(IOBluetoothDevice(addressString: "02-00-00-b0-5e-01"))
        let expected = BluetoothConnectionObserver.Event.connected(BluetoothAddress(string: "02:00:00:B0:5E:01")!)
        DispatchQueue(label: "test.coordinatorQueue").async {
            observer.perform(NSSelectorFromString("deviceConnected:device:"), with: nil, with: device)
        }
        var received = false
        for await event in observer.events where event == expected {
            received = true
            break
        }
        withExtendedLifetime(observer) { #expect(received) }
    }
}
