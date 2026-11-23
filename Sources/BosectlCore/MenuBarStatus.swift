import BoseKit

/// What the menu bar item shows, derived from state. The AppKit drawing in
/// the app target just renders this:
///
///     QC2           the model's short name
///     ▬▬▭           battery bar below, coloured only when low or charging
///
/// When the model isn't known (or nothing is connected) the headphones icon
/// stands in for the name.
public struct MenuBarStatus: Equatable, Sendable {
    public enum BatteryTint: Equatable, Sendable {
        /// Drawn like the rest of the menu bar (macOS tints it).
        case plain
        /// At or below `lowThreshold` and not charging: red.
        case low
        case charging
    }

    public let symbolName = "headphones"
    /// The product's short name ("QC2"); nil when unknown or not connected.
    public let model: String?
    /// Draw the headphones icon: only when there's no model name to show.
    public var showsSymbol: Bool { model == nil }
    /// 0...1; nil when hidden by preference, unknown, or not connected.
    public let batteryLevel: Double?
    public let batteryTint: BatteryTint
    /// Not attached: drawn dimmed, like a disabled menu bar item.
    public let dimmed: Bool
    public let accessibilityLabel: String

    public static let lowThreshold = 10

    public init(attached: Bool, identity: ProductIdentity?, battery: Battery.State?, showBattery: Bool) {
        let shown = attached ? battery : nil
        model = attached ? ProductProfiles.profile(for: identity).shortName : nil
        batteryLevel = showBattery ? shown.map { min(max(Double($0.percent) / 100, 0), 1) } : nil
        switch shown {
        case let shown? where shown.charging: batteryTint = .charging
        case let shown? where shown.percent <= Self.lowThreshold: batteryTint = .low
        default: batteryTint = .plain
        }
        dimmed = !attached

        guard attached else {
            accessibilityLabel = "bosectl, not connected"
            return
        }
        var label = "bosectl, \(model.map { "\($0) " } ?? "")connected"
        if let shown { label += ", battery \(shown.percent) percent\(shown.charging ? ", charging" : "")" }
        accessibilityLabel = label
    }
}
