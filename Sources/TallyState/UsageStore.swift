import Foundation
import Observation
import TallyModels
import TallyServices

/// Usage readings for every account and the policy that keeps them fresh.
///
/// - One loop refreshes all enabled accounts every `refreshMinutes`, concurrently.
/// - A revoked key is skipped until its key is replaced or re-checked.
/// - Offline and server errors keep the last good reading on screen as `.stale`.
/// - Subscriptions are re-read every 6 hours, not every tick.
@MainActor @Observable
public final class UsageStore {
    public static let refreshChoices = [2, 5, 15]
    static let subscriptionTTL: TimeInterval = 6 * 3600
    static let staleAfter: TimeInterval = 60

    public private(set) var statuses: [UUID: AccountStatus] = [:]
    public private(set) var plans: [UUID: PlanInfo] = [:]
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
    private let now: @Sendable () -> Date
    @ObservationIgnored private var planCheckedAt: [UUID: Date] = [:]
    @ObservationIgnored private var loop: Task<Void, Never>?

    public init(
        accounts: AccountStore,
        fetcher: any UsageFetching,
        keys: any KeyStoring,
        prefs: PreferencesStore,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.accounts = accounts
        self.fetcher = fetcher
        self.keys = keys
        self.prefs = prefs
        self.now = now
        refreshMinutes = Self.refreshChoices.contains(prefs.refreshMinutes) ? prefs.refreshMinutes : 5
    }

    // MARK: Loop

    /// Starts (or restarts) the refresh loop. The first refresh runs immediately.
    public func start() {
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refresh()
                try? await Task.sleep(for: .seconds(self.refreshMinutes * 60))
            }
        }
    }

    public func stop() {
        loop?.cancel()
        loop = nil
    }

    // MARK: Refresh

    /// Refreshes every enabled account whose key is not known to be revoked.
    public func refresh() async {
        await fetch(accounts.enabled.map(\.id).filter { statuses[$0]?.error != .revoked })
    }

    /// Refreshes when the panel opens: data older than a minute, or an enabled account never read.
    public func refreshIfStale() async {
        let neverRead = accounts.enabled.contains { statuses[$0.id] == nil }
        guard neverRead || lastRefresh.map({ now().timeIntervalSince($0) > Self.staleAfter }) ?? true else { return }
        await refresh()
    }

    /// Reads one account now, revoked or not. Use after re-enabling it or on "Re-check".
    public func recheck(_ id: UUID) async {
        planCheckedAt[id] = nil
        await fetch([id])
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
    public func seed(_ id: UUID, usage: Usage, plan: PlanInfo?) {
        statuses[id] = .ready(usage)
        if let plan {
            plans[id] = plan
            planCheckedAt[id] = usage.fetchedAt
        }
    }

    private struct Reading: Sendable {
        let id: UUID
        let usage: Result<Usage, FetchError>
        /// Nil when the plan was not due. `.success(nil)` means free tier.
        let plan: Result<Subscription?, FetchError>?
    }

    private func fetch(_ ids: [UUID]) async {
        let ids = ids.filter { !inFlight.contains($0) }
        guard !ids.isEmpty else { return }
        let started = now()
        inFlight.formUnion(ids)
        let jobs = ids.map { id in
            (id: id, key: keys.key(for: id), wantsPlan: planCheckedAt[id].map { started.timeIntervalSince($0) > Self.subscriptionTTL } ?? true)
        }

        let fetcher = fetcher
        let readings = await withTaskGroup(of: Reading.self) { group in
            for job in jobs {
                group.addTask { await Self.read(job.id, key: job.key, wantsPlan: job.wantsPlan, from: fetcher) }
            }
            var all: [Reading] = []
            for await reading in group { all.append(reading) }
            return all
        }

        let known = Set(accounts.accounts.map(\.id))
        for reading in readings where known.contains(reading.id) {
            apply(reading, at: started)
        }
        inFlight.subtract(ids)
        lastRefresh = started
        statuses = statuses.filter { known.contains($0.key) }
        plans = plans.filter { known.contains($0.key) }
    }

    private func apply(_ reading: Reading, at time: Date) {
        switch reading.usage {
        case .success(let usage):
            statuses[reading.id] = .ready(usage)
        case .failure(let error):
            // A revoked key's old numbers would mislead; anything else keeps them.
            let previous = error == .revoked ? nil : statuses[reading.id]?.usage
            statuses[reading.id] = previous.map { .stale($0, error) } ?? .failed(error)
        }
        if case .success(let subscription)? = reading.plan {
            plans[reading.id] = subscription.map(PlanInfo.subscribed) ?? .free
            planCheckedAt[reading.id] = time
        }
    }

    /// One account's requests, run off the main actor. A missing Keychain item reads as revoked.
    private nonisolated static func read(_ id: UUID, key: String?, wantsPlan: Bool, from fetcher: any UsageFetching) async -> Reading {
        guard let key else { return Reading(id: id, usage: .failure(.revoked), plan: nil) }
        let usage: Result<Usage, FetchError>
        do { usage = .success(try await fetcher.usage(key: key)) } catch { usage = .failure(error) }
        // Skip the plan when usage failed: the same error would come back.
        guard wantsPlan, case .success = usage else { return Reading(id: id, usage: usage, plan: nil) }
        let plan: Result<Subscription?, FetchError>
        do { plan = .success(try await fetcher.subscription(key: key)) } catch { plan = .failure(error) }
        return Reading(id: id, usage: usage, plan: plan)
    }

    // MARK: Derived

    /// Monthly credits as a window, sized from the API's grant or the account's plan.
    public func monthly(for id: UUID) -> UsageWindow? {
        statuses[id]?.usage?.monthlyWindow(plan: plans[id]?.plan, periodEnd: plans[id]?.periodEnd)
    }

    /// The status item's ring and text: the focused account's 5 hour usage.
    public var menuBarSummary: MenuBarSummary {
        guard let account = accounts.focused, let status = statuses[account.id] else { return .empty }
        if status.error == .revoked { return MenuBarSummary(fraction: nil, text: "!") }
        guard let window = status.usage?.fiveHour else { return .empty }
        return MenuBarSummary(fraction: window.fraction, text: "\(Int((window.fraction * 100).rounded()))%")
    }
}
