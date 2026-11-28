import Foundation

/// One saved reading of an account's 5 hour window, for sparklines and pace.
public struct UsageSample: Codable, Hashable, Sendable {
    public let at: Date
    public let used: Double
    public let cap: Double
    public let resetsAt: Date?

    public init(at: Date, used: Double, cap: Double, resetsAt: Date?) {
        self.at = at
        self.used = used
        self.cap = cap
        self.resetsAt = resetsAt
    }

    public var fraction: Double { cap > 0 ? min(max(used / cap, 0), 1) : 0 }
}

/// Where the 5 hour window is heading at the current rate of use.
public enum Pace: Hashable, Sendable {
    /// Use is climbing and reaches the cap before the window resets.
    case capIn(TimeInterval)
    /// Use is climbing, but the window resets first.
    case resetsFirst
    /// No use in the recent readings.
    case idle

    /// How far back the rate looks, and the least time it needs to say anything.
    static let lookback: TimeInterval = 60 * 60
    static let minimumSpan: TimeInterval = 4 * 60

    /// The rate over the last hour of readings from the current window. Nil until there are
    /// two readings at least four minutes apart, or when the window is already full.
    public static func estimate(from samples: [UsageSample], now: Date) -> Pace? {
        guard let last = samples.last, last.used < last.cap else { return nil }
        // Readings from before the last reset belong to another window.
        let window = samples.filter { now.timeIntervalSince($0.at) <= lookback && $0.resetsAt == last.resetsAt && $0.used <= last.used }
        guard let first = window.first, last.at.timeIntervalSince(first.at) >= minimumSpan else { return nil }
        let rate = (last.used - first.used) / last.at.timeIntervalSince(first.at)
        guard rate > 0 else { return .idle }
        let capAt = last.at.addingTimeInterval((last.cap - last.used) / rate)
        if let reset = last.resetsAt, capAt >= reset { return .resetsFirst }
        return .capIn(max(capAt.timeIntervalSince(now), 0))
    }
}
