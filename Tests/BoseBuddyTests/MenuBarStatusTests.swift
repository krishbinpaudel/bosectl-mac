import BoseKit
import Testing
@testable import BoseBuddyCore

@Suite struct MenuBarStatusTests {
    @Test func connectedShowsBatteryText() {
        let status = MenuBarStatus(attached: true, battery: .init(percent: 62, charging: false), showBattery: true)
        #expect(status.symbolName == "headphones")
        #expect(status.batteryText == "62%")
        #expect(status.dimmed == false)
        #expect(status.isLow == false)
        #expect(status.accessibilityLabel == "BoseBuddy, connected, battery 62 percent")
    }

    @Test func lowAndChargingStates() {
        #expect(MenuBarStatus(attached: true, battery: .init(percent: 8, charging: false), showBattery: true).isLow)
        let charging = MenuBarStatus(attached: true, battery: .init(percent: 8, charging: true), showBattery: true)
        #expect(charging.isLow == false)
        #expect(charging.charging)
        #expect(charging.accessibilityLabel == "BoseBuddy, connected, battery 8 percent, charging")
    }

    @Test func batteryHiddenByPreference() {
        let status = MenuBarStatus(attached: true, battery: .init(percent: 62, charging: false), showBattery: false)
        #expect(status.batteryText == nil)
    }

    @Test func disconnectedIsDimmedWithoutBattery() {
        let status = MenuBarStatus(attached: false, battery: nil, showBattery: true)
        #expect(status.dimmed)
        #expect(status.batteryText == nil)
        #expect(status.accessibilityLabel == "BoseBuddy, not connected")
    }
}
