// Draws the app icon (a chip being flashed) and writes AppIcon.icns next to this file.
// Run after changing the drawing:  swift Icon/make-icon.swift
import AppKit

var scale: CGFloat = 1

func color(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

func rounded(_ rect: CGRect, _ radius: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
}

func gradient(_ path: NSBezierPath, _ top: Int, _ bottom: Int) {
    NSGradient(starting: color(top), ending: color(bottom))!.draw(in: path, angle: -90)
}

/// Fills the path once with a shadow underneath. Shadows ignore the drawing transform, hence `scale`.
func shadow(_ path: NSBezierPath, _ fill: Int, blur: CGFloat, down: CGFloat, alpha: CGFloat) {
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowBlurRadius = blur * scale
    shadow.shadowOffset = NSSize(width: 0, height: -down * scale)
    shadow.shadowColor = NSColor.black.withAlphaComponent(alpha)
    shadow.set()
    color(fill).setFill()
    path.fill()
    NSGraphicsContext.restoreGraphicsState()
}

/// Drawn on a 1024 × 1024 canvas, without a background: the pins reach its edges.
func draw() {
    // The chip below spans 226...798 from pin tip to pin tip.
    let chip = NSAffineTransform()
    chip.scale(by: 1024 / 572)
    chip.translateX(by: -226, yBy: -226)
    chip.concat()

    for i in 0..<4 {
        let p = 362 + CGFloat(i) * 86
        for pin in [CGRect(x: p, y: 718, width: 42, height: 80), CGRect(x: p, y: 226, width: 42, height: 80),
                    CGRect(x: 226, y: p, width: 80, height: 42), CGRect(x: 718, y: p, width: 80, height: 42)] {
            gradient(rounded(pin, 14), 0xFFE29A, 0xD9A441)
        }
    }

    let body = rounded(CGRect(x: 282, y: 282, width: 460, height: 460), 68)
    shadow(body, 0x151A2E, blur: 40, down: 20, alpha: 0.45)
    gradient(body, 0x2C3350, 0x11152A)

    let bolt = NSBezierPath()
    bolt.move(to: NSPoint(x: 560, y: 682))
    for (x, y) in [(392, 486), (500, 486), (462, 342), (634, 548), (522, 548)] {
        bolt.line(to: NSPoint(x: x, y: y))
    }
    bolt.close()
    gradient(bolt, 0xFFE45C, 0xFF9F1A)
}

func png(_ pixels: Int) -> Data {
    let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                 bytesPerRow: 0, bitsPerPixel: 0)!
    scale = CGFloat(pixels) / 1024
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
    NSGraphicsContext.current!.cgContext.scaleBy(x: scale, y: scale)
    draw()
    NSGraphicsContext.current = nil
    return image.representation(using: .png, properties: [:])!
}

let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let set = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: set)
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try png(size).write(to: set.appendingPathComponent("icon_\(size)x\(size).png"))
    try png(size * 2).write(to: set.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", set.path, "-o", folder.appendingPathComponent("AppIcon.icns").path]
try iconutil.run()
iconutil.waitUntilExit()
exit(iconutil.terminationStatus)
