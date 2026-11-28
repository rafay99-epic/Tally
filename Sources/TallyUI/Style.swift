import Foundation
import SwiftUI
import TallyModels

/// Status colors and formatting shared by every Tally view.
enum Style {
    /// System green until 80% used, orange to 95%, red after.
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
}

enum Format {
    /// When a window resets: `34m` or `2h 10m` within a day, the weekday (`Tue`) after that.
    /// Empty once the moment has passed.
    static func reset(at date: Date?, from now: Date) -> String {
        guard let date, date > now else { return "" }
        let minutes = Int(date.timeIntervalSince(now) / 60) + 1
        switch minutes {
        case ..<60: return "\(minutes)m"
        case ..<(24 * 60): return "\(minutes / 60)h \(minutes % 60)m"
        default: return date.formatted(.dateTime.weekday(.abbreviated))
        }
    }

    /// `$49` from ten dollars up, `$8.78` below.
    static func dollars(_ value: Double) -> String {
        value.formatted(.currency(code: "USD").precision(.fractionLength(value >= 10 ? 0 : 2)))
    }

    static func day(_ date: Date) -> String {
        date.formatted(.dateTime.month(.abbreviated).day())
    }

    /// `just now`, `4m ago`, `2h ago`.
    static func ago(_ date: Date, from now: Date) -> String {
        let minutes = Int(now.timeIntervalSince(date) / 60)
        return minutes < 1 ? "just now" : minutes < 60 ? "\(minutes)m ago" : "\(minutes / 60)h ago"
    }
}
