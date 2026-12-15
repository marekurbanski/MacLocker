// Generates the MacLocker app icon (padlock + signal waves) as an .iconset folder.
// Usage: swift tools/make-icon.swift <output.iconset>   (normally run via tools/make-icon.sh)
import AppKit

let canvas: CGFloat = 1024

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func roundedRect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
}

func withShadow(_ blur: CGFloat, _ dy: CGFloat, _ alpha: CGFloat, _ draw: () -> Void) {
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowBlurRadius = blur
    shadow.shadowOffset = NSSize(width: 0, height: dy)
    shadow.shadowColor = NSColor.black.withAlphaComponent(alpha)
    shadow.set()
    draw()
    NSGraphicsContext.restoreGraphicsState()
}

/// Draws the icon in a 1024x1024 coordinate space (origin bottom-left).
func drawIcon() {
    // Background tile (macOS icon grid: 824x824 body centred in 1024).
    let body = roundedRect(100, 100, 824, 824, 185)
    withShadow(24, -12, 0.30) {
        rgb(0x1E1B4B).setFill()
        body.fill()
    }
    NSGradient(colors: [rgb(0x4F46E5), rgb(0x111827)])!.draw(in: body, angle: -60)

    // Signal waves on the right of the lock (the watch / phone nearby).
    for (i, r) in [CGFloat(90), 150, 210].enumerated() {
        let arc = NSBezierPath()
        arc.appendArc(withCenter: NSPoint(x: 560, y: 430), radius: r, startAngle: -40, endAngle: 40)
        arc.lineWidth = 34
        arc.lineCapStyle = .round
        rgb(0x67E8F9, 0.95 - CGFloat(i) * 0.25).setStroke()
        arc.stroke()
    }

    // Closed shackle.
    let shackle = NSBezierPath()
    shackle.move(to: NSPoint(x: 290, y: 520))
    shackle.line(to: NSPoint(x: 290, y: 650))
    shackle.appendArc(withCenter: NSPoint(x: 410, y: 650), radius: 120, startAngle: 180, endAngle: 0, clockwise: true)
    shackle.line(to: NSPoint(x: 530, y: 520))
    shackle.lineWidth = 60
    shackle.lineCapStyle = .round
    withShadow(14, -6, 0.30) {
        rgb(0xD1D5DB).setStroke()
        shackle.stroke()
    }

    // Lock body.
    let lock = roundedRect(220, 240, 380, 320, 52)
    withShadow(26, -10, 0.45) {
        rgb(0xE5E7EB).setFill()
        lock.fill()
    }
    NSGradient(colors: [rgb(0xFFFFFF), rgb(0xCBD5E1)])!.draw(in: lock, angle: -90)

    // Keyhole.
    rgb(0x312E81).setFill()
    NSBezierPath(ovalIn: NSRect(x: 378, y: 400, width: 64, height: 64)).fill()
    roundedRect(394, 318, 32, 100, 14).fill()
}

func renderPNG(size: Int, to url: URL) throws {
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else {
        throw NSError(domain: "icon", code: 1)
    }
    rep.size = NSSize(width: size, height: size)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.imageInterpolation = .high
    let scale = CGFloat(size) / canvas
    let transform = NSAffineTransform()
    transform.scale(by: scale)
    transform.concat()
    drawIcon()
    NSGraphicsContext.restoreGraphicsState()
    guard let png = rep.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "icon", code: 2)
    }
    try png.write(to: url)
}

let args = CommandLine.arguments
guard args.count == 2 else {
    FileHandle.standardError.write("usage: swift make-icon.swift <output.iconset>\n".data(using: .utf8)!)
    exit(1)
}
let out = URL(fileURLWithPath: args[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try renderPNG(size: base, to: out.appendingPathComponent("icon_\(base)x\(base).png"))
    try renderPNG(size: base * 2, to: out.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
print("Wrote \(out.path)")
