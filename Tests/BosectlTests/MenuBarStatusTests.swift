import BoseKit
import CoreGraphics
import Testing
@testable import BosectlCore

@Suite struct MenuBarStatusTests {
    let qc2 = ProductIdentity(vendorID: ProductIdentity.boseVendorID, productID: 0x4083)

    @Test func connectedShowsModelAndBatteryLevel() {
        let status = MenuBarStatus(attached: true, identity: qc2, battery: .init(percent: 62, charging: false), showBattery: true)
        #expect(status.symbolName == "headphones")
        #expect(status.model == "QC2")
        #expect(status.batteryLevel == 0.62)
        #expect(status.batteryTint == .plain)
        #expect(status.dimmed == false)
        #expect(status.accessibilityLabel == "bosectl, QC2 connected, battery 62 percent")
    }

    @Test func modelReplacesTheIconWhenKnown() {
        #expect(MenuBarStatus(attached: true, identity: qc2, battery: nil, showBattery: true).showsSymbol == false)
        #expect(MenuBarStatus(attached: true, identity: nil, battery: nil, showBattery: true).showsSymbol)
        #expect(MenuBarStatus(attached: false, identity: qc2, battery: nil, showBattery: true).showsSymbol == false)
    }

    // The item keeps one shape from launch to connected, so the menu bar
    // doesn't shift: the model is shown (dimmed) before attaching, falling
    // back to the one remembered from last time, and the battery row's space
    // is kept while the level isn't known yet.
    @Test func remembersTheModelBeforeTheHeadphonesAreKnown() {
        let launching = MenuBarStatus(attached: false, identity: nil, rememberedModel: "QC2", battery: nil, showBattery: true)
        #expect(launching.model == "QC2")
        #expect(launching.dimmed)
        let known = MenuBarStatus(attached: true, identity: qc2, rememberedModel: "QC", battery: nil, showBattery: true)
        #expect(known.model == "QC2")
    }

    @Test func batteryRowIsReservedWhileTheLevelIsUnknown() {
        #expect(MenuBarStatus(attached: false, identity: qc2, battery: nil, showBattery: true).reservesBatteryRow)
        #expect(MenuBarStatus(attached: true, identity: qc2, battery: nil, showBattery: true).reservesBatteryRow)
        #expect(MenuBarStatus(attached: true, identity: qc2, battery: nil, showBattery: false).reservesBatteryRow == false)
    }

    @Test func unknownProductShowsNoModel() {
        let other = ProductIdentity(vendorID: ProductIdentity.boseVendorID, productID: 0x1234)
        #expect(MenuBarStatus(attached: true, identity: other, battery: nil, showBattery: true).model == nil)
        #expect(MenuBarStatus(attached: true, identity: nil, battery: nil, showBattery: true).model == nil)
    }

    @Test func colourOnlyWhenLowOrCharging() {
        let low = MenuBarStatus(attached: true, identity: qc2, battery: .init(percent: 8, charging: false), showBattery: true)
        #expect(low.batteryTint == .low)
        let charging = MenuBarStatus(attached: true, identity: qc2, battery: .init(percent: 8, charging: true), showBattery: true)
        #expect(charging.batteryTint == .charging)
        #expect(charging.accessibilityLabel == "bosectl, QC2 connected, battery 8 percent, charging")
        let fine = MenuBarStatus(attached: true, identity: qc2, battery: .init(percent: 11, charging: false), showBattery: true)
        #expect(fine.batteryTint == .plain)
    }

    @Test func levelIsClampedToTheBar() {
        let status = MenuBarStatus(attached: true, identity: qc2, battery: .init(percent: 140, charging: false), showBattery: true)
        #expect(status.batteryLevel == 1)
    }

    @Test func batteryHiddenByPreference() {
        let status = MenuBarStatus(attached: true, identity: qc2, battery: .init(percent: 62, charging: false), showBattery: false)
        #expect(status.batteryLevel == nil)
        #expect(status.model == "QC2")
    }

    @Test func disconnectedIsDimmedWithoutBattery() {
        let status = MenuBarStatus(attached: false, identity: qc2, battery: .init(percent: 62, charging: false), showBattery: true)
        #expect(status.dimmed)
        #expect(status.model == "QC2")
        #expect(status.batteryLevel == nil)
        #expect(status.accessibilityLabel == "bosectl, not connected")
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

/// macOS 26 reports a click on bosectl's own menu bar item to the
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
