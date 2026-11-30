import SwiftUI
import TallyState

// The two History tables. Both keep the header and the total row pinned while the rows scroll,
// and both total only what the engine returned: spend and cap hits add up, peaks are maxima.

/// A column: title, width (nil takes the rest) and alignment.
private struct Column {
    let title: String
    let width: CGFloat?
    var alignment: Alignment = .trailing
}

private struct TableRow<Cells: View>: View {
    let columns: [Column]
    var striped = false
    var bold = false
    @ViewBuilder let cells: Cells

    var body: some View {
        HStack(spacing: 12) { cells }
            .font(.system(size: 12, weight: bold ? .semibold : .regular))
            .monospacedDigit()
            .padding(.horizontal, 6)
            .frame(height: 22)
            .background(striped ? Color.primary.opacity(0.04) : .clear, in: RoundedRectangle(cornerRadius: 4))
    }
}

private struct Header: View {
    let columns: [Column]

    var body: some View {
        HStack(spacing: 12) {
            ForEach(columns.indices, id: \.self) { i in
                cell(Text(columns[i].title), columns[i])
            }
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 6)
        .frame(height: 20)
        .overlay(alignment: .bottom) { Divider() }
    }
}

/// Places a cell at its column's width and alignment.
private func cell(_ content: some View, _ column: Column) -> some View {
    content
        .lineLimit(1)
        .frame(maxWidth: column.width ?? .infinity, alignment: column.alignment)
        .frame(width: column.width)
}

private struct Totals {
    var cost = 0.0, capHits = 0, peakFive = 0.0, peakWeek = 0.0

    mutating func add(_ d: DayUsage) {
        cost += d.cost
        capHits += d.capHits
        peakFive = max(peakFive, d.peakFive)
        peakWeek = max(peakWeek, d.peakWeek)
    }
}

/// All accounts: one row per account over the span, then the span's total.
struct AccountTable: View {
    let accounts: [HistoryAccount]
    let days: [HistoryDay]
    let usage: (UUID) -> [String: DayUsage]

    private let columns = [
        Column(title: "Account", width: nil, alignment: .leading),
        Column(title: "Spend", width: 84),
        Column(title: "Cap hits", width: 64),
        Column(title: "Peak 5 hour", width: 80),
        Column(title: "Peak weekly", width: 80),
    ]

    var body: some View {
        let totals = accounts.map { a in days.reduce(into: Totals()) { t, d in usage(a.id)[d.key].map { t.add($0) } } }
        let all = totals.reduce(into: Totals()) { t, x in
            t.cost += x.cost; t.capHits += x.capHits
            t.peakFive = max(t.peakFive, x.peakFive); t.peakWeek = max(t.peakWeek, x.peakWeek)
        }
        VStack(spacing: 0) {
            Header(columns: columns)
            // Six rows fit; more scroll under the pinned header and total.
            if accounts.count > 6 {
                ScrollView { rows(totals) }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(height: 22 * 6)
            } else {
                rows(totals)
            }
            Divider()
            TableRow(columns: columns, bold: true) {
                cell(Text("\(days.count) days"), columns[0])
                values(all)
            }
        }
    }

    private func rows(_ totals: [Totals]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(accounts.enumerated()), id: \.element.id) { i, account in
                TableRow(columns: columns, striped: i.isMultiple(of: 2)) {
                    cell(HStack(spacing: 8) {
                        Text(account.label).truncationMode(.tail).help(account.label)
                        if account.isRevoked { Text("key revoked").foregroundStyle(.secondary) }
                    }, columns[0])
                    values(totals[i])
                }
            }
        }
    }

    @ViewBuilder private func values(_ t: Totals) -> some View {
        cell(Text(HistoryFormat.usd(t.cost)), columns[1])
        cell(CapHits(count: t.capHits), columns[2])
        cell(Text(HistoryFormat.percent(t.peakFive)), columns[3])
        cell(Text(HistoryFormat.percent(t.peakWeek)), columns[4])
    }
}

/// One account: a row per day, newest first, with the billing period's first day marked.
struct DailyTable: View {
    let days: [HistoryDay]
    let rows: [String: DayUsage]
    /// The first day of the current billing period, when the plan says when it renews.
    let periodStart: Date?

    private let columns = [
        Column(title: "Day", width: nil, alignment: .leading),
        Column(title: "Spend", width: 84),
        Column(title: "Peak 5 hour", width: 80),
        Column(title: "Peak weekly", width: 80),
        Column(title: "Cap hits", width: 64),
    ]

    var body: some View {
        let totals = days.reduce(into: Totals()) { t, d in rows[d.key].map { t.add($0) } }
        VStack(spacing: 0) {
            Header(columns: columns)
            ScrollView { list }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: 22 * min(CGFloat(days.count), 9) + (periodStart == nil ? 0 : 20))
            Divider()
            TableRow(columns: columns, bold: true) {
                cell(Text("\(days.count) days"), columns[0])
                cell(Text(HistoryFormat.usd(totals.cost)), columns[1])
                cell(Text(HistoryFormat.percent(totals.peakFive)), columns[2])
                cell(Text(HistoryFormat.percent(totals.peakWeek)), columns[3])
                cell(CapHits(count: totals.capHits), columns[4])
            }
        }
    }
}

extension DailyTable {
    /// The day rows, newest first, with the period boundary under its first day.
    var list: some View {
        let newest = Array(days.reversed())
        let lastKey = days.last?.key
        return LazyVStack(spacing: 0) {
            ForEach(Array(newest.enumerated()), id: \.element.id) { i, day in
                TableRow(columns: columns, striped: i.isMultiple(of: 2)) {
                    cell(Text(HistoryFormat.row(day, isToday: day.key == lastKey)), columns[0])
                    if let d = rows[day.key] {
                        cell(Text(HistoryFormat.usd(d.cost)), columns[1])
                        cell(Text(HistoryFormat.percent(d.peakFive)), columns[2])
                        cell(Text(HistoryFormat.percent(d.peakWeek)), columns[3])
                        cell(CapHits(count: d.capHits), columns[4])
                    } else {
                        cell(Text("No data").foregroundStyle(.secondary), columns[1])
                        cell(Text("-").foregroundStyle(.tertiary), columns[2])
                        cell(Text("-").foregroundStyle(.tertiary), columns[3])
                        cell(Text("-").foregroundStyle(.tertiary), columns[4])
                    }
                }
                if let periodStart, Calendar.current.isDate(day.date, inSameDayAs: periodStart), i < newest.count - 1 {
                    PeriodBoundary(start: periodStart)
                }
            }
        }
    }
}

/// The line under the billing period's first day: rows above it are this period.
private struct PeriodBoundary: View {
    let start: Date

    var body: some View {
        HStack(spacing: 6) {
            Rectangle().fill(.secondary).frame(width: 14, height: 1)
            Text("Billing period from \(HistoryFormat.short(start))")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
                .fixedSize()
            Rectangle().fill(.separator).frame(height: 1)
        }
        .padding(.horizontal, 6)
        .frame(height: 20)
        .accessibilityLabel("Rows above are the billing period that started \(HistoryFormat.short(start))")
    }
}
