import Foundation
import TallyModels

/// The latest usage reading for one account.
public enum AccountStatus: Hashable, Sendable {
    case ready(Usage)
    /// The last good reading, kept on screen beside the error that stopped the next one.
    case stale(Usage, FetchError)
    case failed(FetchError)

    public var usage: Usage? {
        switch self {
        case .ready(let usage), .stale(let usage, _): usage
        case .failed: nil
        }
    }

    public var error: FetchError? {
        switch self {
        case .ready: nil
        case .stale(_, let error), .failed(let error): error
        }
    }
}

/// What the subscriptions endpoint said about an account. Absent until it answers once.
public enum PlanInfo: Hashable, Sendable {
    case subscribed(Subscription)
    case free

    public var plan: Plan {
        switch self {
        case .subscribed(let subscription): subscription.plan
        case .free: .free
        }
    }

    public var periodEnd: Date? {
        if case .subscribed(let subscription) = self { subscription.periodEnd } else { nil }
    }
}

/// What the status item shows for the focused account.
public enum MenuBarSummary: Hashable, Sendable {
    /// No account, or no reading yet.
    case idle
    /// The focused account's key was rejected.
    case revoked
    case fiveHour(UsageWindow)
}

/// An account's spend from `/alpha/usage/summary`: the billing period and today. Either can be
/// missing when its request failed.
public struct AccountSpend: Hashable, Sendable {
    public var period: Spend?
    public var today: Spend?

    /// Keeps the previous period total when this reading's request failed. Today's is never carried
    /// over: after midnight it would be yesterday's.
    func merged(over previous: AccountSpend?) -> AccountSpend {
        AccountSpend(period: period ?? previous?.period, today: today)
    }
}
