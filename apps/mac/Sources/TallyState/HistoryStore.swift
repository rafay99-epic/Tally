import Foundation
import Observation
import TallyWire

/// One calendar day in the History window, local time.
public struct HistoryDay: Identifiable, Hashable, Sendable {
    /// Local midnight.
    public let date: Date
    /// `YYYY-MM-DD`, the engine's `DailyRollup.day`.
    public let key: String
    public var id: String { key }
}

/// An account's numbers for one day, from the engine's daily rollup. Fractions are 0...1.
public struct DayUsage: Hashable, Sendable {
    public let cost: Double
    public let peakFive: Double
    public let peakWeek: Double
    public let capHits: Int

    public init(cost: Double, peakFive: Double, peakWeek: Double, capHits: Int) {
        self.cost = cost
        self.peakFive = peakFive
        self.peakWeek = peakWeek
        self.capHits = capHits
    }
}

/// The engine's plan fit verdict for an account (`AccountView.planFit`), as History words it.
public enum HistoryPlanFit: Hashable, Sendable {
    case tight(capHits: Int)
    case roomy(peakWeekly: Double, cheaper: String?)
    case fits(peakWeekly: Double)
}

/// An account as History shows it. Every value is the engine's; nothing here is computed.
public struct HistoryAccount: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let label: String
    public let isRevoked: Bool
    public let planFit: HistoryPlanFit?
    /// When the weekly window resets next; History draws reset lines on that weekday.
    public let weeklyResetsAt: Date?
    /// The 5 hour forecast's cap time, when the engine says the window will cap.
    public let capAt: Date?
    /// The 5 hour window is at its cap right now.
    public let atCap: Bool
    /// When the plan renews; the billing period started one month before.
    public let renewsAt: Date?
    public let isStale: Bool
}

/// The History window's data: daily rollups from `history.days` for one account or all of them,
/// plus the engine's exports. Reloads when the scope or span changes, and when a refresh lands.
@MainActor @Observable
public final class HistoryStore {
    public enum Span: Int, CaseIterable, Identifiable, Sendable {
        case week = 7, month = 30, quarter = 90
        public var id: Int { rawValue }
        public var title: String { "\(rawValue) days" }
    }

    public enum ExportFormat: String, Sendable {
        case daily, turns, summary
    }

    /// The account in view, or nil for all accounts.
    public var scope: UUID? {
        didSet { if scope != oldValue { reload() } }
    }

    public var span: Span = .month {
        didSet { if span != oldValue { reload() } }
    }

    /// Rollups by account (wire id), then by day key. Empty until the first load answers.
    public internal(set) var usage: [String: [String: DayUsage]] = [:]
    /// The scope and span `usage` belongs to, so a reload in flight never mixes two spans.
    public internal(set) var loaded: (scope: UUID?, span: Span)?
    public private(set) var isLoading = false
    /// Why the last load failed. The previous rows stay on screen.
    public private(set) var failure: String?

    public let engine: EngineStore
    @ObservationIgnored private var task: Task<Void, Never>?

    public init(engine: EngineStore) {
        self.engine = engine
    }

    // MARK: Accounts

    private var wire: [WireAccount] { engine.snapshot?.accounts ?? [] }

    /// Every account, disabled and revoked included: their history stays visible.
    public var accounts: [HistoryAccount] {
        wire.compactMap { a in
            guard let id = a.uuid else { return nil }
            let revoked: Bool
            let stale: Bool
            switch a.state {
            case .failed(let p): revoked = p.kind == "revoked"; stale = false
            case .stale: revoked = false; stale = true
            default: revoked = false; stale = false
            }
            let capAt: Date? = if case .capAt(let at)? = a.pace { date(at) } else { nil }
            return HistoryAccount(
                id: id, label: a.label, isRevoked: revoked, planFit: a.planFit.map(HistoryPlanFit.init),
                weeklyResetsAt: a.weekly?.resetsAt.map(date), capAt: capAt,
                atCap: (a.fiveHour?.fraction ?? 0) >= 1, renewsAt: a.plan?.renewsAt.map(date), isStale: stale
            )
        }
    }

