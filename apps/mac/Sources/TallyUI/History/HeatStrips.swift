import SwiftUI
import TallyState

/// All accounts: one strip of daily cells per account, tinted by the day's peak 5 hour use, with
/// the cap hit count at the end, a shared day axis and the legend. Hovering a cell shows that day.
struct HeatStrips: View {
    let accounts: [HistoryAccount]
    let days: [HistoryDay]
    let usage: (UUID) -> [String: DayUsage]

    private let nameWidth: CGFloat = 150
    private let countWidth: CGFloat = 44

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(accounts) { account in
                let rows = usage(account.id)
                VStack(alignment: .trailing, spacing: 3) {
                    HStack(spacing: 12) {
                        Text(account.label)
                            .font(.system(size: 12))
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .frame(width: nameWidth, alignment: .leading)
                            .help(account.label)
                        Strip(label: account.label, days: days, rows: rows)
                        CapHits(count: days.reduce(0) { $0 + (rows[$1.key]?.capHits ?? 0) })
                            .font(.system(size: 12).monospacedDigit())
                            .frame(width: countWidth, alignment: .trailing)
                    }
                    if account.isRevoked {
                        Label("Key revoked, history kept", systemImage: "nosign")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .padding(.trailing, countWidth + 12)
                    }
                }
            }
            axis.padding(.leading, nameWidth + 12).padding(.trailing, countWidth + 12)
            legend.padding(.top, 4)
        }
    }

    private var axis: some View {
        GeometryReader { geo in
            let step = geo.size.width / CGFloat(max(days.count, 1))
            ForEach(HistoryAxis.labels(days), id: \.self) { label in
                Text(label.text)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize()
                    .position(x: min(max(step * (CGFloat(label.index) + 0.5), 14), geo.size.width - 14), y: 7)
            }
        }
        .frame(height: 14)
    }

    private var legend: some View {
        HStack(spacing: 10) {
            Text("Peak 5 hour per day").foregroundStyle(.primary)
            ForEach(HeatLevel.allCases, id: \.self) { HeatSwatch(level: $0) }
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
    }
}

/// One account's cells, drawn in a Canvas (90 cells times every account), with a hover readout.
private struct Strip: View {
    let label: String
    let days: [HistoryDay]
    let rows: [String: DayUsage]
    @State private var hovered: Int?

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let step = width / CGFloat(max(days.count, 1))
            Canvas { context, size in
                let gap: CGFloat = step > 4 ? 1 : 0
                for (i, day) in days.enumerated() {
                    let rect = CGRect(x: CGFloat(i) * step, y: 0, width: max(step - gap, 1), height: size.height)
                    context.fill(Path(roundedRect: rect, cornerRadius: min(1.5, step / 4)), with: .color(HeatLevel(rows[day.key]).color))
                }
                if let hovered {
                    let rect = CGRect(x: CGFloat(hovered) * step, y: 0, width: max(step - gap, 1), height: size.height)
                    context.stroke(Path(roundedRect: rect.insetBy(dx: -0.5, dy: -0.5), cornerRadius: 1.5), with: .color(.primary), lineWidth: 1)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let point): hovered = min(max(Int(point.x / step), 0), days.count - 1)
                case .ended: hovered = nil
                }
            }
            .overlay(alignment: .topLeading) {
                if let hovered, days.indices.contains(hovered) {
                    let day = days[hovered]
                    HoverReadout(title: "\(label) · \(HistoryFormat.long(day.date))", day: rows[day.key])
                        .alignmentGuide(.leading) { d in
                            // Centered over the cell, kept inside the strip.
                            let x = CGFloat(hovered) * step + step / 2 - d.width / 2
                            return -min(max(x, 0), max(width - d.width, 0))
                        }
                        .alignmentGuide(.top) { d in d.height + 6 }
                }
            }
        }
        .frame(height: 14)
        .zIndex(hovered == nil ? 0 : 1)
        .accessibilityElement()
        .accessibilityLabel("\(label), peak 5 hour use per day")
    }
}
