import SwiftUI
import TallyState

// Pieces every History section shares: the heat scale, the day axis, number formats and the one
// hover readout style used by heat cells and chart bars alike.

/// The five tints for a day's peak 5 hour use. Amber means "will cap" only, so 80 to 99% gets a
/// strong neutral instead.
enum HeatLevel: CaseIterable {
    case none, low, mid, high, cap

    init(_ day: DayUsage?) {
        guard let day, day.peakFive > 0 || day.cost > 0 || day.capHits > 0 else { self = .none; return }
        switch day.peakFive {
        case _ where day.capHits > 0 || day.peakFive >= 1: self = .cap
        case 0.8...: self = .high
        case 0.5...: self = .mid
        default: self = .low
        }
    }

    var color: Color {
        switch self {
        case .none: Color.primary.opacity(0.13)
        case .low: Color.green.opacity(0.42)
        case .mid: Color.green
        case .high: Color.primary.opacity(0.55)
        case .cap: Color.red
        }
    }

    var title: String {
        switch self {
        case .none: "none"
        case .low: "under 50%"
        case .mid: "50 to 79%"
        case .high: "80 to 99%"
        case .cap: "cap hit"
        }
    }
}

enum HistoryFormat {
    /// `$460.88`: History always shows cents, so rows add up to the total by eye.
    static func usd(_ value: Double) -> String {
        "$" + value.formatted(.number.precision(.fractionLength(2)))
    }

    static func percent(_ fraction: Double) -> String {
        "\(Int((fraction * 100).rounded()))%"
    }

    /// `Wed 26`, or `Sun 30 (today)`.
    static func row(_ day: HistoryDay, isToday: Bool) -> String {
        let text = day.date.formatted(.dateTime.weekday(.abbreviated).day())
        return isToday ? "\(text) (today)" : text
    }

    /// `Wed, Nov 26`, for hover readouts.
    static func long(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    static func short(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).day())
    }

    /// `Nov 1 to Nov 30`.
    static func range(_ days: [HistoryDay]) -> String {
        guard let first = days.first, let last = days.last else { return "" }
        return "\(short(first.date)) to \(short(last.date))"
    }

    /// `just now`, `42m ago`, `3h ago`.
    static func ago(_ date: Date, now: Date) -> String {
        let minutes = Int(min(max(now.timeIntervalSince(date), 0), 366 * 86_400) / 60)
        return minutes < 1 ? "just now" : minutes < 60 ? "\(minutes)m ago" : "\(minutes / 60)h ago"
    }
}

/// The x labels every History chart uses, so the heat strips and the bar chart read alike:
/// every day for 7 days, Mondays for 30, the first of each month for 90, and always "Today" last.
enum HistoryAxis {
    struct Label: Hashable {
        let index: Int
        let text: String
    }

    static func labels(_ days: [HistoryDay], calendar: Calendar = .current) -> [Label] {
        guard !days.isEmpty else { return [] }
        let last = days.count - 1
        var out: [Label] = []
        for (i, day) in days.enumerated() where i < last {
            let c = calendar.dateComponents([.weekday, .day], from: day.date)
            switch days.count {
            case ...7:
                out.append(Label(index: i, text: day.date.formatted(.dateTime.weekday(.abbreviated))))
            case ...31:
                // Mondays, unless one would crowd "Today".
                if c.weekday == 2, last - i >= 3 { out.append(Label(index: i, text: day.date.formatted(.dateTime.weekday(.abbreviated).day()))) }
            default:
                if c.day == 1, last - i >= 8 { out.append(Label(index: i, text: HistoryFormat.short(day.date))) }
            }
        }
        out.append(Label(index: last, text: "Today"))
        return out
    }
}

/// The one hover readout: a day, then its spend, peaks and cap hits. Used over heat cells and
/// chart bars.
struct HoverReadout: View {
    let title: String
    let day: DayUsage?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 11, weight: .semibold))
            Group {
                if let day {
                    HStack(spacing: 6) {
                        Text(HistoryFormat.usd(day.cost))
                        Text("5 hour \(HistoryFormat.percent(day.peakFive))")
                        Text("weekly \(HistoryFormat.percent(day.peakWeek))")
                        if day.capHits > 0 { CapHits(count: day.capHits) }
                    }
                } else {
                    Text("No data")
                }
            }
            .font(.system(size: 11))
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
        .fixedSize()
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(.regularMaterial))
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.separator, lineWidth: 0.5))
        .shadow(color: .black.opacity(0.15), radius: 4, y: 1)
        .allowsHitTesting(false)
    }
}

/// The one cap-hit treatment: a red bolt and the count. Zero reads as a plain secondary "0".
struct CapHits: View {
    let count: Int

    var body: some View {
        if count > 0 {
            HStack(spacing: 2) {
                Image(systemName: "bolt.fill").font(.system(size: 9, weight: .semibold))
                Text("\(count)")
            }
            .foregroundStyle(.red)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(count) cap \(count == 1 ? "hit" : "hits")")
        } else {
            Text("0").foregroundStyle(.secondary)
        }
    }
}

/// One swatch and its words, for the heat legend.
struct HeatSwatch: View {
    let level: HeatLevel

    var body: some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 1.5).fill(level.color).frame(width: 8, height: 8)
                .overlay(RoundedRectangle(cornerRadius: 1.5).strokeBorder(.separator, lineWidth: level == .none ? 0.5 : 0))
            Text(level.title)
        }
    }
}

/// The engine's plan fit verdicts, one sentence per account that has one.
struct PlanFitLines: View {
    let accounts: [HistoryAccount]
    /// With one account in view, "fits" is worth saying too.
    let single: Bool

    var body: some View {
        let lines = accounts.compactMap(sentence)
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(lines, id: \.self) { line in
                    Label {
                        Text(line)
                    } icon: {
                        Image(systemName: "gauge.with.dots.needle.33percent").foregroundStyle(.secondary)
                    }
                }
            }
            .font(.system(size: 12))
        }
    }

    private func sentence(_ a: HistoryAccount) -> String? {
        switch a.planFit {
        case .tight(let hits)?:
            return "\(a.label) is tight: it hit the 5 hour cap \(hits) \(hits == 1 ? "time" : "times") in the last 7 days."
        case .roomy(let peak, let cheaper)?:
            let tail = cheaper.map { ", so \($0) would likely cover it" } ?? ""
            return "\(a.label) is roomy: weekly never passed \(HistoryFormat.percent(peak))\(tail)."
        case .fits(let peak)? where single:
            return "\(a.label) fits its plan: weekly peaked at \(HistoryFormat.percent(peak)) in the last 30 days."
        default:
            return nil
        }
    }
}

/// A big number over its caption, for the four readouts at the top.
struct HistoryReadout<Value: View>: View {
    let caption: String
    @ViewBuilder let value: Value

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            value.readout(.system(size: 26, weight: .semibold, design: .rounded))
            Text(caption).font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }
}
