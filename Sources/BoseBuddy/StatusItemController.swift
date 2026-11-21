import AppKit
import BoseBuddyCore
import BoseKit
import Observation
import SwiftUI

/// The menu bar item and its popover.
@MainActor
final class StatusItemController: NSObject, NSPopoverDelegate {
    private let model: AppModel
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    /// Watches clicks in other apps while the panel is open. `.transient`
    /// alone relies on BoseBuddy being the active app, and since macOS 14
    /// `NSApp.activate()` is only a request, so the panel could stay open.
    private var outsideClickMonitor: Any?

    init(model: AppModel, actions: PopoverActions) {
        self.model = model
        super.init()

        if let button = item.button {
            button.image = Self.menuIcon()
            button.imagePosition = .imageLeading
            button.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)
            button.target = self
            button.action = #selector(toggle)
            button.toolTip = "BoseBuddy"
        }

        popover.behavior = .transient
        popover.delegate = self
        let hosting = NSHostingController(rootView: PopoverView(model: model, actions: actions))
        hosting.sizingOptions = .preferredContentSize
        popover.contentViewController = hosting

        observe()
    }

    func showPopover() {
        guard let button = item.button, !popover.isShown else { return }
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
            [weak self] _ in
            MainActor.assumeIsolated { self?.popover.performClose(nil) }
        }
        model.popoverOpened()
    }

    @objc private func toggle() {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            showPopover()
        }
    }

    func popoverDidClose(_ notification: Notification) {
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        outsideClickMonitor = nil
        model.popoverClosed()
    }

    /// Re-renders the menu bar title whenever the state it reads changes.
    private func observe() {
        withObservationTracking {
            render()
        } onChange: { [weak self] in
            Task { @MainActor in self?.observe() }
        }
    }

    private func render() {
        guard let button = item.button else { return }
        let attached = model.coordinator.session != nil
        let battery = model.snapshot?[Battery.self]
        button.appearsDisabled = !attached
        if attached, model.preferences.showBatteryInMenuBar, let battery {
            button.title = " \(battery.percent)%"
        } else {
            button.title = ""
        }
        button.setAccessibilityLabel(attached ? "BoseBuddy, connected" : "BoseBuddy, not connected")
    }

    /// The Bose mark as a template image, so macOS tints it for the menu bar.
    private static func menuIcon() -> NSImage? {
        let image = Bundle.main.image(forResource: "MenuIcon") ?? NSImage(systemSymbolName: "headphones",
                                                                          accessibilityDescription: "BoseBuddy")
        image?.isTemplate = true
        image?.size = NSSize(width: 18, height: 18)
        return image
    }
}
