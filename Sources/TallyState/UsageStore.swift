import Foundation
import Observation
import TallyModels
import TallyServices

/// Usage readings for every account and the policy that keeps them fresh.
///
/// - One loop refreshes all enabled accounts every `refreshMinutes`, concurrently.
/// - A revoked key is skipped until its key is replaced or re-checked.
/// - Offline, server and Keychain errors keep the last good reading on screen as `.stale`.
/// - Subscriptions are re-read every 6 hours, not every tick.
/// - Disabled accounts are never fetched.
/// - Each good reading's 5 hour window is kept for a day, for sparklines and pace.
@MainActor @Observable
public final class UsageStore {
    public static let refreshChoices = [2, 5, 15]
    static let subscriptionTTL: TimeInterval = 6 * 3600
    static let staleAfter: TimeInterval = 60
    static let historySpan: TimeInterval = 24 * 3600

    public private(set) var statuses: [UUID: AccountStatus] = [:]
    public private(set) var plans: [UUID: PlanInfo] = [:]
    public private(set) var spend: [UUID: AccountSpend] = [:]
    /// Studio handle per account, for its usage page link.
    public private(set) var handles: [UUID: String] = [:]
    /// The last day of 5 hour readings per account, oldest first.
    public private(set) var history: [UUID: [UsageSample]] = [:]
    /// When the last full refresh started. Single-account re-checks leave it alone.
    public private(set) var lastRefresh: Date?
    public private(set) var inFlight: Set<UUID> = []

    public var refreshMinutes: Int {
        didSet {
            prefs.refreshMinutes = refreshMinutes
            if loop != nil { start() }
        }
    }

    public var isRefreshing: Bool { !inFlight.isEmpty }

    private let accounts: AccountStore
    private let fetcher: any UsageFetching
    private let keys: any KeyStoring
    private let prefs: PreferencesStore
    private let historyStore: (any HistoryStoring)?
    private let now: @Sendable () -> Date
    @ObservationIgnored private var planCheckedAt: [UUID: Date] = [:]
    @ObservationIgnored private var loop: Task<Void, Never>?
    /// The latest history write. Each write waits for the one before it, so an older snapshot
    /// can never land after a newer one.
    @ObservationIgnored private var lastSave: Task<Void, Never>?
    /// Bumped when an account's readings are reset. A fetch that started before the reset still
    /// holds the old key's results, and they must not be applied.
    @ObservationIgnored private var generation: [UUID: Int] = [:]

    public init(
        accounts: AccountStore,
        fetcher: any UsageFetching,
        keys: any KeyStoring,
        prefs: PreferencesStore,
        history: (any HistoryStoring)? = nil,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.accounts = accounts
        self.fetcher = fetcher
        self.keys = keys
        self.prefs = prefs
        self.historyStore = history
        self.now = now
        // Saved readings older than a day are dropped on load too, not only on the next good read.
        let cutoff = now().addingTimeInterval(-Self.historySpan)
        self.history = (history?.load() ?? [:]).mapValues { $0.filter { $0.at >= cutoff } }.filter { !$0.value.isEmpty }
        refreshMinutes = Self.refreshChoices.contains(prefs.refreshMinutes) ? prefs.refreshMinutes : 5
    }

    // MARK: Loop

