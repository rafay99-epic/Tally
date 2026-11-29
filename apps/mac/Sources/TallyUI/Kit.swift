import SwiftUI

// Vitals' design kit, trimmed to what Tally uses. System fonts, SF Symbols, system materials;
// it follows the Mac's light or dark appearance.

/// A tinted SF Symbol on a rounded square, 26 pt by default.
struct IconTile: View {
    let symbol: String
    let tint: Color
    var size: CGFloat = 26
    var font: Font = .system(size: 12, weight: .medium)
    var cornerRadius: CGFloat = 7

    var body: some View {
        Image(systemName: symbol)
            .font(font)
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(tint)
            .frame(width: size, height: size)
            .background(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(tint.opacity(0.14)))
    }
}

/// `checkmark.circle.fill` in the accent color when selected, a quaternary circle otherwise.
struct SelectionMark: View {
    let selected: Bool
    var size: CGFloat = 16

    var body: some View {
        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
            .font(.system(size: size))
            .foregroundStyle(selected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.quaternary))
            .accessibilityLabel(selected ? "Shown in the menu bar" : "Not shown in the menu bar")
    }
}

/// A card section: icon tile and title over its content, on an inset card.
struct Card<Content: View>: View {
    let title: String
    let symbol: String
    let tint: Color
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 9) {
                IconTile(symbol: symbol, tint: tint)
                Text(title).font(.system(size: 13, weight: .semibold))
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .insetCard(fill: 0.35)
    }
}

extension View {
    /// Vitals' card surface: a faint quaternary fill with a hairline separator border.
    func insetCard(fill: Double = 0.3, border: Double = 0.5, cornerRadius: CGFloat = 12) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        return background(shape.fill(.quaternary.opacity(fill)))
            .overlay(shape.strokeBorder(.separator.opacity(border), lineWidth: 1))
    }

    /// A small tinted capsule, for status like "GOAT" or "Key revoked".
    func capsuleTag(_ tint: Color, fill: Double = 0.16) -> some View {
        padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Capsule().fill(tint.opacity(fill)))
            .foregroundStyle(tint)
    }

    /// Rounded, monospaced digits that roll when the value changes.
    func readout(_ font: Font) -> some View {
        self.font(font).monospacedDigit().contentTransition(.numericText())
    }
}

/// A small bordered button with only an SF Symbol, and its tooltip (which also names it for
/// VoiceOver). Disabled, it dims as a whole and keeps its glyph.
struct IconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .medium))
                .frame(width: 14, height: 14)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Copies on click, then shows Tally's one "Copied" treatment for two seconds: a green
/// checkmark, plus the word "Copied" when the button has a title. `copy` returns false when
/// nothing was copied, and the button stays as it was.
struct CopyButton: View {
    /// Nil for an icon-only button.
    var title: String?
    var symbol = "doc.on.doc"
    let help: String
    let copy: () async -> Bool
    @State private var copied = false

    var body: some View {
        Group {
            if copied {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark").foregroundStyle(.green)
                    if title != nil { Text("Copied") }
                }
                .font(.system(size: 11, weight: .medium))
                .frame(minWidth: 14, minHeight: 20)
                .padding(.horizontal, title == nil ? 4 : 6)
                .help("Copied")
                .accessibilityLabel("Copied")
            } else if let title {
                Button(title, action: run).controlSize(.small).help(help)
            } else {
                IconButton(symbol: symbol, help: help, action: run)
            }
        }
    }

    private func run() {
        Task {
            guard await copy() else { return }
            copied = true
            try? await Task.sleep(for: .seconds(2))
            copied = false
        }
    }
}

/// A row title with a secondary line under it and controls on the right, as Settings lays out
/// every row. `tint` colors the subtitle (red for a failure).
struct SettingRow<Controls: View>: View {
    let title: String
    var subtitle: String?
    var symbol: String?
    var tint: Color = .gray
    var subtitleTint: Color?
    @ViewBuilder let controls: Controls

    var body: some View {
        HStack(spacing: 10) {
            if let symbol { IconTile(symbol: symbol, tint: tint, size: 24, font: .system(size: 11, weight: .medium), cornerRadius: 6) }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 12.5))
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(subtitleTint.map(AnyShapeStyle.init) ?? AnyShapeStyle(.secondary))
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                }
            }
            Spacer(minLength: 8)
            controls
        }
    }
}
