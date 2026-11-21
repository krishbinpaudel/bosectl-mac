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
            // Hop explicitly rather than assume which thread AppKit uses.
            Task { @MainActor in self?.popover.performClose(nil) }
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
        let status = MenuBarStatus(attached: model.coordinator.session != nil,
                                   battery: model.snapshot?[Battery.self],
                                   showBattery: model.preferences.showBatteryInMenuBar)
        button.appearsDisabled = status.dimmed
        button.attributedTitle = Self.title(for: status)
        button.setAccessibilityLabel(status.accessibilityLabel)
    }

    /// Battery text in the menu bar font, red when low, with a bolt when charging.
    /// Plain text is left uncoloured so macOS tints it for light and dark menu bars.
    private static func title(for status: MenuBarStatus) -> NSAttributedString {
        guard let text = status.batteryText else { return NSAttributedString(string: "") }
        let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize - 1, weight: .medium)
        var attributes: [NSAttributedString.Key: Any] = [.font: font, .baselineOffset: 0.5]
        if status.isLow { attributes[.foregroundColor] = NSColor.systemRed }
        let title = NSMutableAttributedString(string: " " + text, attributes: attributes)
        if status.charging,
           let bolt = NSImage(systemSymbolName: "bolt.fill", accessibilityDescription: "charging")?
               .withSymbolConfiguration(.init(pointSize: font.pointSize - 3, weight: .bold)) {
            bolt.isTemplate = true
            let attachment = NSTextAttachment()
            attachment.image = bolt
            title.append(NSAttributedString(string: "\u{2009}"))
            title.append(NSAttributedString(attachment: attachment))
        }
        return title
    }

    /// The SF Symbol headphones at menu bar size, as a template so macOS tints
    /// it like the system's own items.
    private static func menuIcon() -> NSImage? {
        let configuration = NSImage.SymbolConfiguration(pointSize: NSFont.systemFontSize + 1, weight: .medium)
        let image = NSImage(systemSymbolName: "headphones", accessibilityDescription: "BoseBuddy")?
            .withSymbolConfiguration(configuration)
        image?.isTemplate = true
        return image
    }
}
