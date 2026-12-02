import Foundation
import Testing
@testable import BoseSystem

@Suite struct HammerspoonHelperTests {
    let config: URL
    let script: URL

    init() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("HammerspoonTests-\(UUID().uuidString)")
        config = root.appendingPathComponent(".hammerspoon")
        script = root.appendingPathComponent("bosectl.lua")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try "-- bosectl helper v2\n".write(to: script, atomically: true, encoding: .utf8)
    }

    var helper: HammerspoonHelper { HammerspoonHelper(configDirectory: config, script: script) }

    func read(_ name: String) throws -> String {
        try String(contentsOf: config.appendingPathComponent(name), encoding: .utf8)
    }

    func write(_ name: String, _ text: String) throws {
        try FileManager.default.createDirectory(at: config, withIntermediateDirectories: true)
        try text.write(to: config.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }

    @Test func unavailableWithoutHammerspoonOrScript() {
        #expect(helper.status(hammerspoonInstalled: false) == .unavailable)
        #expect(HammerspoonHelper(configDirectory: config, script: nil).status(hammerspoonInstalled: true) == .unavailable)
    }

    @Test func installsIntoAMissingConfig() throws {
        #expect(helper.status(hammerspoonInstalled: true) == .notInstalled)
        try helper.install()
        #expect(try read("bosectl.lua") == "-- bosectl helper v2\n")
        #expect(try read("init.lua").contains(HammerspoonHelper.requireLine))
        #expect(helper.status(hammerspoonInstalled: true) == .installed)
    }

    @Test func appendsToAnExistingConfigWithoutTouchingIt() throws {
        try write("init.lua", "require(\"layouts\").start()")   // no trailing newline
        try helper.install()
        let lines = try read("init.lua").split(separator: "\n", omittingEmptySubsequences: false)
        #expect(lines.first == "require(\"layouts\").start()")
        #expect(lines.filter { $0 == HammerspoonHelper.requireLine[...] }.count == 1)
    }

    @Test func doesNotAddTheLineTwice() throws {
        try write("init.lua", "require('bosectl').start()\nrequire(\"meeting\").start()\n")
        try helper.install()
        #expect(try read("init.lua") == "require('bosectl').start()\nrequire(\"meeting\").start()\n")
        try helper.install()
        #expect(try read("init.lua").components(separatedBy: "bosectl").count == 2)
    }

    @Test func recognisesTheLineInItsUsualForms() {
        #expect(HammerspoonHelper.loadsHelper("require(\"bosectl\").start()"))
        #expect(HammerspoonHelper.loadsHelper("local b = require 'bosectl'\nb.start()"))
        #expect(HammerspoonHelper.loadsHelper("  require( \"bosectl\" ).start()"))
        #expect(!HammerspoonHelper.loadsHelper("-- require(\"bosectl\").start()"))
        #expect(!HammerspoonHelper.loadsHelper("require(\"bosectl2\").start()"))
        #expect(!HammerspoonHelper.loadsHelper(""))
    }

    @Test func aChangedScriptIsOutdatedAndInstallUpdatesIt() throws {
        try write("init.lua", HammerspoonHelper.requireLine + "\n")
        try write("bosectl.lua", "-- bosectl helper v1\n")
        #expect(helper.status(hammerspoonInstalled: true) == .outdated)
        try helper.install()
        #expect(try read("bosectl.lua") == "-- bosectl helper v2\n")
        #expect(try read("init.lua") == HammerspoonHelper.requireLine + "\n")
        #expect(helper.status(hammerspoonInstalled: true) == .installed)
    }

    @Test func scriptWithoutTheLineIsNotInstalled() throws {
        try write("bosectl.lua", "-- bosectl helper v2\n")
        #expect(helper.status(hammerspoonInstalled: true) == .notInstalled)
    }

    @Test func followsACustomConfigFile() {
        let custom = HammerspoonHelper.configDirectory(configFile: "~/dotfiles/hs/init.lua", home: URL(fileURLWithPath: "/Users/me"))
        #expect(custom.path == "/Users/me/dotfiles/hs")
        let standard = HammerspoonHelper.configDirectory(configFile: nil, home: URL(fileURLWithPath: "/Users/me"))
        #expect(standard.path == "/Users/me/.hammerspoon")
    }
}
