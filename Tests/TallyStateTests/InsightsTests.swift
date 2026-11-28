import Foundation
import Testing
import TallyModels
@testable import TallyState

@MainActor @Suite struct `Account insights` {
    @Test func `most room goes to the account with the lowest 5 hour use`() async throws {
        let h = Harness()
        try h.add("user_aaaaaaaaaaaa", label: "A")
        let b = try h.add("user_bbbbbbbbbbbb", label: "B")
        h.api.setUsage("user_aaaaaaaaaaaa", .success(reading(fiveHour: 3, cap: 4)))
        h.api.setUsage("user_bbbbbbbbbbbb", .success(reading(fiveHour: 1, cap: 4)))
        await h.usage.refresh()
        #expect(h.usage.roomiestAccountID == b.id)
    }

    @Test func `most room needs two healthy accounts`() async throws {
        let h = Harness()
        try h.add("user_aaaaaaaaaaaa", label: "A")
        try h.add("user_bbbbbbbbbbbb", label: "B")
        h.api.setUsage("user_aaaaaaaaaaaa", .success(reading()))
        h.api.setUsage("user_bbbbbbbbbbbb", .failure(.revoked))
        await h.usage.refresh()
        #expect(h.usage.roomiestAccountID == nil)
    }

    @Test func `today's cost adds up enabled accounts and asks from local midnight`() async throws {
        let h = Harness()
        let a = try h.add("user_aaaaaaaaaaaa", label: "A")
        try h.add("user_bbbbbbbbbbbb", label: "B")
        for key in ["user_aaaaaaaaaaaa", "user_bbbbbbbbbbbb"] {
            h.api.setUsage(key, .success(reading()))
            h.api.setSpend(key, Spend(cost: 1.5, tokensIn: 10, tokensOut: 5, requests: 2))
        }
        await h.usage.refresh()

        #expect(h.usage.todaySpend?.cost == 3)
        #expect(h.usage.todaySpend?.counted == 2)
        #expect(h.usage.spend[a.id]?.period?.requests == 2)
        let since = h.api.spendCalls.compactMap(\.since)
        #expect(since.allSatisfy { $0 == Calendar.current.startOfDay(for: h.clock.now) })
        #expect(h.api.spendCalls.count == 4)
    }

    @Test func `5 hour history is saved and comes back after a relaunch`() async throws {
        let h = Harness()
        let a = try h.add("user_aaaaaaaaaaaa")
        h.api.setUsage("user_aaaaaaaaaaaa", .success(reading(fiveHour: 2, cap: 4, at: h.clock.now)))
        await h.usage.refresh()
        while h.history.saveCount == 0 { await Task.yield() }

        let clock = h.clock
        let relaunched = UsageStore(accounts: h.accounts, fetcher: h.api, keys: h.keys, prefs: h.prefs,
                                    history: h.history, now: { clock.now })
        #expect(relaunched.sparkline(for: a.id) == [0.5])
    }

    @Test func `saved readings older than a day are dropped on load`() throws {
        let h = Harness()
        let a = try h.add("user_aaaaaaaaaaaa")
        h.history.save([a.id: [UsageSample(at: h.clock.now.addingTimeInterval(-25 * 3600), used: 1, cap: 4, resetsAt: nil)]])
        let clock = h.clock
        let relaunched = UsageStore(accounts: h.accounts, fetcher: h.api, keys: h.keys, prefs: h.prefs,
                                    history: h.history, now: { clock.now })
        #expect(relaunched.sparkline(for: a.id).isEmpty)
    }

    @Test func `today's total says when an account is missing from it`() async throws {
        let h = Harness()
        try h.add("user_aaaaaaaaaaaa", label: "A")
        try h.add("user_bbbbbbbbbbbb", label: "B")
        h.api.setUsage("user_aaaaaaaaaaaa", .success(reading()))
        h.api.setUsage("user_bbbbbbbbbbbb", .success(reading()))
        h.api.setSpend("user_aaaaaaaaaaaa", Spend(cost: 2, tokensIn: 0, tokensOut: 0, requests: 1))
        await h.usage.refresh()

        let today = try #require(h.usage.todaySpend)
        #expect(today.cost == 2)
        #expect(today.counted == 1)
        #expect(today.of == 2)
    }

    @Test func `readings build a history that feeds the sparkline and the studio link`() async throws {
        let h = Harness()
        let a = try h.add("user_aaaaaaaaaaaa")
        h.api.setUsage("user_aaaaaaaaaaaa", .success(reading(fiveHour: 1, cap: 4, at: h.clock.now)))
        await h.usage.refresh()
        h.clock.advance(300)
        h.api.setUsage("user_aaaaaaaaaaaa", .success(reading(fiveHour: 2, cap: 4, at: h.clock.now)))
        await h.usage.refresh()

        #expect(h.usage.sparkline(for: a.id) == [0.25, 0.5])
        #expect(h.usage.studioURL(for: a.id)?.absoluteString == "https://commandcode.ai/handle-aaaa/settings/usage")
        if case .capIn(let eta)? = h.usage.pace(for: a.id, at: h.clock.now) {
            #expect(eta == 600)
        } else {
            Issue.record("expected a cap estimate")
        }
    }
}
