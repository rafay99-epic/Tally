import Foundation
import Testing
@testable import TallyServices
import TallyModels

private let now = Date(timeIntervalSince1970: 1_800_000_000)

private func usage(_ json: String) throws -> Usage {
    try CommandCodeAPI.decodeUsage(Data(json.utf8), fetchedAt: now)
}

private func subscription(_ json: String) throws -> Subscription? {
    try CommandCodeAPI.decodeSubscription(Data(json.utf8))
}

@Suite struct `Credits decoding` {
    @Test func `reads monthly credits and top-level window limits`() throws {
        let result = try usage("""
        {"credits":{"monthlyCredits":8,"monthlyCreditsGranted":20,"purchasedCredits":2.5},
         "windowLimits":{"fiveHour":{"used":1,"cap":4,"resetAt":"2026-11-29T03:00:00.000Z"},
                         "weekly":{"used":30,"cap":60,"resetAt":1800003600000}}}
        """)
        #expect(result.monthlyRemaining == 8)
        #expect(result.monthlyGranted == 20)
        #expect(result.purchased == 2.5)
        #expect(result.fiveHour == UsageWindow(used: 1, cap: 4, resetsAt: Date(timeIntervalSince1970: 1_795_921_200)))
        #expect(result.weekly?.fraction == 0.5)
        #expect(result.weekly?.resetsAt == Date(timeIntervalSince1970: 1_800_003_600))
        #expect(result.fetchedAt == now)
    }

    @Test func `reads window limits nested under credits`() throws {
        let result = try usage("""
        {"credits":{"monthlyCredits":4,"windowLimits":{"fiveHour":{"used":2,"cap":8}}}}
        """)
        #expect(result.fiveHour?.fraction == 0.25)
        #expect(result.fiveHour?.resetsAt == nil)
    }

    @Test func `accepts numbers sent as strings and seconds timestamps`() throws {
        let result = try usage("""
        {"credits":{"monthlyCredits":"8.7784"},
         "windowLimits":{"fiveHour":{"used":"3","cap":"4","resetAt":1800000000}}}
        """)
        #expect(result.monthlyRemaining == 8.7784)
        #expect(result.fiveHour?.used == 3)
        #expect(result.fiveHour?.resetsAt == now)
    }

    @Test func `drops a window with no usable cap instead of failing`() throws {
        let result = try usage("""
        {"credits":{"monthlyCredits":1},"windowLimits":{"fiveHour":{"used":1,"cap":0},"weekly":{"used":"x"}}}
        """)
        #expect(result.fiveHour == nil)
        #expect(result.weekly == nil)
    }

    @Test func `the old shape with no window limits still decodes`() throws {
        let result = try usage("""
        {"credits":{"belowThreshold":false,"creditThreshold":0,"monthlyCredits":8.7784,
        "purchasedCredits":0,"premiumMonthlyCredits":0,"opensourceMonthlyCredits":8.7784}}
        """)
        #expect(result.fiveHour == nil)
        #expect(result.monthlyGranted == nil)
    }

    @Test func `missing monthly credits is unreadable`() {
        #expect(throws: FetchError.unreadable) { try usage(#"{"credits":{}}"#) }
        #expect(throws: FetchError.unreadable) { try usage("not json") }
    }
}

@Suite struct `Subscription decoding` {
    @Test func `reads plan, status and period end`() throws {
        let result = try subscription("""
        {"success":true,"data":{"id":"sub_1","status":"active","planId":"individual-go",
         "currentPeriodEnd":"2026-06-06T07:28:50.000Z","cancelAtPeriodEnd":false}}
        """)
        #expect(result?.planID == "individual-go")
        #expect(result?.status == "active")
        #expect(result?.plan.name == "Go")
        #expect(result?.periodEnd == Date(timeIntervalSince1970: 1_780_730_930))
    }

    @Test func `null data means the free tier`() throws {
        #expect(try subscription(#"{"success":true,"data":null}"#) == nil)
    }

    @Test func `a failure envelope is unreadable, not free`() {
        #expect(throws: FetchError.unreadable) { try subscription(#"{"success":false}"#) }
        #expect(throws: FetchError.unreadable) { try subscription(#"{"success":true,"data":{"status":"active"}}"#) }
    }

    @Test func `an unknown plan keeps its id as the name`() throws {
        let result = try subscription(#"{"success":true,"data":{"planId":"team-future","status":"active"}}"#)
        #expect(result?.plan == Plan(id: "team-future", name: "team-future", monthlyCredits: nil))
    }
}

@Suite struct `Status codes` {
    @Test func `maps statuses to errors`() {
        #expect(CommandCodeAPI.error(forStatus: 200) == nil)
        #expect(CommandCodeAPI.error(forStatus: 401) == .revoked)
        #expect(CommandCodeAPI.error(forStatus: 403) == .revoked)
        #expect(CommandCodeAPI.error(forStatus: 503) == .server(503))
    }
}

@Suite struct `Key helpers` {
    @Test func `hint shows the prefix and last four only`() {
        #expect(KeyHint.hint(for: "user_abcdefghijklmnop1234") == "user_…1234")
        #expect(KeyHint.hint(for: "short") == "…")
    }

    @Test func `fingerprint is stable and ignores surrounding whitespace`() {
        #expect(KeyHint.fingerprint(of: "user_abc") == KeyHint.fingerprint(of: "  user_abc\n"))
        #expect(KeyHint.fingerprint(of: "user_abc") != KeyHint.fingerprint(of: "user_abd"))
    }
}