    /// Starts (or restarts) the refresh loop, refreshing immediately. Restarting only resets the
    /// timer: a refresh already running finishes, because it runs outside the loop's task.
    public func start() {
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let minutes = self?.kick() else { return }
                try? await Task.sleep(for: .seconds(minutes * 60))
            }
        }
    }

    /// Stops the loop, for example while the Mac sleeps.
    public func stop() {
        loop?.cancel()
        loop = nil
    }

    private func kick() -> Int {
        Task { await refresh() }
        return refreshMinutes
    }

    // MARK: Refresh

    /// Refreshes every enabled account whose key is not known to be revoked.
    public func refresh() async {
        await fetch(accounts.enabled.map(\.id).filter { statuses[$0]?.error != .revoked }, full: true)
    }

    /// Refreshes when the panel opens: data older than a minute, or an enabled account never read.
    public func refreshIfStale() async {
        let neverRead = accounts.enabled.contains { statuses[$0.id] == nil }
        guard neverRead || lastRefresh.map({ now().timeIntervalSince($0) > Self.staleAfter }) ?? true else { return }
        await refresh()
    }

    /// Reads one enabled account now, revoked or not. Use on "Re-check".
    public func recheck(_ id: UUID) async {
        guard accounts.enabled.contains(where: { $0.id == id }) else { return }
        planCheckedAt[id] = nil
        await fetch([id], full: false)
    }

    /// Turns an account on or off; turning it on reads it straight away.
    public func setEnabled(_ id: UUID, _ isEnabled: Bool) async {
        accounts.setEnabled(id, isEnabled)
        if isEnabled { await recheck(id) }
    }

    /// Validates a key that is not saved yet. Usage must load; the plan is best effort.
    public func probe(key: String) async throws(FetchError) -> (Usage, PlanInfo?) {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let usage = try await fetcher.usage(key: key)
        // Not `try?`: it would flatten `Subscription??` and turn a failed lookup into "free".
        let plan: PlanInfo?
        do { plan = try await fetcher.subscription(key: key).map(PlanInfo.subscribed) ?? .free } catch { plan = nil }
        return (usage, plan)
    }

    /// Records a reading taken by `probe` so a new account shows numbers without a second request.
    /// The plan is not marked as checked, so the next refresh also reads the Studio handle and spend.
    public func seed(_ id: UUID, usage: Usage, plan: PlanInfo?) {
        statuses[id] = .ready(usage)
        if let plan { plans[id] = plan }
        record(usage, for: id)
        saveHistory()
    }

    private struct Reading: Sendable {
        let id: UUID
        let usage: Result<Usage, FetchError>
        /// Nil when the plan was not due. `.success(nil)` means free tier.
        let plan: Result<Subscription?, FetchError>?
        var spend = AccountSpend(period: nil, today: nil)
        /// Read alongside the plan; nil when not due or when the lookup failed.
        var handle: String?
    }

    private func fetch(_ ids: [UUID], full: Bool) async {
        let ids = ids.filter { !inFlight.contains($0) }
        guard !ids.isEmpty else { return }
        let started = now()
        // Only a refresh that sends requests counts as "Updated".
        if full { lastRefresh = started }
        inFlight.formUnion(ids)
        let startedGeneration = generation
        let jobs = ids.map { id in
            (id: id, wantsPlan: planCheckedAt[id].map { started.timeIntervalSince($0) > Self.subscriptionTTL } ?? true)
        }

        let fetcher = fetcher
        let keys = keys
        let today = Calendar.current.startOfDay(for: started)
        let readings = await withTaskGroup(of: Reading.self) { group in
            for job in jobs {
                group.addTask { await Self.read(job.id, wantsPlan: job.wantsPlan, today: today, keys: keys, fetcher: fetcher) }
            }
            var all: [Reading] = []
            for await reading in group { all.append(reading) }
            return all
        }

        let known = Set(accounts.accounts.map(\.id))
        let historyBefore = history
        for reading in readings
        where known.contains(reading.id) && generation[reading.id] == startedGeneration[reading.id] {
            apply(reading, at: started)
        }
        inFlight.subtract(ids)
        statuses = statuses.filter { known.contains($0.key) }
        plans = plans.filter { known.contains($0.key) }
        spend = spend.filter { known.contains($0.key) }
        handles = handles.filter { known.contains($0.key) }
        history = history.filter { known.contains($0.key) }
        if history != historyBefore { saveHistory() }
    }

    /// Adds a 5 hour reading to the account's history and drops readings older than a day.
    private func record(_ usage: Usage, for id: UUID) {
        guard let window = usage.fiveHour else { return }
        var samples = history[id, default: []]
        samples.append(UsageSample(at: usage.fetchedAt, used: window.used, cap: window.cap, resetsAt: window.resetsAt))
        let cutoff = now().addingTimeInterval(-Self.historySpan)
        samples.removeAll { $0.at < cutoff }
        history[id] = samples
    }

    private func saveHistory() {
        guard let historyStore else { return }
        let snapshot = history
        let previous = lastSave
        lastSave = Task.detached(priority: .utility) {
            await previous?.value
            historyStore.save(snapshot)
        }
    }

    private func apply(_ reading: Reading, at time: Date) {
        switch reading.usage {
        case .success(let usage):
            statuses[reading.id] = .ready(usage)
            record(usage, for: reading.id)
            spend[reading.id] = reading.spend
        case .failure(let error):
            // A revoked key's old numbers would mislead; anything else keeps them.
            let previous = error == .revoked ? nil : statuses[reading.id]?.usage
            statuses[reading.id] = previous.map { .stale($0, error) } ?? .failed(error)
        }
        if case .success(let subscription)? = reading.plan {
            plans[reading.id] = subscription.map(PlanInfo.subscribed) ?? .free
            planCheckedAt[reading.id] = time
        }
        if let handle = reading.handle { handles[reading.id] = handle }
    }

    /// One account's Keychain read and requests, off the main actor so a Keychain prompt never
    /// blocks the UI. No saved key reads as revoked; a refused Keychain read does not.
    private nonisolated static func read(
        _ id: UUID, wantsPlan: Bool, today: Date, keys: any KeyStoring, fetcher: any UsageFetching
    ) async -> Reading {
        let key: String
        do {
            guard let saved = try keys.key(for: id) else { return Reading(id: id, usage: .failure(.revoked), plan: nil) }
            key = saved
        } catch {
            return Reading(id: id, usage: .failure(.keychain), plan: nil)
        }
        let usage: Result<Usage, FetchError>
        do { usage = .success(try await fetcher.usage(key: key)) } catch { usage = .failure(error) }
        // Everything else is best effort, and skipped when usage failed: the same error would come back.
        guard case .success = usage else { return Reading(id: id, usage: usage, plan: nil) }
        var spend = AccountSpend(period: nil, today: nil)
        do { spend.period = try await fetcher.spend(key: key, since: nil) } catch {}
        do { spend.today = try await fetcher.spend(key: key, since: today) } catch {}
        guard wantsPlan else { return Reading(id: id, usage: usage, plan: nil, spend: spend) }
        let plan: Result<Subscription?, FetchError>
        do { plan = .success(try await fetcher.subscription(key: key)) } catch { plan = .failure(error) }
        var handle: String?
        do { handle = try await fetcher.handle(key: key) } catch {}
        return Reading(id: id, usage: usage, plan: plan, spend: spend, handle: handle)
    }

    // MARK: Derived

    /// Monthly credits as a window, sized from the API's grant or the account's plan.
    public func monthly(for id: UUID) -> UsageWindow? {
        statuses[id]?.usage?.monthlyWindow(plan: plans[id]?.plan, periodEnd: plans[id]?.periodEnd)
    }

    /// Where the account's 5 hour window is heading, from the last hour of readings.
    public func pace(for id: UUID, at time: Date) -> Pace? {
        Pace.estimate(from: history[id] ?? [], now: time)
    }

    /// 5 hour usage over the last day, 0...1, for the account's sparkline.
    public func sparkline(for id: UUID) -> [Double] {
        (history[id] ?? []).map(\.fraction)
    }

    /// With two or more enabled accounts reading fine, the one with the most 5 hour room left
    /// (ties go to the one with more weekly room). The account to switch to next.
    public var roomiestAccountID: UUID? {
        let candidates = accounts.enabled.compactMap { account -> (UUID, Double, Double)? in
            guard case .ready(let usage)? = statuses[account.id], let fiveHour = usage.fiveHour else { return nil }
            return (account.id, 1 - fiveHour.fraction, 1 - (usage.weekly?.fraction ?? 0))
        }
        guard candidates.count > 1 else { return nil }
        return candidates.max { ($0.1, $0.2) < ($1.1, $1.2) }?.0
    }

    /// Spent today across enabled accounts, with how many of them reported it, so a failed
    /// request shows as a partial total instead of silently passing for all accounts.
    /// Nil until at least one account reports it.
    public var todaySpend: (cost: Double, counted: Int, of: Int)? {
        let costs = accounts.enabled.compactMap { spend[$0.id]?.today?.cost }
        return costs.isEmpty ? nil : (costs.reduce(0, +), costs.count, accounts.enabled.count)
    }

    /// Forgets everything read for an account: after its key is replaced, the old key's readings,
    /// spend, Studio handle and history belong to a different account.
    public func resetReadings(for id: UUID) {
        generation[id, default: 0] += 1
        statuses[id] = nil
        plans[id] = nil
        spend[id] = nil
        handles[id] = nil
        history[id] = nil
        planCheckedAt[id] = nil
        saveHistory()
    }

    /// The account's usage page in Command Code Studio, once its handle is known.
    public func studioURL(for id: UUID) -> URL? {
        handles[id].flatMap { URL(string: "https://commandcode.ai")?.appending(path: $0).appending(path: "settings/usage") }
    }

    /// What the status item shows: the focused account's 5 hour window.
    public var menuBarSummary: MenuBarSummary {
        guard let account = accounts.focused, let status = statuses[account.id] else { return .idle }
        if status.error == .revoked { return .revoked }
        return status.usage?.fiveHour.map(MenuBarSummary.fiveHour) ?? .idle
    }
}
