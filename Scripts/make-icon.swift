// Renders Tally's app icon and writes Resources/AppIcon.icns.
// Usage: swift Scripts/make-icon.swift [tally|dev|rings|gauge] [output.png]
//   With an output path it writes just that 1024 px PNG (for comparing concepts).
//   Without one it renders the chosen style (default: tally) into Resources/AppIcon.icns,
//   or Resources/AppIcon-dev.icns for `dev`, the icon `./dev.sh` builds use.
//
// Drawn on Apple's macOS icon grid: an 824 pt rounded square centred on a 1024 canvas, so
// macOS shows it at the same size as system icons instead of shrinking it into a plate.
import AppKit

let style = CommandLine.arguments.dropFirst().first ?? "tally"
let outputPNG = CommandLine.arguments.dropFirst(2).first

let canvas: CGFloat = 1024
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let radius: CGFloat = 185

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

func plate(_ top: NSColor, _ bottom: NSColor) {
    let shape = NSBezierPath(roundedRect: body, xRadius: radius, yRadius: radius)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = .black.withAlphaComponent(0.28)
    shadow.shadowOffset = NSSize(width: 0, height: -10)
    shadow.shadowBlurRadius = 24
    shadow.set()
    NSGradient(starting: top, ending: bottom)?.draw(in: shape, angle: -90)
    NSGraphicsContext.restoreGraphicsState()
    // A faint top highlight and inner edge, like system icons.
    NSGradient(starting: .white.withAlphaComponent(0.14), ending: .white.withAlphaComponent(0))?
        .draw(in: shape, angle: -90)
    color(0xFFFFFF, 0.08).setStroke()
    shape.lineWidth = 2
    shape.stroke()
}

func arc(center: CGPoint, radius: CGFloat, from start: CGFloat, sweep: CGFloat, width: CGFloat, _ stroke: NSColor) {
    let path = NSBezierPath()
    path.appendArc(withCenter: center, radius: radius, startAngle: start, endAngle: start - sweep, clockwise: true)
    path.lineWidth = width
    path.lineCapStyle = .round
    stroke.setStroke()
    path.stroke()
}

/// Three usage rings (5 hour, weekly, monthly) on graphite, each with its faint full track.
func rings() {
    plate(color(0x2B2D36), color(0x111217))
    let center = CGPoint(x: canvas / 2, y: canvas / 2)
    let rings: [(CGFloat, CGFloat, UInt32)] = [(290, 0.72, 0x34D399), (210, 0.48, 0xFBBF24), (130, 0.86, 0x60A5FA)]
    for (r, share, hex) in rings {
        arc(center: center, radius: r, from: 90, sweep: 360, width: 62, color(hex, 0.16))
        arc(center: center, radius: r, from: 90, sweep: 360 * share, width: 62, color(hex))
    }
}

/// Four tally strokes and the crossing fifth, white on a warm gradient.
func tally() {
    plate(color(0xFF8A4C), color(0xE5397F))
    marks()
}

/// The dev build: the same marks on graphite with an orange DEV tag, so it never passes for
/// the release in the Dock, ⌘-Tab or Finder.
func dev() {
    plate(color(0x4A505E), color(0x1F2229))
    marks()
    let tag = CGRect(x: 362, y: 128, width: 300, height: 100)
    color(0xFF8A00).setFill()
    NSBezierPath(roundedRect: tag, xRadius: 50, yRadius: 50).fill()
    let label = NSAttributedString(string: "DEV", attributes: [
        .font: NSFont.systemFont(ofSize: 70, weight: .heavy),
        .foregroundColor: NSColor.white,
        .kern: 5,
    ])
    let size = label.size()
    label.draw(at: CGPoint(x: tag.midX - size.width / 2 + 3, y: tag.midY - size.height / 2))
}

func marks() {
    color(0xFFFFFF).setStroke()
    for i in 0..<4 {
        let x = 330 + CGFloat(i) * 120
        let stroke = NSBezierPath()
        stroke.move(to: CGPoint(x: x, y: 300))
        stroke.line(to: CGPoint(x: x + 10, y: 724))
        stroke.lineWidth = 58
        stroke.lineCapStyle = .round
        stroke.stroke()
    }
    let cross = NSBezierPath()
    cross.move(to: CGPoint(x: 270, y: 380))
    cross.line(to: CGPoint(x: 760, y: 650))
    cross.lineWidth = 58
    cross.lineCapStyle = .round
    color(0xFFFFFF, 0.92).setStroke()
    cross.stroke()
}

/// A speedometer arc in green, amber and red with a white needle, on deep blue.
func gauge() {
    plate(color(0x3B5BDB), color(0x1E2A78))
    let center = CGPoint(x: canvas / 2, y: 430)
    arc(center: center, radius: 300, from: 180, sweep: 180, width: 70, color(0xFFFFFF, 0.14))
    arc(center: center, radius: 300, from: 180, sweep: 100, width: 70, color(0x34D399))
    arc(center: center, radius: 300, from: 80, sweep: 50, width: 70, color(0xFBBF24))
    arc(center: center, radius: 300, from: 30, sweep: 30, width: 70, color(0xF87171))
    let needle = NSBezierPath()
    needle.move(to: center)
    needle.line(to: CGPoint(x: center.x + 210 * cos(.pi * 0.62), y: center.y + 210 * sin(.pi * 0.62)))
    needle.lineWidth = 34
    needle.lineCapStyle = .round
    color(0xFFFFFF).setStroke()
    needle.stroke()
    color(0xFFFFFF).setFill()
    NSBezierPath(ovalIn: CGRect(x: center.x - 44, y: center.y - 44, width: 88, height: 88)).fill()
}

func render(size: CGFloat) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGraphicsContext.current?.cgContext.scaleBy(x: size / canvas, y: size / canvas)
    switch style {
    case "rings": rings()
    case "gauge": gauge()
    case "dev": dev()
    default: tally()
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

if let outputPNG {
    try render(size: 1024).write(to: URL(fileURLWithPath: outputPNG))
    print("Wrote \(outputPNG)")
} else {
    let iconset = FileManager.default.temporaryDirectory.appending(path: "AppIcon-\(UUID().uuidString).iconset")
    try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
    for points in [16, 32, 128, 256, 512] {
        try render(size: CGFloat(points)).write(to: iconset.appending(path: "icon_\(points)x\(points).png"))
        try render(size: CGFloat(points * 2)).write(to: iconset.appending(path: "icon_\(points)x\(points)@2x.png"))
    }
    let iconutil = Process()
    iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    // Resolved from this script's location, so it works from any directory.
    let output = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: style == "dev" ? "Resources/AppIcon-dev.icns" : "Resources/AppIcon.icns")
    iconutil.arguments = ["-c", "icns", iconset.path, "-o", output.path]
    try iconutil.run()
    iconutil.waitUntilExit()
    try? FileManager.default.removeItem(at: iconset)
    guard iconutil.terminationStatus == 0 else { fatalError("iconutil failed") }
    print("Wrote \(output.lastPathComponent) (\(style))")
}
