import AppKit
import BosectlCore

/// Draws the menu bar item from a `MenuBarStatus`:
///
///     QC2
///     ▬▬▭
///
/// The model's short name, or the headphones icon when there isn't one, with
/// a thin battery bar underneath. Everything is drawn in the label colour, so while the battery
/// is fine the image is a template and macOS tints it for light and dark menu
/// bars. Only a low or charging battery adds colour, to the bar alone.
enum MenuBarIcon {
    private static let barHeight: CGFloat = 3
    private static let barGap: CGFloat = 2
    private static let spacing: CGFloat = 3

    static func image(for status: MenuBarStatus, height: CGFloat) -> NSImage {
        // Laid out for the bar whenever it may appear, so the bar filling in
        // later doesn't resize or move the name.
        let compact = status.reservesBatteryRow
        let glyph = status.showsSymbol ? symbol(status.symbolName, pointSize: compact ? 11 : 14) : nil
        let text = status.model.map { NSAttributedString(string: $0, attributes: [
            .font: NSFont.systemFont(ofSize: compact ? 9 : 11, weight: .semibold),
            .kern: 0.3,
            .foregroundColor: NSColor.labelColor,
        ]) }

        let glyphSize = glyph?.size ?? .zero
        let textSize = text?.size() ?? .zero
        let gap = glyph != nil && text != nil ? spacing : 0
        let rowWidth = ceil(glyphSize.width + gap + textSize.width)
        let rowHeight = ceil(max(glyphSize.height, textSize.height))
        let contentHeight = rowHeight + (compact ? barGap + barHeight : 0)
        let size = NSSize(width: max(rowWidth, 18), height: height)

        let image = NSImage(size: size, flipped: false) { bounds in
            // Bottom-up: the bar, then the row above it, centred as a block.
            let bottom = floor((bounds.height - contentHeight) / 2)
            let rowY = bottom + (compact ? barHeight + barGap : 0)
            let rowX = floor((bounds.width - rowWidth) / 2)

            glyph?.draw(in: NSRect(x: rowX, y: rowY + (rowHeight - glyphSize.height) / 2,
                                   width: glyphSize.width, height: glyphSize.height))
            text?.draw(at: NSPoint(x: rowX + glyphSize.width + gap,
                                   y: rowY + (rowHeight - textSize.height) / 2))

            if let level = status.batteryLevel {
                drawBar(level: level, tint: status.batteryTint,
                        in: NSRect(x: rowX, y: bottom, width: rowWidth, height: barHeight))
            }
            return true
        }
        image.isTemplate = status.batteryTint == .plain || status.batteryLevel == nil
        return image
    }

    private static func drawBar(level: Double, tint: MenuBarStatus.BatteryTint, in rect: NSRect) {
        let radius = rect.height / 2
        NSColor.labelColor.withAlphaComponent(0.3).setFill()
        NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()

        guard level > 0 else { return }
        // Never thinner than its own rounded ends, so 1% still shows.
        let width = max(rect.width * level, rect.height)
        let fill = NSRect(x: rect.minX, y: rect.minY, width: width, height: rect.height)
        let colour: NSColor = switch tint {
        case .plain: .labelColor
        case .low: .systemRed
        case .charging: .systemGreen
        }
        colour.setFill()
        NSBezierPath(roundedRect: fill, xRadius: radius, yRadius: radius).fill()
    }

    private static func symbol(_ name: String, pointSize: CGFloat) -> NSImage? {
        let configuration = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)
            .applying(.init(paletteColors: [.labelColor]))
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
    }
}
