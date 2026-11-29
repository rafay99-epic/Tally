import Foundation
import Observation
import TallyWidgetModel
import TallyWire
import WidgetKit

/// Keeps `widget.json` in the app group container in step with the engine snapshot, and asks
/// WidgetKit to reload only when what the widgets draw changed (or every 30 minutes, so a missing
/// heartbeat can tell the widgets Tally isn't running). Values are the engine's; this only picks
/// and copies them.
@MainActor
public final class WidgetWriter {
    private let engine: EngineStore
    private let url: URL?
    private let reload: @MainActor () -> Void
    private var last: WidgetData?
    private var lastWrite = Date.distantPast
    private var failed = false

    static let heartbeat: TimeInterval = 30 * 60

    /// `group` is the app group id; nil (as under `swift run`) turns the writer off.
    public init(engine: EngineStore, group: String?, reload: @escaping @MainActor () -> Void = { WidgetCenter.shared.reloadAllTimelines() }) {
        self.engine = engine
        self.url = WidgetData.url(group: group)
        self.reload = reload
        if url == nil { engine.log.info("widgets", "no app group, widget data off") }
    }

    /// Writes now and again on every snapshot or connection change, for the app's lifetime.
    public func start() {
        guard url != nil else { return }
        update()
        track()
    }

    /// Tally is quitting: the widgets switch to "Tally isn't running" right away.
    public func stop() {
        guard var data = last else { return }
        data.status = .notRunning
        data.writtenAt = Date()
        write(data)
    }

    private func track() {
        withObservationTracking {
            _ = engine.snapshot
            _ = engine.connection
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.update()
                self?.track()
            }
        }
    }

    private func update(now: Date = Date()) {
        let data = Self.make(engine.snapshot, connection: engine.connection, now: now)
        guard data.content != last?.content || now.timeIntervalSince(lastWrite) >= Self.heartbeat else { return }
        write(data)
    }

    private func write(_ data: WidgetData) {
        guard let url else { return }
        do {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.encoded().write(to: url, options: .atomic)
            last = data
            lastWrite = data.writtenAt
            if failed {
                failed = false
                engine.log.info("widgets", "widget data written again")
            }
            reload()
        } catch {
            // Logged once per run of failures, so a read-only container can't flood the log.
            if !failed { engine.log.warn("widgets", "widget data write failed", ["path": url.path, "error": "\(error)"]) }
            failed = true
        }
    }

    // MARK: Selection

    /// What the widgets show for this snapshot. Disabled accounts are left out.
    public nonisolated static func make(_ snapshot: Snapshot?, connection: EngineStore.Connection, now: Date) -> WidgetData {
        guard let snapshot else {
            if case .failed = connection { return WidgetData(writtenAt: now, status: .notRunning) }
            return WidgetData(writtenAt: now, status: .checking)
        }
        let accounts = snapshot.accounts.filter(\.enabled).map(account)
        let status: WidgetData.Status = accounts.isEmpty ? .noAccounts : .live
        return WidgetData(
            writtenAt: now, status: status, stale: connection != .connected,
            lastData: snapshot.lastRefresh.map(date), accounts: accounts,
            focused: snapshot.focused, nextCap: nextCap(accounts), today: snapshot.today?.cost
        )
    }

    nonisolated static func account(_ a: WireAccount) -> WidgetData.Account {
        let state: WidgetData.State = switch a.state {
        case .unread: .checking
        case .ready, .disabled: .ready
        case .stale: .stale
        case .failed(let p): p.kind == "revoked" ? .revoked : .failing
        }
        func window(_ w: WireWindow?, _ pace: WirePace?) -> WidgetData.Window? {
            guard let w else { return nil }
            let capAt: Date? = if case .capAt(let at)? = pace { date(at) } else { nil }
            return .init(percent: Int(w.percent.rounded()), fraction: w.fraction, resetsAt: w.resetsAt.map(date), capAt: capAt)
        }
        let monthly = a.monthlyRemaining.map { remaining in
            WidgetData.Monthly(used: a.monthly?.used ?? 0, remaining: remaining, fraction: a.monthly?.fraction,
                               runsOutAt: a.monthlyRunsOutAt.map(date), renewsAt: a.plan?.renewsAt.map(date))
        }
        let readable = state == .ready || state == .stale
        return WidgetData.Account(
            id: a.id, name: a.label, state: state,
            fiveHour: readable ? window(a.fiveHour, a.pace) : nil,
            weekly: readable ? window(a.weekly, a.weeklyPace) : nil,
            monthly: readable ? monthly : nil,
            today: a.spend.today?.cost, period: a.spend.period?.cost,
            fetchedAt: a.fetchedAt.map(date)
        )
    }

    /// The engine's "Next cap" rule (`menuBar` in packages/core): the live account at its cap or
    /// capping soonest; when none will cap, the highest 5 hour use.
    nonisolated static func nextCap(_ accounts: [WidgetData.Account]) -> String? {
        let live = accounts.filter { $0.state != .revoked && $0.fiveHour != nil }
        func capAt(_ a: WidgetData.Account) -> Double {
            guard let w = a.fiveHour else { return .infinity }
            return w.atCap ? -1 : w.capAt?.timeIntervalSince1970 ?? .infinity
        }
        if let soonest = live.min(by: { capAt($0) < capAt($1) }), capAt(soonest) != .infinity { return soonest.id }
        return live.max(by: { ($0.fiveHour?.fraction ?? 0) < ($1.fiveHour?.fraction ?? 0) })?.id
    }
}
