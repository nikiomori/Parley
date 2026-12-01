// Draws Parley's app icon into an .iconset: a black squircle with the shelf's white bubble-with-A glyph,
// on Apple's 1024 grid (824 pt body, 100 pt margin). Run: swift scripts/make-icon.swift <out.iconset>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func render(_ size: CGFloat) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let unit = size / 1024
    let body = NSRect(x: 100 * unit, y: 100 * unit, width: 824 * unit, height: 824 * unit)
    let shape = NSBezierPath(roundedRect: body, xRadius: 185 * unit, yRadius: 185 * unit)

    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
    shadow.shadowBlurRadius = 20 * unit
    shadow.shadowOffset = NSSize(width: 0, height: -10 * unit)
    shadow.set()
    NSColor.black.setFill()
    shape.fill()
    NSGraphicsContext.restoreGraphicsState()

    NSGradient(starting: NSColor(white: 0.17, alpha: 1), ending: NSColor(white: 0.02, alpha: 1))!.draw(in: shape, angle: -90)
    NSColor(white: 1, alpha: 0.14).setStroke()
    let rim = NSBezierPath(roundedRect: body.insetBy(dx: 2 * unit, dy: 2 * unit), xRadius: 183 * unit, yRadius: 183 * unit)
    rim.lineWidth = 3 * unit
    rim.stroke()

    let config = NSImage.SymbolConfiguration(pointSize: 430 * unit, weight: .semibold)
        .applying(NSImage.SymbolConfiguration(paletteColors: [.black, .white]))
    if let glyph = NSImage(systemSymbolName: "character.bubble.fill", accessibilityDescription: nil)?.withSymbolConfiguration(config) {
        let s = glyph.size
        glyph.draw(in: NSRect(x: (size - s.width) / 2, y: (size - s.height) / 2 - 6 * unit, width: s.width, height: s.height))
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
        try! render(CGFloat(points * scale)).write(to: out.appendingPathComponent(name))
    }
}
