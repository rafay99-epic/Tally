import Foundation
import Testing
import TallyWidgetModel
import TallyWire
@testable import TallyState

private func window(_ fraction: Double, capAt: Double? = nil) -> WidgetData.Window {
    .init(percent: Int(fraction * 100), fraction: fraction, resetsAt: nil, capAt: capAt.map { Date(timeIntervalSince1970: $0) })
}

private func account(_ id: String, _ state: WidgetData.State = .ready, five: WidgetData.Window? = nil) -> WidgetData.Account {
    .init(id: id, name: id, state: state, fiveHour: five)
}

@MainActor @Suite struct `Widget data` {
    @Test func `the fixture maps to enabled accounts with no keys`() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let data = WidgetWriter.make(try fixtureSnapshot(), connection: .connected, now: now)
        #expect(data.status == .live)
        #expect(!data.stale)
        #expect(data.accounts.map(\.name) == ["Work"])
        let work = try #require(data.accounts.first)
        #expect(work.fiveHour?.percent == 50)
        #expect(work.monthly?.remaining == 8)
        #expect(work.today == 1.5)
        #expect(data.today == 1.5)
        let json = String(decoding: try data.encoded(), as: UTF8.self)
        #expect(!json.contains("user_"))
    }

    @Test func `no snapshot is Checking, a dead engine is not running, a drop is stale`() throws {
        let now = Date()
        #expect(WidgetWriter.make(nil, connection: .starting, now: now).status == .checking)
        #expect(WidgetWriter.make(nil, connection: .failed("gone"), now: now).status == .notRunning)
        #expect(WidgetWriter.make(try fixtureSnapshot(), connection: .reconnecting, now: now).stale)
    }

    @Test func `rows put the most urgent first and accounts with no reading last`() {
        let data = WidgetData(writtenAt: Date(), status: .live, accounts: [
            account("revoked", .revoked),
            account("calm", five: window(0.88)),
            account("later", five: window(0.4, capAt: 2_000)),
            account("soon", five: window(0.6, capAt: 1_000)),
            account("capped", five: window(1)),
            account("low", five: window(0.1)),
        ])
        #expect(data.rows(.fiveHour).map(\.id) == ["capped", "soon", "later", "calm", "low", "revoked"])
    }

    @Test func `next cap follows the engine's rule`() {
        #expect(WidgetWriter.nextCap([account("a", five: window(0.9)), account("b", five: window(0.3, capAt: 5))]) == "b")
        #expect(WidgetWriter.nextCap([account("a", five: window(0.2, capAt: 5)), account("b", five: window(1))]) == "b")
        // Nothing capping: the highest use, skipping revoked accounts.
        #expect(WidgetWriter.nextCap([account("a", five: window(0.2)), account("b", five: window(0.88)), account("c", .revoked)]) == "b")
        #expect(WidgetWriter.nextCap([account("c", .revoked)]) == nil)
    }

    @Test func `refresh timestamps alone don't count as a change`() {
        var a = WidgetData(writtenAt: Date(), status: .live, lastData: Date(), accounts: [account("a", five: window(0.5))])
        var b = a
        b.writtenAt = a.writtenAt.addingTimeInterval(300)
        b.lastData = Date().addingTimeInterval(300)
        b.accounts[0].fetchedAt = Date()
        #expect(a.content == b.content)
        a.accounts[0].fiveHour = window(0.55)
        #expect(a.content != b.content)
    }

    @Test func `the file round trips`() throws {
        let data = WidgetData(writtenAt: Date(timeIntervalSince1970: 1_800_000_000), status: .live, accounts: [account("a", five: window(0.5, capAt: 1_800_003_600))])
        #expect(try WidgetData.decode(data.encoded()) == data)
    }

    @Test func `countdowns and times read as words`() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(WidgetFormat.countdown(to: now.addingTimeInterval(150 * 60), from: now) == "in 2h 30m")
        #expect(WidgetFormat.countdown(to: now.addingTimeInterval(40 * 60 + 5), from: now) == "in 40m")
        #expect(WidgetFormat.countdown(to: now.addingTimeInterval(-60), from: now) == "now")
        #expect(WidgetFormat.ago(now.addingTimeInterval(-42 * 60), now: now) == "42m ago")
        #expect(WidgetFormat.usd(6.83) == "$6.83")
        #expect(WidgetFormat.usd(42.4, whole: true) == "$42")
    }
}
