import AppKit
import TallyState

/// Template images for the status item. Template means macOS tints them for light, dark and
/// highlighted menu bars; only alpha matters.
enum StatusIcon {
    private static let side: CGFloat = 14
    private static let line: CGFloat = 2

    static func image(for summary: MenuBarSummary) -> NSImage? {
        switch summary {
        case .idle: symbol("gauge.with.dots.needle.33percent")
        case .revoked: symbol("exclamationmark.triangle")
        case .fiveHour(let window): ring(window.fraction)
        }
    }

    private static func symbol(_ name: String) -> NSImage? {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        image?.isTemplate = true
        return image
    }

    /// A faint full circle with the used share drawn solid, clockwise from 12 o'clock.
    private static func ring(_ fraction: Double) -> NSImage {
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            let center = NSPoint(x: rect.midX, y: rect.midY)
            let radius = (side - line) / 2

            let track = NSBezierPath()
            track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
            track.lineWidth = line
            NSColor.black.withAlphaComponent(0.3).setStroke()
            track.stroke()

            guard fraction > 0 else { return true }
            let arc = NSBezierPath()
            arc.appendArc(withCenter: center, radius: radius, startAngle: 90,
                          endAngle: 90 - 360 * CGFloat(min(fraction, 1)), clockwise: true)
            arc.lineWidth = line
            arc.lineCapStyle = .round
            NSColor.black.setStroke()
            arc.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }
}
