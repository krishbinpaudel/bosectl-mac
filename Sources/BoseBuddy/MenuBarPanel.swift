import AppKit

/// The menu bar panel's window. Non-activating, like Control Center's: it can
/// take keyboard focus (for renaming) without making BoseBuddy the active app.
/// That keeps the app you were using in front, and means the first click in
/// the panel acts right away instead of being spent switching apps — which,
/// with a popover, closed a menu the instant it opened.
final class MenuBarPanel: NSPanel {
    static let cornerRadius: CGFloat = 18

    init(contentViewController: NSViewController) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: true)
        self.contentViewController = contentViewController
        isFloatingPanel = true
        level = .statusBar
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        isMovable = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        animationBehavior = .none   // The controller fades it.
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Puts the SwiftUI content on Liquid Glass and reports its ideal size, which
/// the controller uses to place and resize the panel.
final class MenuBarPanelContent: NSViewController {
    private let hosting: NSViewController
    var sizeChanged: ((CGSize) -> Void)?

    init(_ hosting: NSViewController) {
        self.hosting = hosting
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The content's ideal size, measuring it if SwiftUI hasn't reported one yet.
    var idealSize: CGSize {
        let reported = hosting.preferredContentSize
        return reported.width > 0 && reported.height > 0 ? reported : hosting.view.fittingSize
    }

    override func loadView() {
        let glass = NSGlassEffectView()
        glass.cornerRadius = MenuBarPanel.cornerRadius
        addChild(hosting)
        glass.contentView = hosting.view
        // A borderless window's shadow follows its pixels; clip everything to
        // the glass shape so no square corners show around it.
        glass.wantsLayer = true
        glass.layer?.cornerRadius = MenuBarPanel.cornerRadius
        glass.layer?.cornerCurve = .continuous
        glass.layer?.masksToBounds = true
        view = glass
    }

    override func preferredContentSizeDidChange(for viewController: NSViewController) {
        super.preferredContentSizeDidChange(for: viewController)
        sizeChanged?(viewController.preferredContentSize)
    }
}
