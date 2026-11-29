import Foundation
import Observation
import TallyModels
import TallyWire

/// Usage readings for every account, as the views read them. All of it comes from the engine's
/// snapshot; the refresh policy (interval, revoked keys, stale readings, 6 hour plan checks) lives
/// in the engine now. Methods forward to engine calls.
@MainActor @Observable
public final class UsageStore {
    public static let refreshChoices = [2, 5, 15]

    public let engine: EngineStore

    public init(engine: EngineStore) {
        self.engine = engine
    }

    private var accounts: [WireAccount] { engine.snapshot?.accounts ?? [] }

    private func account(_ id: UUID) -> WireAccount? {
        accounts.first { $0.id == id.uuidString || UUID(uuidString: $0.id) == id }
    }

    private func byID<T>(_ value: (WireAccount) -> T?) -> [UUID: T] {
        var out: [UUID: T] = [:]
        for a in accounts { if let id = a.uuid, let v = value(a) { out[id] = v } }
        return out
    }

    public var statuses: [UUID: AccountStatus] { byID(\.status) }
    public var plans: [UUID: PlanInfo] { byID(\.planInfo) }
    public var spend: [UUID: AccountSpend] { byID(\.accountSpend) }

    /// When the last full refresh started.
    public var lastRefresh: Date? { engine.snapshot?.lastRefresh.map(date) }
    public var isRefreshing: Bool { engine.snapshot?.refreshing ?? false }

    public var refreshMinutes: Int {
        get { engine.snapshot?.settings.refreshMinutes ?? 5 }
        set {
            struct Patch: Encodable, Sendable { let refreshMinutes: Int }
            engine.send("settings.update", Patch(refreshMinutes: newValue))
        }
    }

    // MARK: Engine calls

    /// The Mac is awake: the engine polls on its schedule. Called at launch and after wake.
    public func start() {
        struct Power: Encodable, Sendable { let awake: Bool }
        engine.send("power.set", Power(awake: true))
    }

    /// The Mac is going to sleep: no polling until `start()`.
    public func stop() {
        struct Power: Encodable, Sendable { let awake: Bool }
        engine.send("power.set", Power(awake: false))
    }

    public func refresh() async {
        try? await engine.call("refresh")
    }

    /// When the panel opens: re-reads data older than a minute, or accounts never read.
    public func refreshIfStale() async {
        struct Stale: Encodable, Sendable { let ifOlderThanMs: Int }
        try? await engine.call("refresh", Stale(ifOlderThanMs: 60_000))
    }

    /// Reads one account now, revoked or not ("Check Now").
    public func recheck(_ id: UUID) async {
        struct One: Encodable, Sendable { let id: String }
        try? await engine.call("refresh", One(id: account(id)?.id ?? id.uuidString))
    }

    public func setEnabled(_ id: UUID, _ isEnabled: Bool) async {
        struct Patch: Encodable, Sendable { let id: String; let enabled: Bool }
        try? await engine.call("accounts.update", Patch(id: account(id)?.id ?? id.uuidString, enabled: isEnabled))
    }

    // MARK: Derived (computed by the engine)

    public func monthly(for id: UUID) -> UsageWindow? {
        account(id)?.monthly.map(UsageWindow.init)
    }

    public func pace(for id: UUID, at time: Date) -> Pace? {
        account(id)?.pace.map { Pace($0, now: time) }
    }

    /// 5 hour usage over the last day, 0...1.
    public func sparkline(for id: UUID) -> [Double] {
        account(id)?.spark ?? []
    }

    public var roomiestAccountID: UUID? {
        engine.snapshot?.roomiest.flatMap(UUID.init(uuidString:))
    }

    public var todaySpend: (cost: Double, counted: Int, of: Int)? {
        engine.snapshot?.today.map { ($0.cost, $0.counted, $0.of) }
    }

    public func studioURL(for id: UUID) -> URL? {
        account(id)?.studioUrl.flatMap(URL.init(string:))
    }

    /// The focused account's 5 hour reading, for the panel header.
    public var menuBarSummary: MenuBarSummary {
        guard let snapshot = engine.snapshot, let id = snapshot.focused,
              let focused = snapshot.accounts.first(where: { $0.id == id }) else { return .idle }
        if case .failed(let problem) = focused.state, problem.kind == "revoked" { return .revoked }
        return focused.fiveHour.map { .fiveHour(UsageWindow($0)) } ?? .idle
    }

    /// The status item's label for the chosen style.
    public var menuBarLabel: MenuBarLabel {
        switch engine.snapshot?.menuBar {
        case .window(_, let window, let metric, let showText, let forecast)?:
            .window(UsageWindow(window), weekly: metric == "weekly", showText: showText, forecast: .init(rawValue: forecast) ?? .calm)
        case .revoked?: .revoked
        case .idle?, nil: .idle
        }
    }
}
