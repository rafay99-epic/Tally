import AppKit
import TallyState

/// Images for the status item. Without a `tint` they are templates, which macOS colors for
/// light, dark and highlighted menu bars (only alpha matters). The menu bar ignores a button's
/// tint on templates, so the dev build's orange is drawn into the image instead.
enum StatusIcon {
    private static let side: CGFloat = 14
    private static let line: CGFloat = 2

    static func image(for label: MenuBarLabel, tint: NSColor? = nil) -> NSImage? {
        let image = switch label {
        case .idle: symbol("gauge.with.dots.needle.33percent", tint)
        case .revoked: symbol("exclamationmark.triangle", tint)
        case .window(let window, _, _, _): ring(window.fraction, tint ?? .black)
        }
        image?.isTemplate = tint == nil
        return image
    }

    private static func symbol(_ name: String, _ tint: NSColor?) -> NSImage? {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        guard let tint else { return image }
        return image?.withSymbolConfiguration(.init(paletteColors: [tint]))
    }

    /// A faint full circle with the used share drawn solid, clockwise from 12 o'clock.
    private static func ring(_ fraction: Double, _ color: NSColor) -> NSImage {
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            let center = NSPoint(x: rect.midX, y: rect.midY)
            let radius = (side - line) / 2

            let track = NSBezierPath()
            track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
            track.lineWidth = line
            color.withAlphaComponent(0.3).setStroke()
            track.stroke()

            guard fraction > 0 else { return true }
            let arc = NSBezierPath()
            arc.appendArc(withCenter: center, radius: radius, startAngle: 90,
                          endAngle: 90 - 360 * CGFloat(min(fraction, 1)), clockwise: true)
            arc.lineWidth = line
            arc.lineCapStyle = .round
            color.setStroke()
            arc.stroke()
            return true
        }
        return image
    }
}
