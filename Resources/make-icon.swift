// Renders Resources/AppIcon-1024.png and Resources/AppIcon.icns.
// Run from the repository root:  swift Resources/make-icon.swift
//
// Original artwork, drawn from shapes (no SF Symbols, no third-party marks):
// a graphite tile, a pair of headphones, and three level bars between the
// ear cups for "control".
import AppKit

let size: CGFloat = 1024
let image = NSImage(size: NSSize(width: size, height: size))
image.lockFocus()
let context = NSGraphicsContext.current!.cgContext

// macOS icon grid: an 824 pt tile centred in 1024, continuous corners.
let tileRect = NSRect(x: 100, y: 100, width: 824, height: 824)
let tile = NSBezierPath(roundedRect: tileRect, xRadius: 186, yRadius: 186)

// Drop shadow under the tile.
NSGraphicsContext.saveGraphicsState()
let shadow = NSShadow()
shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
shadow.shadowBlurRadius = 28
shadow.shadowOffset = NSSize(width: 0, height: -12)
shadow.set()
NSColor.black.setFill()
tile.fill()
NSGraphicsContext.restoreGraphicsState()

// Tile: deep graphite with a hint of indigo, lighter at the top.
NSGraphicsContext.saveGraphicsState()
tile.addClip()
NSGradient(colors: [
    NSColor(srgbRed: 0.20, green: 0.22, blue: 0.30, alpha: 1),
    NSColor(srgbRed: 0.07, green: 0.08, blue: 0.12, alpha: 1),
])!.draw(in: tileRect, angle: -90)
// Soft glass sheen, kept inside the tile.
NSGradient(colors: [NSColor.white.withAlphaComponent(0.14), NSColor.white.withAlphaComponent(0)])!
    .draw(in: NSRect(x: tileRect.minX, y: tileRect.midY + 40, width: tileRect.width, height: tileRect.height / 2 - 40),
          angle: -90)
NSGraphicsContext.restoreGraphicsState()

// Inner hairline for the glass edge.
NSColor.white.withAlphaComponent(0.10).setStroke()
let edge = NSBezierPath(roundedRect: tileRect.insetBy(dx: 2, dy: 2), xRadius: 184, yRadius: 184)
edge.lineWidth = 4
edge.stroke()

let centre = NSPoint(x: size / 2, y: size / 2)
let light = NSGradient(colors: [
    NSColor(srgbRed: 0.97, green: 0.97, blue: 0.99, alpha: 1),
    NSColor(srgbRed: 0.74, green: 0.76, blue: 0.82, alpha: 1),
])!
let accent = NSGradient(colors: [
    NSColor(srgbRed: 0.33, green: 0.93, blue: 0.85, alpha: 1),
    NSColor(srgbRed: 0.20, green: 0.55, blue: 1.00, alpha: 1),
])!

// Headband: a thick arc with round ends.
let bandRadius: CGFloat = 248
let band = NSBezierPath()
band.appendArc(withCenter: NSPoint(x: centre.x, y: centre.y - 10), radius: bandRadius,
               startAngle: 192, endAngle: -12, clockwise: true)
band.lineWidth = 58
band.lineCapStyle = .round
context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -6), blur: 18, color: NSColor.black.withAlphaComponent(0.4).cgColor)
NSColor(srgbRed: 0.90, green: 0.91, blue: 0.95, alpha: 1).setStroke()
band.stroke()
context.restoreGState()

// Ear cups: rounded slabs with an accent cushion facing inward.
func cup(atX x: CGFloat, cushionOnRight: Bool) {
    let body = NSRect(x: x - 72, y: 262, width: 144, height: 262)
    let shape = NSBezierPath(roundedRect: body, xRadius: 64, yRadius: 64)
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: NSColor.black.withAlphaComponent(0.45).cgColor)
    NSColor.white.setFill()
    shape.fill()
    context.restoreGState()
    light.draw(in: shape, angle: -90)

    let cushionWidth: CGFloat = 34
    let cushion = NSRect(x: cushionOnRight ? body.maxX - cushionWidth - 16 : body.minX + 16,
                         y: body.minY + 34, width: cushionWidth, height: body.height - 68)
    accent.draw(in: NSBezierPath(roundedRect: cushion, xRadius: cushionWidth / 2, yRadius: cushionWidth / 2), angle: -90)
}
cup(atX: centre.x - 236, cushionOnRight: true)
cup(atX: centre.x + 236, cushionOnRight: false)

// Three level bars between the cups.
let barWidth: CGFloat = 44
for (index, height) in [CGFloat(120), 190, 150].enumerated() {
    let x = centre.x - barWidth / 2 + CGFloat(index - 1) * 70
    let bar = NSBezierPath(roundedRect: NSRect(x: x, y: 300, width: barWidth, height: height),
                           xRadius: barWidth / 2, yRadius: barWidth / 2)
    accent.draw(in: bar, angle: -90)
}

image.unlockFocus()

guard let tiff = image.tiffRepresentation,
      let rep = NSBitmapImageRep(data: tiff),
      let png = rep.representation(using: .png, properties: [:]) else {
    fatalError("couldn't render icon")
}
try png.write(to: URL(fileURLWithPath: "Resources/AppIcon-1024.png"))

// Build the .icns from the master.
let iconset = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
        let sips = Process()
        sips.executableURL = URL(fileURLWithPath: "/usr/bin/sips")
        sips.arguments = ["-z", "\(pixels)", "\(pixels)", "Resources/AppIcon-1024.png",
                          "--out", iconset.appendingPathComponent(name).path]
        sips.standardOutput = FileHandle.nullDevice
        try sips.run()
        sips.waitUntilExit()
    }
}
let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", "Resources/AppIcon.icns"]
try iconutil.run()
iconutil.waitUntilExit()
print("wrote Resources/AppIcon-1024.png and Resources/AppIcon.icns")
