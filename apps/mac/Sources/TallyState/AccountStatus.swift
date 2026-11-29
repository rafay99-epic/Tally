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

/// What the status item draws, already chosen by the engine for the label style: the focused
/// account's 5 hour ring, the same ring without text, the account that caps next, or the weekly
/// window. `forecast` adds a glyph: an hourglass when the window will cap, a bolt when it has.
public enum MenuBarLabel: Hashable, Sendable {
    public enum Forecast: String, Hashable, Sendable { case calm, willCap, atCap }

    case idle
    case revoked
    case window(UsageWindow, weekly: Bool, showText: Bool, forecast: Forecast)
}

/// An account's spend from `/alpha/usage/summary`: the billing period and today. Either is nil
/// when its request failed on the latest refresh; an old total is never shown as current.
public struct AccountSpend: Hashable, Sendable {
    public var period: Spend?
    public var today: Spend?
}
