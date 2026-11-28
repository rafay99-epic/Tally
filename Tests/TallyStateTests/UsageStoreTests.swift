import Foundation
import Testing
import TallyModels
@testable import TallyState

@MainActor @Suite struct `Usage refresh policy` {
    @Test func `refreshes every enabled account and skips disabled ones`() async throws {
        let h = Harness()
        let a = try h.add("user_aaaaaaaaaaaa", label: "A")
        let b = try h.add("user_bbbbbbbbbbbb", label: "B")
        h.accounts.setEnabled(b.id, false)
        h.api.setUsage("user_aaaaaaaaaaaa", .success(reading()))

        await h.usage.refresh()

        #expect(h.usage.statuses[a.id] == .ready(reading()))
        #expect(h.usage.statuses[b.id] == nil)
        #expect(h.api.usageCalls == ["user_aaaaaaaaaaaa"])
    }

    @Test func `a revoked key is not polled again until re-checked`() async throws {
        let h = Harness()
        let a = try h.add("user_aaaaaaaaaaaa")
        h.api.setUsage("user_aaaaaaaaaaaa", .failure(.revoked))

        await h.usage.refresh()
        await h.usage.refresh()
        #expect(h.usage.statuses[a.id] == .failed(.revoked))
        #expect(h.api.usageCalls.count == 1)

        h.api.setUsage("user_aaaaaaaaaaaa", .success(reading()))
        await h.usage.recheck(a.id)
        #expect(h.usage.statuses[a.id] == .ready(reading()))
    }

    @Test func `offline keeps the last good reading as stale`() async throws {
        let h = Harness()
        let a = try h.add("user_aaaaaaaaaaaa")
        h.api.setUsage("user_aaaaaaaaaaaa", .success(reading()))
        await h.usage.refresh()

        h.api.setUsage("user_aaaaaaaaaaaa", .failure(.offline))
        await h.usage.refresh()

        #expect(h.usage.statuses[a.id] == .stale(reading(), .offline))
    }

    @Test func `revoked drops old numbers instead of showing them stale`() async throws {
        let h = Harness()
        let a = try h.add("user_aaaaaaaaaaaa")
        h.api.setUsage("user_aaaaaaaaaaaa", .success(reading()))
        await h.usage.refresh()

        h.api.setUsage("user_aaaaaaaaaaaa", .failure(.revoked))
        await h.usage.refresh()

        #expect(h.usage.statuses[a.id] == .failed(.revoked))
    }

    @Test func `subscriptions are read once per six hours`() async throws {
        let h = Harness()
        let a = try h.add("user_aaaaaaaaaaaa")
        h.api.setUsage("user_aaaaaaaaaaaa", .success(reading()))
        h.api.setPlan("user_aaaaaaaaaaaa", .success(goat))

        await h.usage.refresh()
        h.clock.advance(3600)
        await h.usage.refresh()
        #expect(h.api.planCalls.count == 1)
        #expect(h.usage.plans[a.id] == .subscribed(goat))

        h.clock.advance(6 * 3600)
        await h.usage.refresh()
        #expect(h.api.planCalls.count == 2)
    }

    @Test func `a failed plan lookup keeps the known plan`() async throws {
        let h = Harness()
        let a = try h.add("user_aaaaaaaaaaaa")
        h.api.setUsage("user_aaaaaaaaaaaa", .success(reading()))
        h.api.setPlan("user_aaaaaaaaaaaa", .success(goat))
        await h.usage.refresh()

        h.api.setPlan("user_aaaaaaaaaaaa", .failure(.server(500)))
        h.clock.advance(7 * 3600)
        await h.usage.refresh()

        #expect(h.usage.plans[a.id] == .subscribed(goat))
    }

    @Test func `refreshIfStale waits a minute between reads`() async throws {
        let h = Harness()
        try h.add("user_aaaaaaaaaaaa")
        h.api.setUsage("user_aaaaaaaaaaaa", .success(reading()))

        await h.usage.refreshIfStale()
        h.clock.advance(30)
        await h.usage.refreshIfStale()
        #expect(h.api.usageCalls.count == 1)

        h.clock.advance(31)
        await h.usage.refreshIfStale()
        #expect(h.api.usageCalls.count == 2)
    }

    @Test func `monthly bar is sized from the plan when the API leaves out the grant`() async throws {
        let h = Harness()
        let a = try h.add("user_aaaaaaaaaaaa")
        h.api.setUsage("user_aaaaaaaaaaaa", .success(reading(remaining: 49)))
        h.api.setPlan("user_aaaaaaaaaaaa", .success(goat))
        await h.usage.refresh()

        #expect(h.usage.monthly(for: a.id) == UsageWindow(used: 21, cap: 70, resetsAt: nil))
    }

    @Test func `menu bar shows the focused account's five hour use`() async throws {
        let h = Harness()
        try h.add("user_aaaaaaaaaaaa", label: "A")
        let b = try h.add("user_bbbbbbbbbbbb", label: "B")
        h.api.setUsage("user_aaaaaaaaaaaa", .success(reading(fiveHour: 1, cap: 4)))
        h.api.setUsage("user_bbbbbbbbbbbb", .failure(.revoked))
        await h.usage.refresh()

        #expect(h.usage.menuBarSummary == .fiveHour(UsageWindow(used: 1, cap: 4, resetsAt: nil)))
        h.accounts.focusedID = b.id
        #expect(h.usage.menuBarSummary == .revoked)
    }

    @Test func `a refused Keychain read is retried, not treated as revoked`() async throws {
        let h = Harness()
        let a = try h.add("user_aaaaaaaaaaaa")
        h.api.setUsage("user_aaaaaaaaaaaa", .success(reading()))
        await h.usage.refresh()

        h.keys.deny()
        await h.usage.refresh()
        await h.usage.refresh()

        #expect(h.usage.statuses[a.id] == .stale(reading(), .keychain))
        #expect(h.api.usageCalls.count == 1)
    }

    @Test func `re-check skips disabled accounts and leaves the panel's refresh timer alone`() async throws {
        let h = Harness()
        let a = try h.add("user_aaaaaaaaaaaa", label: "A")
        let b = try h.add("user_bbbbbbbbbbbb", label: "B")
        h.api.setUsage("user_aaaaaaaaaaaa", .success(reading()))
        h.api.setUsage("user_bbbbbbbbbbbb", .success(reading()))
        h.accounts.setEnabled(b.id, false)

        await h.usage.recheck(b.id)
        await h.usage.recheck(a.id)

        #expect(h.api.usageCalls == ["user_aaaaaaaaaaaa"])
        #expect(h.usage.lastRefresh == nil)
    }

    @Test func `enabling an account reads it straight away`() async throws {
        let h = Harness()
        let a = try h.add("user_aaaaaaaaaaaa")
        h.accounts.setEnabled(a.id, false)
        h.api.setUsage("user_aaaaaaaaaaaa", .success(reading()))

        await h.usage.setEnabled(a.id, true)

        #expect(h.usage.statuses[a.id] == .ready(reading()))
    }
}
