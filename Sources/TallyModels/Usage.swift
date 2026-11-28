import Foundation

/// One rolling limit (5 hour or weekly) as Command Code reports it.
public struct UsageWindow: Hashable, Sendable {
    public let used: Double
    public let cap: Double
    public let resetsAt: Date?

    public init(used: Double, cap: Double, resetsAt: Date?) {
        self.used = used
        self.cap = cap
        self.resetsAt = resetsAt
    }

    /// Share of the window used, clamped to 0...1.
    public var fraction: Double { min(max(used / cap, 0), 1) }
}

/// One reading of `/alpha/billing/credits`.
public struct Usage: Hashable, Sendable {
    public let fiveHour: UsageWindow?
    public let weekly: UsageWindow?
    /// Monthly plan credits left, in USD.
    public let monthlyRemaining: Double
    /// Monthly plan credits granted, in USD, when the API reports it.
    public let monthlyGranted: Double?
    /// Top-up credits bought outside the plan, in USD.
    public let purchased: Double
    public let fetchedAt: Date

    public init(
        fiveHour: UsageWindow?,
        weekly: UsageWindow?,
        monthlyRemaining: Double,
        monthlyGranted: Double?,
        purchased: Double,
        fetchedAt: Date
    ) {
        self.fiveHour = fiveHour
        self.weekly = weekly
        self.monthlyRemaining = monthlyRemaining
        self.monthlyGranted = monthlyGranted
        self.purchased = purchased
        self.fetchedAt = fetchedAt
    }

    /// The monthly allowance as a window, sized from the API's grant or else the plan's.
    /// Nil when neither is known, so the UI shows dollars left without a bar.
    public func monthlyWindow(plan: Plan?, periodEnd: Date?) -> UsageWindow? {
        guard let grant = monthlyGranted ?? plan?.monthlyCredits, grant > 0 else { return nil }
        return UsageWindow(used: max(grant - monthlyRemaining, 0), cap: grant, resetsAt: periodEnd)
    }
}

/// One reading of `/alpha/billing/subscriptions`.
public struct Subscription: Hashable, Sendable {
    public let planID: String
    public let status: String
    public let periodEnd: Date?

    public init(planID: String, status: String, periodEnd: Date?) {
        self.planID = planID
        self.status = status
        self.periodEnd = periodEnd
    }

    public var plan: Plan { Plan.catalog[planID.lowercased()] ?? Plan(id: planID, name: planID, monthlyCredits: nil) }
}
