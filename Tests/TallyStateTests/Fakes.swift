import Foundation
import TallyModels
import TallyServices
@testable import TallyState

/// Scripted Command Code API: answers per key, counts calls.
final class FakeAPI: UsageFetching, @unchecked Sendable {
    private let lock = NSLock()
    private var usageAnswers: [String: Result<Usage, FetchError>] = [:]
    private var planAnswers: [String: Result<Subscription?, FetchError>] = [:]
    private(set) var usageCalls: [String] = []
    private(set) var planCalls: [String] = []

    func setUsage(_ key: String, _ answer: Result<Usage, FetchError>) { lock.withLock { usageAnswers[key] = answer } }
    func setPlan(_ key: String, _ answer: Result<Subscription?, FetchError>) { lock.withLock { planAnswers[key] = answer } }

    func usage(key: String) async throws(FetchError) -> Usage {
        let answer = lock.withLock { usageCalls.append(key); return usageAnswers[key] ?? .failure(.revoked) }
        return try answer.get()
    }

    func subscription(key: String) async throws(FetchError) -> Subscription? {
        let answer = lock.withLock { planCalls.append(key); return planAnswers[key] ?? .success(nil) }
        return try answer.get()
    }
}

final class MemoryKeys: KeyStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var keys: [UUID: String] = [:]
    func key(for id: UUID) -> String? { lock.withLock { keys[id] } }
    func save(_ key: String, for id: UUID) throws { lock.withLock { keys[id] = key } }
    func delete(for id: UUID) { lock.withLock { keys[id] = nil } }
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
          monthlyRemaining: remaining, monthlyGranted: nil, purchased: 0, fetchedAt: date)
}

let goat = Subscription(planID: "individual-goat", status: "active", periodEnd: nil)

@MainActor
struct Harness {
    let api = FakeAPI()
    let keys = MemoryKeys()
    let clock = Clock()
    let prefs = PreferencesStore(defaults: UserDefaults(suiteName: "tally-tests-\(UUID().uuidString)")!)
    let accounts: AccountStore
    let usage: UsageStore

    init() {
        accounts = AccountStore(keys: keys, prefs: prefs)
        let clock = clock
        usage = UsageStore(accounts: accounts, fetcher: api, keys: keys, prefs: prefs, now: { clock.now })
    }

    @discardableResult
    func add(_ key: String, label: String = "A") throws -> Account {
        try accounts.add(key: key, label: label)
    }
}
