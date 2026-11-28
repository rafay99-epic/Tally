import Foundation
import SwiftUI

/// Colors and formatting shared by every Tally view. True black, white primary text.
enum Style {
    static let background = Color.black
    static let separator = Color.white.opacity(0.12)
    static let track = Color.white.opacity(0.16)
    static let warn = Color(red: 0.95, green: 0.72, blue: 0.29)
    static let bad = Color(red: 1, green: 0.42, blue: 0.42)

    /// White until 80% used, amber to 95%, red after.
    static func fill(for fraction: Double) -> Color {
        fraction >= 0.95 ? bad : fraction >= 0.8 ? warn : .white
    }
}

enum Format {
    static func percent(_ fraction: Double) -> String {
        "\(Int((fraction * 100).rounded()))%"
    }

    /// `34m`, `2h 10m`, `3d 4h`. Empty once the moment has passed.
    static func countdown(to date: Date?, from now: Date) -> String {
        guard let date, date > now else { return "" }
        let minutes = Int(date.timeIntervalSince(now) / 60) + 1
        switch minutes {
        case ..<60: return "\(minutes)m"
        case ..<(24 * 60): return "\(minutes / 60)h \(minutes % 60)m"
        default: return "\(minutes / (24 * 60))d \(minutes % (24 * 60) / 60)h"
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
