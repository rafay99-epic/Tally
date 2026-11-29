import Charts
import SwiftUI
import TallyState

/// One account: peak 5 hour use per day as bars on a 0 to 100% axis, with the 5 hour cap line,
/// blue weekly reset lines, a bolt over cap days and today in amber when the engine says it will
/// cap. Hovering a bar shows that day.
struct PeakChart: View {
    let account: HistoryAccount
    let days: [HistoryDay]
    let rows: [String: DayUsage]
    let now: Date
    /// The hovered day's index in `days`.
    @State private var hovered: Int?

    private var calendar: Calendar { .current }

    /// The engine forecasts a cap later today; amber is reserved for this.
    private var willCapToday: Bool {
        guard !account.atCap, let capAt = account.capAt else { return false }
        return calendar.isDate(capAt, inSameDayAs: now)
    }

    /// Weekly reset moments inside the span, stepping back a week at a time from the next one,
    /// as x positions: day index plus the fraction of the day, where a bar spans index ± 0.5.
    private var resets: [Double] {
        guard let next = account.weeklyResetsAt, let first = days.first?.date else { return [] }
        var out: [Double] = []
        var at = next
        while at > first {
            let x = at.timeIntervalSince(first) / 86_400 - 0.5
            if x < Double(days.count) - 0.5 { out.append(x) }
            guard let previous = calendar.date(byAdding: .day, value: -7, to: at) else { break }
            at = previous
        }
        return out
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 14) {
                Text("Peak 5 hour per day").font(.system(size: 12, weight: .medium))
                Spacer()
                legend
            }
            chart.frame(height: 160).padding(.bottom, 22)
        }
    }

    private var legend: some View {
        HStack(spacing: 12) {
            if let reset = account.weeklyResetsAt {
                HStack(spacing: 4) {
                    Rectangle().fill(.blue).frame(width: 1.5, height: 10)
                    Text("Weekly reset, \(reset.formatted(.dateTime.weekday(.wide)))s")
                }
            }
            HStack(spacing: 4) {
                Rectangle().fill(.red).frame(width: 10, height: 1.5)
                Text("5 hour cap")
            }
            HStack(spacing: 3) {
                Image(systemName: "bolt.fill").foregroundStyle(.red)
                Text("cap hit")
            }
            if willCapToday {
                HStack(spacing: 3) {
                    Image(systemName: "hourglass").foregroundStyle(.orange)
                    Text("will cap today")
                }
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
    }

    private func color(_ day: HistoryDay, isToday: Bool) -> Color {
        let level = HeatLevel(rows[day.key])
        return isToday && willCapToday && level != .cap ? .orange : level.color
    }

    private var chart: some View {
        Chart {
            ForEach(resets, id: \.self) { x in
                RuleMark(x: .value("Weekly reset", x))
                    .foregroundStyle(.blue.opacity(0.8))
                    .lineStyle(StrokeStyle(lineWidth: 1))
            }
            ForEach(days.indices, id: \.self) { i in bar(i) }
            RuleMark(y: .value("5 hour cap", 100))
                .foregroundStyle(.red)
                .lineStyle(StrokeStyle(lineWidth: 1))
                .annotation(position: .top, alignment: .leading, spacing: 1) {
                    Text("5 hour cap").font(.system(size: 10)).foregroundStyle(.red)
                }
            if let hovered, days.indices.contains(hovered) { readout(hovered) }
        }
        .chartYScale(domain: 0...112)
        .chartXScale(domain: -0.5...(Double(days.count) - 0.5))
        .chartYAxis {
            AxisMarks(position: .leading, values: [0, 25, 50, 75, 100]) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5))
                AxisValueLabel {
                    if let v = value.as(Int.self) { Text("\(v)%").font(.system(size: 10)) }
                }
            }
        }
        .chartXAxis(.hidden)
        .chartOverlay { proxy in overlay(proxy) }
        .accessibilityLabel("\(account.label), peak 5 hour use per day")
    }

    /// Day `i`'s bar, centered on its index, with a bolt on cap days or the hourglass today.
    @ChartContentBuilder
    private func bar(_ i: Int) -> some ChartContent {
        let day = days[i]
        let value = rows[day.key]
        let isToday = i == days.count - 1
        let peak = min((value?.peakFive ?? 0) * 100, 100)
        let x = Double(i)
        RectangleMark(xStart: .value("Day", x - 0.35), xEnd: .value("Day", x + 0.35),
                      yStart: .value("Peak 5 hour", 0.0), yEnd: .value("Peak 5 hour", peak))
            .foregroundStyle(color(day, isToday: isToday))
            .cornerRadius(2)
            .annotation(position: .top, spacing: 2) {
                if let value, value.capHits > 0 {
                    Image(systemName: "bolt.fill").font(.system(size: 8, weight: .semibold)).foregroundStyle(.red)
                } else if isToday, willCapToday {
                    Image(systemName: "hourglass").font(.system(size: 8, weight: .semibold)).foregroundStyle(.orange)
                }
            }
    }

    @ChartContentBuilder
    private func readout(_ i: Int) -> some ChartContent {
        let day = days[i]
        RuleMark(x: .value("Day", Double(i)))
            .foregroundStyle(.primary.opacity(0.12))
            .lineStyle(StrokeStyle(lineWidth: 12))
            .annotation(position: .top, spacing: 0, overflowResolution: .init(x: .fit(to: .chart), y: .fit(to: .chart))) {
                HoverReadout(title: HistoryFormat.long(day.date), day: rows[day.key])
            }
    }

    /// The day labels, drawn like the heat strips' so every History chart reads alike, and the
    /// hover tracking.
    private func overlay(_ proxy: ChartProxy) -> some View {
        GeometryReader { geo in
            if let frame = proxy.plotFrame {
                let plot = geo[frame]
                ForEach(HistoryAxis.labels(days), id: \.self) { label in
                    if let x = proxy.position(forX: Double(label.index)) {
                        Text(label.text)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize()
                            .position(x: plot.minX + min(max(x, 14), plot.width - 14), y: plot.maxY + 12)
                    }
                }
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .frame(width: plot.width, height: plot.height)
                    .offset(x: plot.minX, y: plot.minY)
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let point):
                            guard let x = proxy.value(atX: point.x, as: Double.self) else { return }
                            hovered = min(max(Int(x.rounded()), 0), days.count - 1)
                        case .ended:
                            hovered = nil
                        }
                    }
            }
        }
    }
}
