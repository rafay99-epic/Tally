import SwiftUI

/// One limit in an expanded account card: caption, value with its forecast glyph (hourglass when
/// it will cap, bolt at the cap), a thin bar of what's used, and a caption under it. Without a
/// fraction the bar's track stays empty, so the three columns keep one height.
struct Meter: View {
    let label: String
    let value: String
    let fraction: Double?
    let tint: Color
    var glyph: String?
    var caption: String = ""
    var help: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value)
                    .readout(.system(size: 15, weight: .semibold, design: .rounded))
                if let glyph {
                    Image(systemName: glyph).font(.system(size: 9, weight: .bold))
                }
            }
            .foregroundStyle(tint)
            Bar(fraction: fraction ?? 0, tint: tint)
            Text(caption.isEmpty ? " " : caption)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .monospacedDigit()
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .help(help ?? "")
        .accessibilityElement(children: .combine)
    }
}

/// A 3 pt capsule bar on a faint track, filled from the left.
struct Bar: View {
    let fraction: Double
    let tint: Color
    var height: CGFloat = 3

    var body: some View {
        GeometryReader { proxy in
            Capsule().fill(.quaternary)
                .overlay(alignment: .leading) {
                    if fraction > 0 {
                        Capsule().fill(tint).frame(width: max(proxy.size.width * min(fraction, 1), height))
                    }
                }
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}
