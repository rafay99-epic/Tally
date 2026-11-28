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
public struct MenuBarSummary: Hashable, Sendable {
    /// 5 hour window used, 0...1. Nil draws the plain symbol.
    public let fraction: Double?
    public let text: String

    public static let empty = MenuBarSummary(fraction: nil, text: "")
}
