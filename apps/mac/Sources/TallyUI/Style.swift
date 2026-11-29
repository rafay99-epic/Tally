import Foundation
import SwiftUI
import TallyModels

/// Status colors and formatting shared by every Tally view.
enum Style {
    /// Settings rows: green until 80% used, orange to 95%, red after.
    static func tint(for fraction: Double) -> Color {
        fraction >= 0.95 ? .red : fraction >= 0.8 ? .orange : .green
    }

    static func tint(for error: FetchError?) -> Color {
        switch error {
        case nil: .green
        case .revoked?: .red
        default: .orange
        }
    }

    /// A panel value: red at the cap, amber when it will cap (amber means only that), green
    /// otherwise. Numbers that aren't current go secondary, but a cap forecast keeps its color.
    static func value(atCap: Bool, willCap: Bool, live: Bool) -> Color {
        atCap ? .red : willCap ? .orange : live ? .green : .secondary
    }

    /// One fixed tile color per account, by its place in the list, so Work stays blue everywhere.
    static func accountTint(_ index: Int) -> Color {
        let palette: [Color] = [.blue, .purple, .teal, .indigo, .pink, .brown, .mint, .cyan]
        return palette[((index % palette.count) + palette.count) % palette.count]
    }
}

enum Format {
    /// When a window resets: `34m` or `2h 10m` within a day, the weekday (`Tue`) after that.
    /// Empty once the moment has passed.
    static func reset(at date: Date?, from now: Date) -> String {
        // Over a year away means a bad timestamp; showing nothing beats trapping in Int().
        guard let date, date > now, date.timeIntervalSince(now) < 366 * 86_400 else { return "" }
        let minutes = Int(date.timeIntervalSince(now) / 60) + 1
        switch minutes {
        case ..<60: return "\(minutes)m"
        case ..<(24 * 60): return "\(minutes / 60)h \(minutes % 60)m"
        default: return date.formatted(.dateTime.weekday(.abbreviated))
        }
    }

    /// A moment in words: `4:40 PM` today, `Sat` within a week, `Dec 18` after that.
    static func when(_ date: Date, from now: Date) -> String {
        if Calendar.current.isDate(date, inSameDayAs: now) { return time(date) }
        if date > now, date.timeIntervalSince(now) < 6 * 86_400 { return date.formatted(.dateTime.weekday(.abbreviated)) }
        return day(date)
    }

    /// `4:40 PM`.
    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    /// `$49` from ten dollars up, `$8.78` below. Always a plain `$`: Command Code bills in US dollars,
    /// and a currency style would print `US$` in many regions.
    static func dollars(_ value: Double) -> String {
        "$" + value.formatted(.number.precision(.fractionLength(value >= 10 ? 0 : 2)))
    }

    /// `$41.20`, or `$0.015` under a dime, so spend lines keep their cents and small per-turn
    /// costs don't read as zero.
    static func cents(_ value: Double) -> String {
        "$" + value.formatted(.number.precision(.fractionLength(value > 0 && value < 0.1 ? 3 : 2)))
    }

    /// `40m` or `2h 5m`.
    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = max(Int(min(seconds, 366 * 86_400) / 60), 1)
        return minutes < 60 ? "\(minutes)m" : "\(minutes / 60)h \(minutes % 60)m"
    }

    /// `950`, `12.4K`, `1.2M`.
    static func tokens(_ count: Int) -> String {
        count.formatted(.number.notation(.compactName).precision(.significantDigits(1...3)))
    }

    /// `2.4 MB`.
    static func bytes(_ count: Double) -> String {
        Int64(count).formatted(.byteCount(style: .file))
    }

    /// `48%`.
    static func percent(_ fraction: Double) -> String {
        "\(Int((fraction * 100).rounded()))%"
    }

    static func day(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).day())
    }

    /// `just now`, `4m ago`, `2h ago`.
    static func ago(_ date: Date, from now: Date) -> String {
        let minutes = Int(min(max(now.timeIntervalSince(date), 0), 366 * 86_400) / 60)
        return minutes < 1 ? "just now" : minutes < 60 ? "\(minutes)m ago" : "\(minutes / 60)h ago"
    }

    /// `3h 12m` of uptime.
    static func uptime(_ seconds: TimeInterval) -> String {
        let minutes = max(Int(seconds / 60), 0)
        if minutes < 60 { return "\(minutes)m" }
        if minutes < 24 * 60 { return "\(minutes / 60)h \(minutes % 60)m" }
        return "\(minutes / 1440)d \(minutes / 60 % 24)h"
    }
}
