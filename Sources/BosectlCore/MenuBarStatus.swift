import BoseKit

/// What the menu bar item shows, derived from state. The AppKit drawing in
/// the app target just renders this:
///
///     QC2           the model's short name
///     ▬▬▭           battery bar below, coloured only when low or charging
///
/// The item keeps one shape from launch to connected, so the menu bar doesn't
/// shift: the model shows (dimmed) before attaching, from the headphones'
/// identity or the one remembered from last time, and the battery row keeps
/// its space while the level isn't known. Only when no model is known at all
/// does the headphones icon stand in for the name.
public struct MenuBarStatus: Equatable, Sendable {
    public enum BatteryTint: Equatable, Sendable {
        /// Drawn like the rest of the menu bar (macOS tints it).
        case plain
        /// At or below `lowThreshold` and not charging: red.
        case low
        case charging
    }

    public let symbolName = "headphones"
    /// The product's short name ("QC2"); nil when unknown.
    public let model: String?
    /// Draw the headphones icon: only when there's no model name to show.
    public var showsSymbol: Bool { model == nil }
    /// 0...1; nil when hidden by preference, unknown, or not connected.
    public let batteryLevel: Double?
    /// Lay out room for the battery bar even when `batteryLevel` is nil, so
    /// the bar filling in doesn't move the name.
    public let reservesBatteryRow: Bool
    public let batteryTint: BatteryTint
    /// Not attached: drawn dimmed, like a disabled menu bar item.
    public let dimmed: Bool
    public let accessibilityLabel: String

    public static let lowThreshold = 10

    public init(attached: Bool, identity: ProductIdentity?, rememberedModel: String? = nil,
                battery: Battery.State?, showBattery: Bool) {
        let shown = attached ? battery : nil
        model = ProductProfiles.profile(for: identity).shortName ?? rememberedModel
        reservesBatteryRow = showBattery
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
