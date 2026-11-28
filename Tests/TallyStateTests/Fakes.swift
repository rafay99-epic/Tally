import Foundation
import TallyModels
import TallyServices
@testable import TallyState

/// Scripted Command Code API: answers per key, counts calls.
final class FakeAPI: UsageFetching, @unchecked Sendable {
    private let lock = NSLock()
    private var usageAnswers: [String: Result<Usage, FetchError>] = [:]
    private var planAnswers: [String: Result<Subscription?, FetchError>] = [:]
    private var spendAnswers: [String: Spend] = [:]
    private(set) var spendCalls: [(key: String, since: Date?)] = []
    private(set) var usageCalls: [String] = []
    private(set) var planCalls: [String] = []

    func setUsage(_ key: String, _ answer: Result<Usage, FetchError>) { lock.withLock { usageAnswers[key] = answer } }
    func setPlan(_ key: String, _ answer: Result<Subscription?, FetchError>) { lock.withLock { planAnswers[key] = answer } }
    /// The same spend for the period and for today; tests only need one number.
    func setSpend(_ key: String, _ spend: Spend) { lock.withLock { spendAnswers[key] = spend } }

    private var holding = false
    private var held: CheckedContinuation<Void, Never>?

    /// Makes the next usage requests wait until `release()`, to test what happens mid-fetch.
    func hold() { lock.withLock { holding = true } }
    var isHeld: Bool { lock.withLock { held != nil } }
    func release() {
        let waiting = lock.withLock { () -> CheckedContinuation<Void, Never>? in
            holding = false
            defer { held = nil }
            return held
        }
        waiting?.resume()
    }

    func usage(key: String) async throws(FetchError) -> Usage {
        let answer = lock.withLock { usageCalls.append(key); return usageAnswers[key] ?? .failure(.revoked) }
        if lock.withLock({ holding }) {
            await withCheckedContinuation { continuation in lock.withLock { held = continuation } }
        }
        return try answer.get()
    }

    func subscription(key: String) async throws(FetchError) -> Subscription? {
        let answer = lock.withLock { planCalls.append(key); return planAnswers[key] ?? .success(nil) }
        return try answer.get()
    }

    func spend(key: String, since: Date?) async throws(FetchError) -> Spend {
        let answer = lock.withLock { spendCalls.append((key, since)); return spendAnswers[key] }
        guard let answer else { throw .server(500) }
        return answer
    }

    func handle(key: String) async throws(FetchError) -> String? { "handle-\(key.suffix(4))" }
}

final class MemoryKeys: KeyStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var keys: [UUID: String] = [:]
    private var denied = false
    /// Makes every read fail the way a refused Keychain prompt does.
    func deny() { lock.withLock { denied = true } }
    func key(for id: UUID) throws -> String? {
        try lock.withLock {
            if denied { throw KeychainError(status: -128) }
            return keys[id]
        }
    }
    func save(_ key: String, for id: UUID) throws { lock.withLock { keys[id] = key } }
    func delete(for id: UUID) { lock.withLock { keys[id] = nil } }
    func stored(_ id: UUID) -> String? { lock.withLock { keys[id] } }
    var count: Int { lock.withLock { keys.count } }
}

final class Clock: @unchecked Sendable {
    private let lock = NSLock()
    private var current = Date(timeIntervalSince1970: 1_800_000_000)
    var now: Date { lock.withLock { current } }
    func advance(_ seconds: TimeInterval) { lock.withLock { current += seconds } }
}

func reading(fiveHour used: Double = 1, cap: Double = 4, remaining: Double = 8, at date: Date = Date(timeIntervalSince1970: 0)) -> Usage {
    Usage(fiveHour: UsageWindow(used: used, cap: cap, resetsAt: nil), weekly: nil,
          monthlyRemaining: remaining, monthlyGranted: nil, fetchedAt: date)
}

let goat = Subscription(planID: "individual-goat", periodEnd: nil)

/// One isolated app: fake API, in-memory keys, a throwaway defaults suite removed on deinit.
@MainActor
final class Harness {
    let api = FakeAPI()
    let keys = MemoryKeys()
    let clock = Clock()
    let suite = "tally-tests-\(UUID().uuidString)"
    let prefs: PreferencesStore
    let accounts: AccountStore
    let usage: UsageStore

    init() {
        prefs = PreferencesStore(defaults: UserDefaults(suiteName: suite)!)
        accounts = AccountStore(keys: keys, prefs: prefs)
        let clock = clock
        usage = UsageStore(accounts: accounts, fetcher: api, keys: keys, prefs: prefs, now: { clock.now })
    }

    deinit {
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }

    @discardableResult
    func add(_ key: String, label: String = "A") throws -> Account {
        try accounts.add(key: key, label: label)
    }
}