    /// The accounts the current scope covers.
    public var scoped: [HistoryAccount] {
        guard let scope else { return accounts }
        return accounts.filter { $0.id == scope }
    }

    private func wireID(_ id: UUID) -> String {
        wire.first { $0.uuid == id }?.id ?? id.uuidString
    }

    /// One account's rollups for the loaded span, by day key.
    public func days(of account: UUID) -> [String: DayUsage] {
        usage[wireID(account)] ?? [:]
    }

    /// When the engine last refreshed, for the stale age.
    public var lastRefresh: Date? { engine.snapshot?.lastRefresh.map(date) }

    /// The engine dropped, or an account in scope is showing an old reading.
    public var isStale: Bool {
        engine.connection != .connected || scoped.contains(where: \.isStale)
    }

    // MARK: Days

    /// The span's days, oldest first, ending today. Days without a rollup are days with no data.
    public func calendar(now: Date = Date(), calendar: Calendar = .current) -> [HistoryDay] {
        Self.days(span.rawValue, endingAt: now, calendar: calendar)
    }

    /// `count` local days ending on `now`'s day, oldest first. Matches the engine's `spanStart`.
    public nonisolated static func days(_ count: Int, endingAt now: Date, calendar: Calendar = .current) -> [HistoryDay] {
        let today = calendar.startOfDay(for: now)
        return (0..<count).reversed().compactMap { back in
            guard let date = calendar.date(byAdding: .day, value: -back, to: today) else { return nil }
            let c = calendar.dateComponents([.year, .month, .day], from: date)
            let key = String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
            return HistoryDay(date: date, key: key)
        }
    }

    /// Groups the engine's rows by account and day.
    public nonisolated static func group(_ rows: [WireDay]) -> [String: [String: DayUsage]] {
        var out: [String: [String: DayUsage]] = [:]
        for r in rows {
            out[r.account, default: [:]][r.day] = DayUsage(cost: r.cost, peakFive: r.peakFive, peakWeek: r.peakWeek, capHits: r.capHits)
        }
        return out
    }

    // MARK: Engine calls

    /// Starts a load for the current scope and span, replacing one in flight.
    public func reload() {
        task?.cancel()
        task = Task { [weak self] in await self?.load() }
    }

    private func load() async {
        let scope = scope, span = span
        struct Query: Encodable, Sendable { let id: String?; let days: Int }
        isLoading = true
        defer { isLoading = false }
        do {
            let rows: [WireDay] = try await engine.call("history.days", Query(id: scope.map(wireID), days: span.rawValue))
            guard !Task.isCancelled else { return }
            usage = Self.group(rows)
            loaded = (scope, span)
            failure = nil
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            failure = "\(error)"
            engine.log.warn("history", "history load failed", ["days": span.rawValue, "scoped": scope != nil, "error": "\(error)"])
        }
    }

    /// The engine's export as text: daily CSV, cmd turns CSV, or the plain summary. Nil on failure,
    /// which is logged.
    public func export(_ format: ExportFormat) async -> String? {
        struct Query: Encodable, Sendable { let format: String; let days: Int }
        do {
            return try await engine.call("export", Query(format: format.rawValue, days: span.rawValue), as: String.self)
        } catch {
            engine.log.warn("history", "export failed", ["format": format.rawValue, "days": span.rawValue, "error": "\(error)"])
            return nil
        }
    }

    /// The save panel couldn't write an export.
    public func noteSaveFailed(_ error: any Error) {
        engine.log.warn("history", "export save failed", ["error": "\(error)"])
    }
}

extension HistoryPlanFit {
    init(_ fit: WirePlanFit) {
        switch fit {
        case .tight(let capHits): self = .tight(capHits: capHits)
        case .roomy(let peakWeekly, let cheaper): self = .roomy(peakWeekly: peakWeekly, cheaper: cheaper)
        case .fits(let peakWeekly): self = .fits(peakWeekly: peakWeekly)
        }
    }
}
