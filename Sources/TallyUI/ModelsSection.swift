import SwiftUI
import TallyModels
import TallyState

/// Spend and tokens per model from the `cmd` CLI's logs on this Mac, with a span picker.
/// Labelled as machine-wide: the logs don't record which account a turn used.
struct ModelsSection: View {
    @Bindable var models: ModelUsageStore
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                IconTile(symbol: "cpu", tint: .purple, size: 22, font: .system(size: 11, weight: .medium), cornerRadius: 6)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Models").font(.system(size: 13, weight: .semibold))
                    Text("This Mac · cmd CLI").font(.caption2).foregroundStyle(.secondary)
                }
                Spacer()
                Picker("Span", selection: $models.span) {
                    ForEach(ModelUsageStore.Span.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.mini)
                .fixedSize()
            }

            if let model = models.defaultModel {
                HStack(spacing: 5) {
                    Text("Default model").foregroundStyle(.secondary)
                    Text(ModelUsage.name(of: model))
                        .fontWeight(.medium)
                }
                .font(.caption)
            }

            let rows = Array(models.models.prefix(5))
            if rows.isEmpty {
                Text(emptyText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                let top = max(rows.map(\.cost).max() ?? 0, 0.000_001)
                let topTokens = max(rows.map(\.tokens).max() ?? 0, 1)
                VStack(spacing: 8) {
                    ForEach(rows) { model in
                        ModelRow(model: model, share: top > 0.000_001 ? model.cost / top : Double(model.tokens) / Double(topTokens))
                    }
                }
                HStack {
                    Text("\(models.models.reduce(0) { $0 + $1.turns }.formatted()) turns")
                    Spacer()
                    Text("\(Format.dollars(models.total)) total")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            }
        }
        .padding(10)
        .insetCard(fill: 0.4, border: 0.4, cornerRadius: 10)
    }

    private var emptyText: String {
        guard let last = models.lastTurn else { return "No cmd CLI turns on this Mac in the last 30 days." }
        return "No cmd CLI turns in this span. Last one \(Format.day(last))."
    }
}

private struct ModelRow: View {
    let model: ModelUsage
    /// Bar length relative to the top row, 0...1.
    let share: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(model.name).font(.system(size: 12, weight: .medium)).lineLimit(1)
                if let provider = model.provider {
                    Text(provider).font(.caption2).foregroundStyle(.tertiary)
                }
                Spacer()
                Text(Format.tokens(model.tokens)).font(.caption2).foregroundStyle(.secondary)
                Text(Format.dollars(model.cost))
                    .readout(.system(.caption, design: .rounded, weight: .semibold))
                    .frame(minWidth: 44, alignment: .trailing)
            }
            GeometryReader { proxy in
                Capsule().fill(.quaternary.opacity(0.6))
                    .overlay(alignment: .leading) {
                        Capsule().fill(Color.purple.opacity(0.75)).frame(width: max(proxy.size.width * share, 3))
                    }
            }
            .frame(height: 4)
        }
        .help("\(model.turns.formatted()) turns · \(Int((model.cacheHitRate * 100).rounded()))% of input from cache")
    }
}
