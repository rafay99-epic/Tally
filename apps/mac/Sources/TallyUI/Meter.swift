import SwiftUI
import TallyModels

/// One limit inside an account card: caption and value on top, a native progress bar below,
/// tinted green, orange or red by how much is used. Without a window it shows only the value.
struct Meter: View {
    let label: String
    let window: UsageWindow?
    let value: String
    var detail: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(label)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(value)
                    .readout(.system(.caption, design: .rounded, weight: .semibold))
                    .foregroundStyle(window.map { Style.tint(for: $0.fraction) } ?? .primary)
            }
            ProgressView(value: window?.fraction ?? 0)
                .progressViewStyle(.linear)
                .tint(window.map { Style.tint(for: $0.fraction) } ?? .secondary)
                .controlSize(.small)
            Text(detail.isEmpty ? " " : detail)
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
