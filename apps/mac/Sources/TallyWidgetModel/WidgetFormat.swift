import Foundation

/// Words for times and money in the widgets. WidgetKit's `Text(date, style: .relative)` renders
/// "2 hours, 30 minutes", so countdowns and ages use these instead, recomputed per timeline entry.
public enum WidgetFormat {
    /// `4:40 PM` today, `Sat` within the week, `Dec 18` after that.
    public static func when(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return date.formatted(date: .omitted, time: .shortened) }
        if date > now, date.timeIntervalSince(now) < 6 * 86_400 { return date.formatted(.dateTime.weekday(.abbreviated)) }
        return date.formatted(.dateTime.month(.abbreviated).day())
    }

    /// `in 2h 30m`, `in 40m`, or `now` once it has passed.
    public static func countdown(to date: Date, from now: Date) -> String {
        let minutes = Int(date.timeIntervalSince(now) / 60)
        guard minutes > 0 else { return "now" }
        let capped = min(minutes, 99 * 60)
        return capped < 60 ? "in \(capped)m" : "in \(capped / 60)h \(capped % 60)m"
    }

    /// `just now`, `42m ago`, `3h ago`.
    public static func ago(_ date: Date, now: Date) -> String {
        let minutes = Int(min(max(now.timeIntervalSince(date), 0), 366 * 86_400) / 60)
        return minutes < 1 ? "just now" : minutes < 60 ? "\(minutes)m ago" : "\(minutes / 60)h ago"
    }

    /// `$6.83`; `whole` drops the cents (`$42`), for monthly credits.
    public static func usd(_ value: Double, whole: Bool = false) -> String {
        "$" + value.formatted(.number.precision(.fractionLength(whole ? 0 : 2)))
    }
}
