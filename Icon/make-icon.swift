// Draws the app icon (a chip on a circuit board) and writes AppIcon.icns next to this file,
// and the other board colours offered in the About window.
// Run after changing the drawing:  swift Icon/make-icon.swift
import AppKit

var scale: CGFloat = 1
/// The circuit board's colour, top and bottom. Green is the app's own icon.
var boardColors = (top: 0x23845A, bottom: 0x0E4A31)
/// The pins and hole rings: gold, or silver on a board gold would disappear on.
var metal = (light: 0xFFE29A, dark: 0xD9A441, ring: 0xE8BE5C)
let gold = metal
let silver = (light: 0xFFFFFF, dark: 0xB4BAC4, ring: 0xEEF0F3)
let deepGold = (light: 0xF6CD6B, dark: 0xBD8626, ring: 0xD29D38)

func color(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

func rounded(_ rect: CGRect, _ radius: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
}

/// A superellipse: the corner runs smoothly into the sides, like the shape of macOS icons.
func squircle(_ rect: CGRect, exponent: CGFloat = 5) -> NSBezierPath {
    let path = NSBezierPath()
    let steps = 720
    for step in 0..<steps {
        let angle = CGFloat(step) / CGFloat(steps) * 2 * .pi
        let (c, s) = (cos(angle), sin(angle))
        let point = NSPoint(x: rect.midX + rect.width / 2 * copysign(pow(abs(c), 2 / exponent), c),
                            y: rect.midY + rect.height / 2 * copysign(pow(abs(s), 2 / exponent), s))
        if step == 0 { path.move(to: point) } else { path.line(to: point) }
    }
    path.close()
    return path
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

func disc(_ x: CGFloat, _ y: CGFloat, radius: CGFloat, _ fill: NSColor) {
    fill.setFill()
    NSBezierPath(ovalIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)).fill()
}

/// Drawn on a 1024 × 1024 canvas: a chip on a circuit board, the board in the shape and size of other macOS icons.
func draw() {
    // Apple's icon grid: a rounded square of 824 in the middle.
    let board = rounded(CGRect(x: 100, y: 100, width: 824, height: 824), 185)
    shadow(board, boardColors.bottom, blur: 24, down: 12, alpha: 0.35)
    gradient(board, boardColors.top, boardColors.bottom)

    // Mounting holes. They are enough to say "circuit board".
    for x in [218, 806] as [CGFloat] {
        for y in [218, 806] as [CGFloat] {
            disc(x, y, radius: 34, color(metal.ring))
            disc(x, y, radius: 18, color(0x0A0C10).withAlphaComponent(0.85))
        }
    }

    // The chip is drawn around the middle, then shrunk a little. AboutView.swift repeats its size.
    let chip = NSAffineTransform()
    chip.translateX(by: 512, yBy: 512)
    chip.scale(by: 0.98)
    chip.translateX(by: -512, yBy: -512)
    chip.concat()

    for i in 0..<4 {
        let p = 362 + CGFloat(i) * 86
        for pin in [CGRect(x: p, y: 718, width: 42, height: 80), CGRect(x: p, y: 226, width: 42, height: 80),
                    CGRect(x: 226, y: p, width: 80, height: 42), CGRect(x: 718, y: p, width: 80, height: 42)] {
            gradient(rounded(pin, 14), metal.light, metal.dark)
        }
    }

    let body = squircle(CGRect(x: 282, y: 282, width: 460, height: 460))
    shadow(body, 0x151A2E, blur: 44, down: 24, alpha: 0.55)
    gradient(body, 0x2C3350, 0x11152A)
    NSColor.white.withAlphaComponent(0.14).setStroke()
    body.lineWidth = 4
    body.stroke()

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

func title(_ font: NSFont, _ text: Int) -> Data {
    let name = NSAttributedString(string: "ESPY", attributes: [.font: font, .foregroundColor: color(text)])
    let (board, margin, gap): (CGFloat, CGFloat, CGFloat) = (128, 8, 30)
    let width = Int((margin + board + gap + name.size().width + margin).rounded(.up))
    let height = Int(board + margin * 2)
    let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                 bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
    // The icon has room around its board (100 of 1024), which is left outside the picture.
    let side = board * 1024 / 824
    readmeIcon.draw(in: NSRect(x: margin - side * 100 / 1024, y: margin - side * 100 / 1024, width: side, height: side))
    // Capitals centred on the board. `draw(at:)` takes the bottom of the line, below the baseline.
    let baseline = margin + (board - font.capHeight) / 2
    name.draw(at: NSPoint(x: margin + board + gap, y: baseline + font.descender))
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

// The README's title is one picture of the icon and the name: GitHub cannot line up an image with a
// heading's text. Drawn at twice the size it is shown, with dark text and with light text.
// Taken before the colours change below.
// The name is set in Martian Mono Bold (the Nerd Font build). Without it the pictures are left as they are.
let readmeIcon = NSImage(data: png(512))!
if let font = NSFont(name: "MartianMonoNF-Bold", size: 84) {
    for (file, text) in [("title.png", 0x1F2328), ("title-dark.png", 0xE6EDF3)] {
        try title(font, text).write(to: folder.appendingPathComponent("../docs/" + file).standardized)
    }
} else {
    print("Martian Mono is not installed: docs/title.png and title-dark.png were not redrawn.")
}

// The names match BoardColor in Sources/ESPy/BoardColor.swift.
for (name, colors, pins) in [("yellow", (top: 0xF5C324, bottom: 0xC98A00), silver),
                             ("red", (top: 0xC8392F, bottom: 0x7C1C18), gold),
                             ("blue", (top: 0x2A6FC0, bottom: 0x123A73), gold),
                             ("black", (top: 0x2A2D34, bottom: 0x101216), gold),
                             ("white", (top: 0xFFFFFF, bottom: 0xDDE0E6), deepGold)] {
    boardColors = colors
    metal = pins
    try png(512).write(to: folder.appendingPathComponent("AppIcon-\(name).png"))
}
exit(iconutil.terminationStatus)
