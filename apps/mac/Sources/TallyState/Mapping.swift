import Foundation
import TallyModels
import TallyWire

// Wire values (engine snapshot) as the model types the views already use.

extension FetchError {
    init(_ problem: WireProblem) {
        switch problem.kind {
        case "revoked": self = .revoked
        case "secretStore": self = .keychain
        case "offline": self = .offline
        case "server": self = .server(problem.status ?? 0)
        default: self = .unreadable
        }
    }
}

extension UsageWindow {
    init(_ w: WireWindow) {
        self.init(used: w.used, cap: w.cap, resetsAt: w.resetsAt.map(date))
    }
}

extension Spend {
    init(_ s: WireSpend) {
        self.init(cost: s.cost, tokensIn: Int(s.tokensIn), tokensOut: Int(s.tokensOut), requests: Int(s.requests))
    }
}

extension WireAccount {
    /// The account's last reading, or nil before the first one.
    var usage: Usage? {
        guard let fetchedAt, let monthlyRemaining else { return nil }
        return Usage(
            fiveHour: fiveHour.map(UsageWindow.init),
            weekly: weekly.map(UsageWindow.init),
            monthlyRemaining: monthlyRemaining,
            monthlyGranted: monthly?.cap,
            fetchedAt: date(fetchedAt)
        )
    }

    var status: AccountStatus? {
        let usage = usage
        switch state {
        case .unread: return nil
        case .ready, .disabled: return usage.map(AccountStatus.ready)
        case .stale(let problem): return usage.map { .stale($0, FetchError(problem)) } ?? .failed(FetchError(problem))
        case .failed(let problem): return .failed(FetchError(problem))
        }
    }

    var planInfo: PlanInfo? {
        guard let plan else { return nil }
        return plan.free ? .free : .subscribed(Subscription(planID: plan.id, periodEnd: plan.renewsAt.map(date)))
    }

    var accountSpend: AccountSpend {
        AccountSpend(period: spend.period.map(Spend.init), today: spend.today.map(Spend.init))
    }

    var uuid: UUID? { UUID(uuidString: id) }

    var account: Account? {
        uuid.map { Account(id: $0, label: label, isEnabled: enabled, keyHint: keyHint, keyFingerprint: "") }
    }
}

extension Pace {
    init(_ pace: WirePace, now: Date) {
        switch pace {
        case .capAt(let at): self = .capIn(max(date(at).timeIntervalSince(now), 0))
        case .resetsFirst: self = .resetsFirst
        case .idle: self = .idle
        }
    }
}
