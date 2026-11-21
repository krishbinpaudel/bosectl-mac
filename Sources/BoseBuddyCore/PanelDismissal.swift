import CoreGraphics

/// When the menu bar panel opens and closes. The popover uses
/// `.applicationDefined` behaviour and the app target feeds every relevant
/// event through here.
///
/// Why not `.transient`: it closes the popover on mouse-down anywhere outside
/// it, including on the menu bar item itself, and the item's action then
/// fires on mouse-up and reopens it, so clicking the icon could never close
/// the panel.
public enum PanelDismissal {
    public enum Event: Sendable, Equatable {
        /// The menu bar item was clicked.
        case statusItem
        /// A click over the menu bar item, seen by the other-apps monitor.
        /// macOS 26 reports clicks on our own item there too; the item's
        /// action (`.statusItem`) handles them.
        case statusItemArea
        /// A click inside the panel.
        case panel
        /// A click in a window that belongs to the panel, e.g. its alert.
        case panelAttachment
        /// A click in another BoseBuddy window (setup guide).
        case otherWindow
        /// A click in another app, the desktop, or another menu bar item.
        case otherApp
        /// BoseBuddy stopped being the active app (Command-Tab, Mission Control).
        case appDeactivated
        /// Escape pressed while the panel is key.
        case escapeKey
    }

    public enum Action: Sendable, Equatable { case open, close, none }

    /// Classifies a click seen by the other-apps monitor, in screen coordinates.
    public static func globalClick(at point: CGPoint, statusItemFrame: CGRect?) -> Event {
        if let statusItemFrame, statusItemFrame.contains(point) { return .statusItemArea }
        return .otherApp
    }

    public static func action(for event: Event, panelShown: Bool) -> Action {
        switch event {
        case .statusItem: panelShown ? .close : .open
        case .statusItemArea, .panel, .panelAttachment: .none
        case .otherWindow, .otherApp, .appDeactivated, .escapeKey: panelShown ? .close : .none
        }
    }
}
