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
    /// Event monitors installed while the panel is open; see `PanelDismissal`
    /// for why the popover manages its own closing.
    private var monitors: [Any] = []
    private var deactivationObserver: NSObjectProtocol?

    init(model: AppModel, actions: PopoverActions) {
        self.model = model
        super.init()

        if let button = item.button {
            button.image = Self.menuIcon()
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(statusItemClicked)
            button.toolTip = "BoseBuddy"
        }

        popover.behavior = .applicationDefined
        popover.animates = true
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
        button.highlight(true)
        installMonitors()
        model.popoverOpened()
    }

    @objc private func statusItemClicked() { handle(.statusItem) }

    private func handle(_ event: PanelDismissal.Event) {
        switch PanelDismissal.action(for: event, panelShown: popover.isShown) {
        case .open: showPopover()
        case .close: popover.performClose(nil)
        case .none: break
        }
    }

    private func installMonitors() {
        removeMonitors()
        // Clicks in other apps, on the desktop and on other menu bar items.
        if let global = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: {
            [weak self] _ in
            // Read the location now: by the time the hop runs the pointer may have moved.
            let location = NSEvent.mouseLocation
            // Hop explicitly rather than assume which thread AppKit uses.
            Task { @MainActor in
                guard let self else { return }
                self.handle(PanelDismissal.globalClick(at: location, statusItemFrame: self.item.button?.window?.frame))
            }
        }) {
            monitors.append(global)
        }
        // Clicks in BoseBuddy's own windows, and Escape. Local monitors run on
        // the main thread before the event is dispatched.
        if let local = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown], handler: {
            [weak self] event in
            MainActor.assumeIsolated { self?.handleLocal(event) }
            return event
        }) {
            monitors.append(local)
        }
        deactivationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.handle(.appDeactivated) }
        }
    }

    private func handleLocal(_ event: NSEvent) {
        if event.type == .keyDown {
            // 53 = Escape. Only when the panel itself has focus, so Escape in
            // the panel's alert dismisses the alert, not the panel. While a text
            // field is editing (renaming), Escape cancels the edit instead.
            let editingText = event.window?.firstResponder is NSText
            if event.keyCode == 53, event.window === panelWindow, !editingText { handle(.escapeKey) }
            return
        }
        handle(classify(event.window))
    }

    /// Where a click inside BoseBuddy landed.
    private func classify(_ window: NSWindow?) -> PanelDismissal.Event {
        guard let window else { return .otherWindow }
        // The status item's own window: its action handles the click.
        if window === item.button?.window { return .panel }
        if window === panelWindow { return .panel }
        // Only a real titled window (the setup guide) counts as somewhere
        // else. Alerts, sheets and the gear menu's window belong to the panel.
        guard window.styleMask.contains(.titled), !(window is NSPanel), window.sheetParent == nil else {
            return .panelAttachment
        }
        return .otherWindow
    }

    private var panelWindow: NSWindow? { popover.contentViewController?.view.window }

    private func removeMonitors() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        if let deactivationObserver { NotificationCenter.default.removeObserver(deactivationObserver) }
        deactivationObserver = nil
    }

    func popoverDidClose(_ notification: Notification) {
        removeMonitors()
        item.button?.highlight(false)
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
