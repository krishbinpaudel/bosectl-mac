import AppKit
import Foundation
import Testing
@testable import BoseSystem

@Suite @MainActor struct GlobalShortcutTests {
    @Test func defaultIsControlOptionN() {
        #expect(GlobalShortcut.cycleModesDefault.keyCode == 45)
        #expect(GlobalShortcut.cycleModesDefault.modifiers == [.control, .option])
        #expect(GlobalShortcut.cycleModesDefault.symbols(keyName: "N") == "⌃⌥N")
    }

    @Test func symbolsFollowMacOrder() {
        let shortcut = GlobalShortcut(keyCode: 45, modifiers: [.command, .shift, .option, .control])
        #expect(shortcut.symbols(keyName: "N") == "⌃⌥⇧⌘N")
    }

    @Test func needsCommandControlOrOption() {
        #expect(!GlobalShortcut(keyCode: 45, modifiers: []).isUsable)
        #expect(!GlobalShortcut(keyCode: 45, modifiers: [.shift]).isUsable)
        #expect(GlobalShortcut(keyCode: 45, modifiers: [.option, .shift]).isUsable)
    }

    @Test func ignoresModifiersThatArentChords() {
        let shortcut = GlobalShortcut(keyCode: 45, modifiers: [.control, .capsLock, .function, .numericPad])
        #expect(shortcut.modifiers == [.control])
    }

    @Test func storedFormRoundTrips() {
        let shortcut = GlobalShortcut(keyCode: 17, modifiers: [.command, .option])
        #expect(GlobalShortcut(stored: shortcut.stored) == shortcut)
        #expect(GlobalShortcut(stored: "garbage") == nil)
    }

    @Test func namesSpecialKeys() {
        #expect(GlobalShortcut.keyName(for: 49) == "Space")
        #expect(GlobalShortcut.keyName(for: 122) == "F1")
        #expect(GlobalShortcut.keyName(for: 126) == "↑")
    }
}

extension PreferencesTests {
    @Test func modeShortcutDefaultsAndCanBeChangedOrRemoved() {
        let defaults = UserDefaults(suiteName: "BosectlTests.\(UUID().uuidString)")!
        #expect(Preferences(defaults: defaults).modeShortcut == .cycleModesDefault)
        let custom = GlobalShortcut(keyCode: 17, modifiers: [.command, .option])
        Preferences(defaults: defaults).modeShortcut = custom
        #expect(Preferences(defaults: defaults).modeShortcut == custom)
        Preferences(defaults: defaults).modeShortcut = nil
        #expect(Preferences(defaults: defaults).modeShortcut == nil)
    }
}
