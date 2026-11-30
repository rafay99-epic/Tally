import Foundation
import Testing
import TallyModels
import TallyWire
@testable import TallyState

@MainActor @Suite struct `Engine snapshot` {
    @Test func `the fixture decodes and maps onto what the views read`() throws {
        let snapshot = try fixtureSnapshot()
        let engine = store(snapshot)
        let accounts = AccountStore(engine: engine)
        let usage = UsageStore(engine: engine)

        #expect(accounts.accounts.map(\.label) == ["Work", "Spare"])
        #expect(accounts.enabled.map(\.label) == ["Work"])
        let work = try #require(accounts.focused)
        #expect(work.label == "Work")

        let status = try #require(usage.statuses[work.id])
        #expect(status.usage?.fiveHour?.used == 2)
        #expect(status.usage?.fiveHour?.cap == 4)
        #expect(status.error == nil)
        #expect(usage.plans[work.id]?.plan.name == "GOAT")
        #expect(usage.spend[work.id]?.today?.cost == 1.5)
        #expect(usage.studioURL(for: work.id)?.absoluteString == "https://commandcode.ai/syntax/settings/usage")
        #expect(usage.monthly(for: work.id)?.cap == 20)
        #expect(usage.sparkline(for: work.id).count >= 2)
        #expect(usage.menuBarSummary == .fiveHour(UsageWindow(used: 2, cap: 4, resetsAt: nil)))
        #expect(usage.refreshMinutes == 5)
    }

    @Test func `no snapshot yet reads as empty and idle`() {
        let engine = store(nil)
        #expect(AccountStore(engine: engine).accounts.isEmpty)
        #expect(UsageStore(engine: engine).menuBarSummary == .idle)
    }

    @Test func `problems map to the errors the views describe`() {
        #expect(FetchError(WireProblem(kind: "revoked", status: 401)) == .revoked)
        #expect(FetchError(WireProblem(kind: "secretStore", status: nil)) == .keychain)
        #expect(FetchError(WireProblem(kind: "server", status: 503)) == .server(503))
        #expect(FetchError(WireProblem(kind: "offline", status: nil)) == .offline)
    }

    @Test func `pace is relative to now`() {
        let now = Date(timeIntervalSince1970: 1_000)
        #expect(Pace(.capAt(1_600_000), now: now) == .capIn(600))
        #expect(Pace(.capAt(0), now: now) == .capIn(0))
        #expect(Pace(.resetsFirst, now: now) == .resetsFirst)
    }
}
