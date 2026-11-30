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

    /// The status item's label: the engine's choice for the label style, plus the connection.
    public var menuBarLabel: MenuBarLabel {
        let failure: String? = if case .failed(let message) = engine.connection { message } else { nil }
        return MenuBarLabel.make(snapshot: engine.snapshot, stoppedAt: engine.stoppedAt, restarting: engine.isRestarting,
                                 appName: appName, failure: failure)
    }

    /// The name the label's tooltip uses ("Tally" or "Tally Dev"). Set once by the app.
    public var appName = "Tally"

    // MARK: Panel

    /// Every enabled account, in the user's order, as the panel draws it.
    public var cards: [AccountCard] {
        accounts.filter(\.enabled).compactMap(AccountCard.init)
    }

    /// When every enabled account that has numbers failed its last read for lack of a network:
    /// the time of the newest numbers. The panel shows one "Offline" strip instead of per-row errors.
    public var offlineSince: Date? {
        let cards = cards.filter { $0.freshness != .revoked && $0.freshness != .firstRead }
        var newest: Date?
        for card in cards {
            guard case .offline(let since) = card.freshness else { return nil }
            newest = max(newest ?? since, since)
        }
        return newest
    }

    /// The engine isn't answering, so nothing on screen is current. Since when, if known.
    public var engineStoppedAt: Date? { engine.stoppedAt }

    // MARK: Settings

    public var labelStyle: MenuBarStyle {
        get { engine.snapshot.flatMap { MenuBarStyle(rawValue: $0.settings.labelStyle) } ?? .focused }
        set {
            struct Patch: Encodable, Sendable { let labelStyle: String }
            engine.send("settings.update", Patch(labelStyle: newValue.rawValue))
        }
    }

    public var alert: AlertChoice {
        get { engine.snapshot.map { AlertChoice(mode: $0.settings.alertMode, at: $0.settings.alertAt) } ?? .willCap }
        set {
            struct Patch: Encodable, Sendable { let alertMode: String; let alertAt: Int? }
            switch newValue {
            case .off: engine.send("settings.update", Patch(alertMode: "off", alertAt: nil))
            case .willCap: engine.send("settings.update", Patch(alertMode: "willCap", alertAt: nil))
            case .threshold(let at): engine.send("settings.update", Patch(alertMode: "threshold", alertAt: at))
            }
        }
    }

    public var alertRevoked: Bool {
        get { engine.snapshot?.settings.alertRevoked ?? false }
        set {
            struct Patch: Encodable, Sendable { let alertRevoked: Bool }
            engine.send("settings.update", Patch(alertRevoked: newValue))
        }
    }
}

/// What the menu bar label shows (engine `labelStyle`).
public enum MenuBarStyle: String, CaseIterable, Identifiable, Sendable {
    /// The menu bar account's 5 hour ring and percent.
    case focused
    /// The same ring without text.
    case ring
    /// Whichever account caps soonest; with none capping, the highest 5 hour use.
    case nextCap
    /// The menu bar account's weekly ring and percent.
    case weekly

    public var id: Self { self }
    /// Next cap picks its own account, so the Account picker hides for it.
    public var usesAccount: Bool { self != .nextCap }
}

/// When the 5 hour alert fires: never, when the forecast says it caps before reset, or at a percent.
public enum AlertChoice: Hashable, Sendable {
    case off
    case willCap
    case threshold(Int)

    /// The percents the engine accepts for `threshold`.
    public static let thresholds = [50, 75, 80, 90, 95]

    init(mode: String, at: Int) {
        switch mode {
        case "off": self = .off
        case "threshold": self = .threshold(at)
        default: self = .willCap
        }
    }

    public var isOn: Bool { self != .off }
}
