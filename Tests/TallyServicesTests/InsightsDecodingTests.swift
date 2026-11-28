import Foundation
import Testing
@testable import TallyServices
import TallyModels

@Suite struct `Summary and whoami decoding` {
    @Test func `reads the summary object`() throws {
        let spend = try CommandCodeAPI.decodeSpend(Data("""
        {"summary":{"totalCost":21.4,"totalTokens":1500,"totalTokensIn":1200,"totalTokensOut":300,"totalCount":42}}
        """.utf8))
        #expect(spend == Spend(cost: 21.4, tokensIn: 1200, tokensOut: 300, requests: 42))
    }

    @Test func `reads data-wrapped and flat bodies with string numbers`() throws {
        let wrapped = try CommandCodeAPI.decodeSpend(Data(#"{"success":true,"data":{"summary":{"totalCost":"3.5","totalCount":"7"}}}"#.utf8))
        #expect(wrapped == Spend(cost: 3.5, tokensIn: 0, tokensOut: 0, requests: 7))
        let flat = try CommandCodeAPI.decodeSpend(Data(#"{"totalCost":1,"totalTokens":10,"totalTokensIn":4}"#.utf8))
        #expect(flat == Spend(cost: 1, tokensIn: 4, tokensOut: 6, requests: 0))
    }

    @Test func `absurd counts clamp instead of crashing`() throws {
        let spend = try CommandCodeAPI.decodeSpend(Data(#"{"summary":{"totalCost":1,"totalTokensIn":1e30,"totalTokensOut":-5,"totalCount":1e19}}"#.utf8))
        #expect(spend == Spend(cost: 1, tokensIn: .max, tokensOut: 0, requests: .max))
    }

    @Test func `a summary without a cost is unreadable`() {
        #expect(throws: FetchError.unreadable) { try CommandCodeAPI.decodeSpend(Data(#"{"summary":{}}"#.utf8)) }
    }

    @Test func `the handle prefers the organization login`() throws {
        #expect(try CommandCodeAPI.decodeHandle(Data(#"{"user":{"userName":"rafay"},"org":{"login":"syntax"}}"#.utf8)) == "syntax")
        #expect(try CommandCodeAPI.decodeHandle(Data(#"{"data":{"user":{"userName":"rafay"},"org":null}}"#.utf8)) == "rafay")
        #expect(try CommandCodeAPI.decodeHandle(Data(#"{"user":{}}"#.utf8)) == nil)
        #expect(try CommandCodeAPI.decodeHandle(Data(#"{"user":{"userName":"../evil?x=1"}}"#.utf8)) == nil)
        #expect(try CommandCodeAPI.decodeHandle(Data(#"{"user":{"userName":"rafay.99_dev"}}"#.utf8)) == "rafay.99_dev")
        #expect(try CommandCodeAPI.decodeHandle(Data(#"{"user":{"userName":"rafay"},"org":{"login":"bad org"}}"#.utf8)) == "rafay")
    }
}

@Suite struct `CLI log scanning` {
    private func line(_ ts: String, _ model: String, cost: Double) -> String {
        #"{"type":"message","timestamp":"\#(ts)","model":"\#(model)","usage":{"inputTokens":100,"outputTokens":10,"cacheReadTokens":40,"cacheWriteTokens":0,"costUsd":\#(cost)}}"#
    }

    @Test func `reads turns once and picks up only appended lines`() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "tally-logs-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let project = root.appending(path: "project")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        let file = project.appending(path: "session.jsonl")
        let now = try Date("2026-11-29T12:00:00Z", strategy: .iso8601)
        try Data((line("2026-11-29T10:00:00.000Z", "z-ai/glm-5.3-flash", cost: 0.5) + "\n"
            + #"{"type":"message","message":{"role":"user"}}"# + "\n"
            + line("2026-11-29T10:01:00.000Z", "deepseek/deepseek-v4-flash", cost: 0.25) + "\n"
            + #"{"timestamp":"2026-11-29T10:02:00Z","model":"z-ai/glm"#).utf8).write(to: file)

        let scanner = CLILogScanner(root: root)
        #expect(await scanner.scan(now: now).map(\.model) == ["z-ai/glm-5.3-flash", "deepseek/deepseek-v4-flash"])

        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data((#"-5.3-flash","usage":{"inputTokens":1,"outputTokens":1,"costUsd":1}}"# + "\n").utf8))
        try handle.close()

        let turns = await scanner.scan(now: now)
        #expect(turns.count == 3)
        #expect(turns.last?.cost == 1)
    }

    @Test func `a re-created log file is read from the start`() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "tally-logs-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let project = root.appending(path: "p")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        let file = project.appending(path: "s.jsonl")
        let now = try Date("2026-11-29T12:00:00Z", strategy: .iso8601)
        try Data((line("2026-11-29T10:00:00Z", "old", cost: 1) + "\n").utf8).write(to: file)
        let scanner = CLILogScanner(root: root)
        #expect(await scanner.scan(now: now).map(\.model) == ["old"])

        try FileManager.default.removeItem(at: file)
        try Data((line("2026-11-29T11:00:00Z", "new-a", cost: 1) + "\n" + line("2026-11-29T11:01:00Z", "new-b", cost: 1) + "\n").utf8)
            .write(to: file)
        #expect(await scanner.scan(now: now).map(\.model) == ["new-a", "new-b"])
    }

    @Test func `drops turns older than the kept span`() async throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "tally-logs-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let project = root.appending(path: "p")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        try Data((line("2026-01-01T00:00:00Z", "old", cost: 1) + "\n" + line("2026-11-29T00:00:00Z", "new", cost: 1) + "\n").utf8)
            .write(to: project.appending(path: "s.jsonl"))
        let now = try Date("2026-11-29T12:00:00Z", strategy: .iso8601)
        #expect(await CLILogScanner(root: root).scan(now: now).map(\.model) == ["new"])
    }

    @Test func `models sum cost, tokens and cache hits, priciest first`() {
        let at = Date(timeIntervalSince1970: 0)
        let models = ModelUsage.summarize([
            Turn(at: at, model: "z-ai/glm-5.3-flash", cost: 1, tokensIn: 100, tokensOut: 10, cacheRead: 50),
            Turn(at: at, model: "z-ai/glm-5.3-flash", cost: 2, tokensIn: 100, tokensOut: 10, cacheRead: 50),
            Turn(at: at, model: "stealth/ox-alpha", cost: 0, tokensIn: 900, tokensOut: 0, cacheRead: 0),
        ])
        #expect(models.map(\.name) == ["glm-5.3-flash", "ox-alpha"])
        #expect(models[0].cost == 3)
        #expect(models[0].tokens == 220)
        #expect(models[0].cacheHitRate == 0.5)
        #expect(models[0].provider == "z-ai")
    }
}

@Suite struct `Pace estimates` {
    private let reset = Date(timeIntervalSince1970: 10_000)

    private func sample(_ minute: Double, _ used: Double, reset: Date? = nil) -> UsageSample {
        UsageSample(at: Date(timeIntervalSince1970: minute * 60), used: used, cap: 10, resetsAt: reset ?? self.reset)
    }

    @Test func `estimates time to the cap from the recent rate`() {
        let pace = Pace.estimate(from: [sample(0, 2), sample(10, 4)], now: Date(timeIntervalSince1970: 600))
        #expect(pace == .capIn(30 * 60))
    }

    @Test func `says the window resets first when the cap is further away`() {
        let pace = Pace.estimate(from: [sample(0, 2), sample(10, 2.1)], now: Date(timeIntervalSince1970: 600))
        #expect(pace == .resetsFirst)
    }

    @Test func `reset times a few seconds apart are the same window`() {
        let drifting = [
            UsageSample(at: Date(timeIntervalSince1970: 0), used: 2, cap: 10, resetsAt: reset),
            UsageSample(at: Date(timeIntervalSince1970: 600), used: 4, cap: 10, resetsAt: reset.addingTimeInterval(30)),
        ]
        #expect(Pace.estimate(from: drifting, now: Date(timeIntervalSince1970: 600)) == .capIn(30 * 60))
    }

    @Test func `idle, too little data, and readings from an older window`() {
        #expect(Pace.estimate(from: [sample(0, 2), sample(10, 2)], now: Date(timeIntervalSince1970: 600)) == .idle)
        #expect(Pace.estimate(from: [sample(0, 2), sample(2, 3)], now: Date(timeIntervalSince1970: 120)) == nil)
        // Without resetsAt, a drop in use marks the reset: only the readings after it count.
        let unknown = [10.0, 50, 3, 20].enumerated().map {
            UsageSample(at: Date(timeIntervalSince1970: Double($0.offset) * 300), used: $0.element, cap: 100, resetsAt: nil)
        }
        guard case .capIn(let eta)? = Pace.estimate(from: unknown, now: Date(timeIntervalSince1970: 900)) else {
            Issue.record("expected a cap estimate from the readings after the drop"); return
        }
        #expect(abs(eta - 80 / (17.0 / 300)) < 0.001)
        let older = Date(timeIntervalSince1970: 50_000)
        #expect(Pace.estimate(from: [sample(0, 9, reset: older), sample(10, 1)], now: Date(timeIntervalSince1970: 600)) == nil)
    }
}
