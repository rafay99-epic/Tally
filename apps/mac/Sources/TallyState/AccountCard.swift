import Foundation
import TallyModels
import TallyWire

/// One enabled account as the panel draws it: the engine's numbers and forecasts, plus what state
/// they are in. Nothing here is computed beyond reading the snapshot.
public struct AccountCard: Hashable, Sendable, Identifiable {
    /// Whether the numbers are current. Rows say this in words; values go secondary when not live.
    public enum Freshness: Hashable, Sendable {
        case live
        /// Never read yet.
        case firstRead
        /// The last read failed; the numbers are from `since`.
        case stale(FetchError, since: Date)
        /// The last read failed for lack of a network; the numbers are from `since`.
        case offline(since: Date)
        case revoked
        /// Failed with no earlier numbers to show.
        case failed(FetchError)
    }

    /// Whether the plan suits the account (engine `planFit`). `fits` is not shown.
    public enum PlanFit: Hashable, Sendable {
        case tight(capHits: Int)
        case roomy(peakWeekly: Double, cheaper: String?)
        case fits
    }

    public let id: UUID
    public let label: String
    public let plan: String?
    public let fiveHour: UsageWindow?
    public let weekly: UsageWindow?
    /// Monthly credits used of the grant; nil when the grant is unknown.
    public let monthly: UsageWindow?
    public let monthlyRemaining: Double?
    /// When the 5 hour and weekly windows cap at the current pace; nil when they won't first.
    public let fiveHourCapAt: Date?
    public let weeklyCapAt: Date?
    /// Percentage points the 5 hour window moved in the last hour.
    public let trend: Int?
    public let creditsRunOutAt: Date?
    public let renewsAt: Date?
    public let planFit: PlanFit?
    public let today: Double?
    public let period: Double?
    public let freshness: Freshness
    /// A read for this account is in flight.
    public let checking: Bool
    public let studioURL: URL?

    public var fiveHourAtCap: Bool { (fiveHour?.fraction ?? 0) >= 1 }
    public var weeklyAtCap: Bool { (weekly?.fraction ?? 0) >= 1 }
    /// The account will hit a cap before it resets, or already has.
    public var willCap: Bool { fiveHourAtCap || fiveHourCapAt != nil || weeklyAtCap || weeklyCapAt != nil }
    /// Monthly credits run out before the plan renews.
    public var creditsRunShort: Bool {
        guard let creditsRunOutAt else { return false }
        return renewsAt.map { creditsRunOutAt < $0 } ?? true
    }
    public var isLive: Bool { freshness == .live }
    public var isRevoked: Bool { freshness == .revoked }
}

extension AccountCard {
    init?(_ a: WireAccount) {
        guard let id = a.uuid else { return nil }
        let fetched = a.fetchedAt.map(date)
        let freshness: Freshness = switch a.state {
        case .unread: .firstRead
        case .ready, .disabled: .live
        case .stale(let problem):
            if let fetched { problem.kind == "offline" ? .offline(since: fetched) : .stale(FetchError(problem), since: fetched) }
            else { .failed(FetchError(problem)) }
        case .failed(let problem): problem.kind == "revoked" ? .revoked : .failed(FetchError(problem))
        }
        let capAt = { (pace: WirePace?) -> Date? in if case .capAt(let at)? = pace { date(at) } else { nil } }
        self.init(
            id: id,
            label: a.label,
            plan: a.plan?.name,
            fiveHour: a.fiveHour.map(UsageWindow.init),
            weekly: a.weekly.map(UsageWindow.init),
            monthly: a.monthly.map(UsageWindow.init),
            monthlyRemaining: a.monthlyRemaining,
            fiveHourCapAt: capAt(a.pace),
            weeklyCapAt: capAt(a.weeklyPace),
            trend: a.fiveHourTrend.map { Int($0) },
            creditsRunOutAt: a.monthlyRunsOutAt.map(date),
            renewsAt: a.plan?.renewsAt.map(date),
            planFit: a.planFit.map {
                switch $0 {
                case .tight(let hits): .tight(capHits: hits)
                case .roomy(let peak, let cheaper): .roomy(peakWeekly: peak, cheaper: cheaper)
                case .fits: .fits
                }
            },
            today: a.spend.today?.cost,
            period: a.spend.period?.cost,
            freshness: freshness,
            checking: a.checking,
            studioURL: a.studioUrl.flatMap(URL.init(string:))
        )
    }
}
