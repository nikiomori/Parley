// Draws Parley's app icon into an .iconset: a black P on an amber squircle, its bowl a speech bubble and its stem
// the bubble's tail. Apple's 1024 grid (824 pt body, 100 pt margin). Run: swift scripts/make-icon.swift <out.iconset>
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments[1])
try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
let amber = NSColor(red: 1, green: 0.77, blue: 0.42, alpha: 1) // TranslatorView's Palette.amber

/// A rect with its own radius per corner: bottom left, bottom right, top right, top left.
func rect(_ r: NSRect, _ c: [CGFloat]) -> NSBezierPath {
    let p = NSBezierPath()
    p.move(to: NSPoint(x: r.minX + c[0], y: r.minY))
    p.appendArc(withCenter: NSPoint(x: r.maxX - c[1], y: r.minY + c[1]), radius: c[1], startAngle: 270, endAngle: 360)
    p.appendArc(withCenter: NSPoint(x: r.maxX - c[2], y: r.maxY - c[2]), radius: c[2], startAngle: 0, endAngle: 90)
    p.appendArc(withCenter: NSPoint(x: r.minX + c[3], y: r.maxY - c[3]), radius: c[3], startAngle: 90, endAngle: 180)
    p.appendArc(withCenter: NSPoint(x: r.minX + c[0], y: r.minY + c[0]), radius: c[0], startAngle: 180, endAngle: 270)
    p.close()
    return p
}

func render(_ size: CGFloat) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current!.cgContext.scaleBy(x: size / 1024, y: size / 1024) // draw on the 1024 grid
    let body = NSRect(x: 100, y: 100, width: 824, height: 824)
    let shape = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)

    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
    shadow.shadowBlurRadius = 20
    shadow.shadowOffset = NSSize(width: 0, height: -10)
    shadow.set()
    NSColor.black.setFill()
    shape.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: amber, ending: NSColor(red: 0.98, green: 0.55, blue: 0.18, alpha: 1))!.draw(in: shape, angle: -90)

    NSColor(white: 0.07, alpha: 1).setFill()
    rect(NSRect(x: 312, y: 420, width: 420, height: 380), [0, 190, 190, 60]).fill() // bowl
    rect(NSRect(x: 312, y: 224, width: 150, height: 260), [75, 0, 0, 0]).fill()     // stem
    amber.setFill()
    NSBezierPath(ovalIn: NSRect(x: 462, y: 540, width: 140, height: 140)).fill()     // counter

    NSColor(white: 1, alpha: 0.3).setStroke()
    let rim = NSBezierPath(roundedRect: body.insetBy(dx: 2, dy: 2), xRadius: 183, yRadius: 183)
    rim.lineWidth = 3
    rim.stroke()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = scale == 1 ? "icon_\(points)x\(points).png" : "icon_\(points)x\(points)@2x.png"
        try! render(CGFloat(points * scale)).write(to: out.appendingPathComponent(name))
    }
}
