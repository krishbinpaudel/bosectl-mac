import CoreGraphics

/// Where the panel sits: hanging just below its menu bar icon, centred on
/// it, and kept inside the screen's visible area. Screen coordinates (y up).
public enum PanelPlacement {
    /// Space between the menu bar and the panel's top edge.
    public static let gap: CGFloat = 6
    /// Closest the panel comes to the screen's edges.
    public static let margin: CGFloat = 8

    public static func frame(size: CGSize, statusItemFrame icon: CGRect, visibleFrame screen: CGRect) -> CGRect {
        let top = icon.minY - gap
        let height = min(size.height, top - (screen.minY + margin))
        let minX = screen.minX + margin
        let maxX = screen.maxX - margin - size.width
        let x = min(max(icon.midX - size.width / 2, minX), maxX)
        return CGRect(x: x, y: top - height, width: size.width, height: height)
    }
}
