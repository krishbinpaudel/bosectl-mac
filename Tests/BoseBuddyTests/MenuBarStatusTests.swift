import BoseKit
import CoreGraphics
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

/// Clicking the menu bar item while the panel is open must close it, not
/// close-then-reopen (what `NSPopover.transient` did).
@Suite struct PanelDismissalTests {
    @Test func statusItemClickTogglesInsteadOfDismissing() {
        #expect(PanelDismissal.action(for: .statusItem, panelShown: true) == .close)
        #expect(PanelDismissal.action(for: .statusItem, panelShown: false) == .open)
    }

    @Test func clicksElsewhereCloseAnOpenPanel() {
        #expect(PanelDismissal.action(for: .otherApp, panelShown: true) == .close)
        #expect(PanelDismissal.action(for: .otherWindow, panelShown: true) == .close)
        #expect(PanelDismissal.action(for: .appDeactivated, panelShown: true) == .close)
        #expect(PanelDismissal.action(for: .escapeKey, panelShown: true) == .close)
    }

    @Test func clicksInsideThePanelOrItsAlertsKeepItOpen() {
        #expect(PanelDismissal.action(for: .panel, panelShown: true) == .none)
        #expect(PanelDismissal.action(for: .panelAttachment, panelShown: true) == .none)
    }

    @Test func nothingHappensWhileClosed() {
        #expect(PanelDismissal.action(for: .otherApp, panelShown: false) == .none)
        #expect(PanelDismissal.action(for: .escapeKey, panelShown: false) == .none)
    }
}

/// macOS 26 reports a click on BoseBuddy's own menu bar item to the
/// other-apps monitor too (log 2026-11-21): mouse-down closed the panel and
/// the item's mouse-up action reopened it.
@Suite struct PanelGlobalClickTests {
    let item = CGRect(x: 1200, y: 1050, width: 60, height: 30)

    @Test func clickOnOwnMenuBarItemIsNotAClickElsewhere() {
        #expect(PanelDismissal.globalClick(at: CGPoint(x: 1230, y: 1065), statusItemFrame: item) == .statusItemArea)
    }

    @Test func clickAnywhereElseIsAnotherApp() {
        #expect(PanelDismissal.globalClick(at: CGPoint(x: 400, y: 300), statusItemFrame: item) == .otherApp)
        #expect(PanelDismissal.globalClick(at: CGPoint(x: 400, y: 300), statusItemFrame: nil) == .otherApp)
    }

    @Test func statusItemAreaLeavesThePanelToTheItemsAction() {
        #expect(PanelDismissal.action(for: .statusItemArea, panelShown: true) == .none)
    }
}

@Suite struct PanelPlacementTests {
    let screen = CGRect(x: 0, y: 0, width: 1512, height: 944)   // visible frame, below the menu bar
    let size = CGSize(width: 320, height: 600)

    @Test func centredUnderTheIconWithAGap() {
        let icon = CGRect(x: 1000, y: 945, width: 40, height: 37)
        let frame = PanelPlacement.frame(size: size, statusItemFrame: icon, visibleFrame: screen)
        #expect(frame.midX == icon.midX)
        #expect(frame.maxY == icon.minY - PanelPlacement.gap)
        #expect(frame.size == size)
    }

    @Test func keptOnScreenNearTheRightEdge() {
        let icon = CGRect(x: 1480, y: 945, width: 30, height: 37)
        let frame = PanelPlacement.frame(size: size, statusItemFrame: icon, visibleFrame: screen)
        #expect(frame.maxX == screen.maxX - PanelPlacement.margin)
    }

    @Test func keptOnScreenNearTheLeftEdge() {
        let icon = CGRect(x: 10, y: 945, width: 30, height: 37)
        let frame = PanelPlacement.frame(size: size, statusItemFrame: icon, visibleFrame: screen)
        #expect(frame.minX == screen.minX + PanelPlacement.margin)
    }

    @Test func tallerThanTheScreenIsCappedAtTheBottomMargin() {
        let icon = CGRect(x: 1000, y: 945, width: 40, height: 37)
        let frame = PanelPlacement.frame(size: CGSize(width: 320, height: 2000), statusItemFrame: icon, visibleFrame: screen)
        #expect(frame.minY == screen.minY + PanelPlacement.margin)
        #expect(frame.maxY == icon.minY - PanelPlacement.gap)
    }
}
