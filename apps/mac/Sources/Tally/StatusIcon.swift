import AppKit
import TallyState

/// Draws the status item's label as one image: the mark (ring or symbol), the text, then trailing
/// glyphs (hourglass when the window will cap, bolt at the cap, clock when the numbers are old).
/// Without a `tint` it is a template, which macOS colors for light, dark and highlighted menu bars
/// (only alpha matters). The menu bar ignores a button's tint on templates, so the dev build's
/// orange is drawn into the image instead.
///
/// Secondary numbers draw at half alpha; a forecast glyph keeps full strength so a cap still reads.
enum StatusIcon {
    private static let height: CGFloat = 18
    private static let ringSide: CGFloat = 14
    private static let line: CGFloat = 2
    private static var font: NSFont { .monospacedDigitSystemFont(ofSize: 13, weight: .regular) }
    private static let secondaryAlpha: CGFloat = 0.5

    static func image(for label: MenuBarLabel, tint: NSColor? = nil) -> NSImage {
        let color = tint ?? .black
        let alpha = label.secondary ? secondaryAlpha : 1
        var parts: [Part] = [mark(label.mark, color: color, alpha: alpha)]
        if !label.text.isEmpty {
            parts.append(.text(NSAttributedString(string: label.text, attributes: [.font: font, .foregroundColor: color.withAlphaComponent(alpha)])))
        }
        for glyph in label.glyphs {
            switch glyph {
            case .willCap: parts.append(.symbol("hourglass", size: 10, color: color, alpha: 1))
            case .atCap: parts.append(.symbol("bolt.fill", size: 10, color: color, alpha: 1))
            case .stale: parts.append(.symbol("clock", size: 10, color: color, alpha: alpha))
            }
        }

        let gaps = zip(parts, parts.dropFirst()).map { $0.isText || $1.isText ? 4 : 2 as CGFloat }
        let width = ceil(parts.map(\.width).reduce(0, +) + gaps.reduce(0, +))
        let image = NSImage(size: NSSize(width: max(width, 1), height: height), flipped: false) { rect in
            var x: CGFloat = 0
            for (index, part) in parts.enumerated() {
                part.draw(at: x, height: rect.height)
                x += part.width + (index < gaps.count ? gaps[index] : 0)
            }
            return true
        }
        image.isTemplate = tint == nil
        return image
    }

    private static func mark(_ mark: MenuBarLabel.Mark, color: NSColor, alpha: CGFloat) -> Part {
        switch mark {
        case .ring(let fraction): .ring(fraction, color: color, alpha: alpha)
        case .emptyRing: .ring(0, color: color, alpha: alpha)
        case .noAccounts: .symbol("gauge.with.dots.needle.33percent", size: 13, color: color, alpha: 1)
        case .offline: .symbol("wifi.slash", size: 12, color: color, alpha: alpha)
        case .stopped: .symbol("exclamationmark.circle", size: 13, color: color, alpha: 1)
        case .revoked: .symbol("nosign", size: 13, color: color, alpha: 1)
        }
    }

    private enum Part {
        case ring(Double, color: NSColor, alpha: CGFloat)
        case text(NSAttributedString)
        case symbol(String, size: CGFloat, color: NSColor, alpha: CGFloat)

        var isText: Bool { if case .text = self { true } else { false } }

        var width: CGFloat {
            switch self {
            case .ring: StatusIcon.ringSide
            case .text(let string): ceil(string.size().width)
            case .symbol(let name, let size, _, _): Self.symbolImage(name, size: size, color: nil)?.size.width ?? size
            }
        }

        func draw(at x: CGFloat, height: CGFloat) {
            switch self {
            case .ring(let fraction, let color, let alpha):
                StatusIcon.drawRing(fraction, color: color.withAlphaComponent(alpha), at: NSPoint(x: x, y: (height - StatusIcon.ringSide) / 2))
            case .text(let string):
                let size = string.size()
                string.draw(at: NSPoint(x: x, y: (height - size.height) / 2))
            case .symbol(let name, let size, let color, let alpha):
                guard let image = Self.symbolImage(name, size: size, color: color) else { return }
                let rect = NSRect(x: x, y: (height - image.size.height) / 2, width: image.size.width, height: image.size.height)
                image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: alpha)
            }
        }

        /// A bold SF Symbol at `size`, filled with `color` (template black without one).
        static func symbolImage(_ name: String, size: CGFloat, color: NSColor?) -> NSImage? {
            var config = NSImage.SymbolConfiguration(pointSize: size, weight: .bold)
            if let color { config = config.applying(.init(paletteColors: [color])) }
            return NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
        }
    }

    /// A faint full circle with the used share drawn solid, clockwise from 12 o'clock.
    private static func drawRing(_ fraction: Double, color: NSColor, at origin: NSPoint) {
        let center = NSPoint(x: origin.x + ringSide / 2, y: origin.y + ringSide / 2)
        let radius = (ringSide - line) / 2

        let track = NSBezierPath()
        track.appendArc(withCenter: center, radius: radius, startAngle: 0, endAngle: 360)
        track.lineWidth = line
        color.withAlphaComponent(color.alphaComponent * 0.3).setStroke()
        track.stroke()

        guard fraction > 0 else { return }
        let arc = NSBezierPath()
        arc.appendArc(withCenter: center, radius: radius, startAngle: 90, endAngle: 90 - 360 * CGFloat(min(fraction, 1)), clockwise: true)
        arc.lineWidth = line
        arc.lineCapStyle = .round
        color.setStroke()
        arc.stroke()
    }
}
