import AppKit
import BoseBuddyCore
import BoseKit
import Observation
import SwiftUI

/// The menu bar item and its panel.
@MainActor
final class StatusItemController: NSObject {
    private let model: AppModel
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let content: MenuBarPanelContent
    private let panel: MenuBarPanel
    private var isShown = false
    /// Event monitors installed while the panel is open; see `PanelDismissal`
    /// for why the panel manages its own closing.
    private var monitors: [Any] = []
    private var deactivationObserver: NSObjectProtocol?

    init(model: AppModel, actions: PopoverActions) {
        self.model = model
        let hosting = NSHostingController(rootView: PopoverView(model: model, actions: actions))
        hosting.sizingOptions = .preferredContentSize
        content = MenuBarPanelContent(hosting)
        panel = MenuBarPanel(contentViewController: content)
        super.init()

        if let button = item.button {
            button.image = Self.menuIcon()
            button.imagePosition = .imageLeading
            button.target = self
            button.action = #selector(statusItemClicked)
            button.toolTip = "BoseBuddy"
        }

        // Height changes apply at once, like a popover's: animating the
        // window while SwiftUI lays out looks like content lagging behind.
        content.sizeChanged = { [weak self] size in self?.place(size: size) }

        observe()
    }

    func showPanel() {
        guard !isShown else { return }
        isShown = true
        place(size: content.idealSize)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        panel.makeKey()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            panel.animator().alphaValue = 1
        }
        item.button?.highlight(true)
        installMonitors()
        model.popoverOpened()
    }

    private func closePanel() {
        guard isShown else { return }
        isShown = false
        removeMonitors()
        item.button?.highlight(false)
        model.popoverClosed()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            panel.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                // Reopened while fading out: leave it up.
                guard let self, !self.isShown else { return }
                self.panel.orderOut(nil)
            }
        }
    }

    /// Hangs the panel under the menu bar icon at `size`.
    private func place(size: CGSize) {
        guard size.width > 0, size.height > 0,
              let button = item.button, let buttonWindow = button.window,
              let screen = buttonWindow.screen ?? NSScreen.main else { return }
        let icon = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let frame = PanelPlacement.frame(size: size, statusItemFrame: icon, visibleFrame: screen.visibleFrame)
        guard frame != panel.frame else { return }
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
    }

    @objc private func statusItemClicked() { handle(.statusItem) }

    private func handle(_ event: PanelDismissal.Event) {
        switch PanelDismissal.action(for: event, panelShown: isShown) {
        case .open: showPanel()
        case .close: closePanel()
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

    private var panelWindow: NSWindow? { panel }

    private func removeMonitors() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        if let deactivationObserver { NotificationCenter.default.removeObserver(deactivationObserver) }
        deactivationObserver = nil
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
