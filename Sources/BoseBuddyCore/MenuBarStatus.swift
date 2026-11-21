import BoseKit

/// What the menu bar item shows, derived from state. The AppKit drawing in
/// the app target just renders this.
public struct MenuBarStatus: Equatable, Sendable {
    public let symbolName = "headphones"
    /// e.g. "62%"; nil when hidden or unknown.
    public let batteryText: String?
    public let charging: Bool
    /// Low and not charging: drawn in red.
    public let isLow: Bool
    /// Not attached: drawn dimmed, like a disabled menu bar item.
    public let dimmed: Bool
    public let accessibilityLabel: String

    public static let lowThreshold = 10

    public init(attached: Bool, battery: Battery.State?, showBattery: Bool) {
        let shown = attached ? battery : nil
        batteryText = showBattery ? shown.map { "\($0.percent)%" } : nil
        charging = shown?.charging ?? false
        isLow = shown.map { $0.percent <= Self.lowThreshold && !$0.charging } ?? false
        dimmed = !attached
        if let shown {
            accessibilityLabel = "BoseBuddy, connected, battery \(shown.percent) percent\(shown.charging ? ", charging" : "")"
        } else {
            accessibilityLabel = attached ? "BoseBuddy, connected" : "BoseBuddy, not connected"
        }
    }
}
