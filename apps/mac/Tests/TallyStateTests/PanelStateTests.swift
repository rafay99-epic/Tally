import Foundation
import Testing
import TallyWire
@testable import TallyState

/// The fixture with edits, as the engine would send it: `edit` gets the raw JSON object.
private func snapshot(_ edit: (inout [String: Any]) -> Void = { _ in }) throws -> Snapshot {
    let url = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "../../packages/contracts/fixtures/snapshot.json").standardized
    var json = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    edit(&json)
    return try JSONDecoder().decode(Snapshot.self, from: JSONSerialization.data(withJSONObject: json))
}

/// Edits the first account (Work, the one the label shows).
private func work(_ json: inout [String: Any], _ edit: (inout [String: Any]) -> Void) {
    var accounts = json["accounts"] as? [[String: Any]] ?? []
    edit(&accounts[0])
    json["accounts"] = accounts
}

private func menuBar(_ json: inout [String: Any], forecast: String = "calm", freshness: String = "live") {
    var bar = json["menuBar"] as? [String: Any] ?? [:]
    bar["forecast"] = forecast
    bar["freshness"] = freshness
    json["menuBar"] = bar
}

@MainActor @Suite struct `Menu bar label` {
    private func label(_ snapshot: Snapshot?, stoppedAt: Date? = nil, restarting: Bool = false) -> MenuBarLabel {
        MenuBarLabel.make(snapshot: snapshot, stoppedAt: stoppedAt, restarting: restarting, appName: "Tally")
    }

    @Test func `the forecast picks the glyph: hourglass, bolt, or none when calm`() throws {
        #expect(label(try snapshot()).glyphs == [])
        #expect(label(try snapshot { menuBar(&$0, forecast: "willCap") }).glyphs == [.willCap])
        #expect(label(try snapshot { menuBar(&$0, forecast: "atCap") }).glyphs == [.atCap])
        let calm = label(try snapshot())
        #expect(calm.mark == .ring(0.5))
        #expect(calm.text == "50%")
        #expect(!calm.secondary)
        #expect(calm.tooltip.hasPrefix("Work · 5 hour 50%"))
    }

    @Test func `stale keeps the forecast glyph and adds a clock; offline swaps the ring`() throws {
        let stale = label(try snapshot { menuBar(&$0, forecast: "willCap", freshness: "stale") })
        #expect(stale.glyphs == [.willCap, .stale])
        #expect(stale.secondary)
        #expect(stale.mark == .ring(0.5))
        let offline = label(try snapshot { menuBar(&$0, freshness: "offline") })
        #expect(offline.mark == .offline)
        #expect(offline.glyphs == [])
        #expect(offline.tooltip.hasPrefix("Offline · data from"))
    }

    @Test func `the tooltip names a revoked account the label isn't showing`() throws {
        let s = try snapshot { json in
            var accounts = json["accounts"] as? [[String: Any]] ?? []
            accounts[1]["enabled"] = true
            accounts[1]["state"] = ["_tag": "Failed", "problem": ["kind": "revoked", "status": 401]]
            json["accounts"] = accounts
        }
        let shown = label(s)
        #expect(shown.mark == .ring(0.5))
        #expect(shown.tooltip.hasSuffix("\nSpare: key revoked"))
    }

    @Test func `revoked, stopped, checking and no accounts`() throws {
        let revoked = label(try snapshot { $0["menuBar"] = ["_tag": "Revoked", "account": "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"] })
        #expect(revoked.mark == .revoked)
        #expect(revoked.text == "Revoked")
        #expect(revoked.tooltip.hasPrefix("Work: key revoked."))

        #expect(label(try snapshot(), stoppedAt: .now).mark == .stopped)
        #expect(label(try snapshot(), stoppedAt: .now, restarting: true).mark == .emptyRing)
        #expect(label(nil).mark == .emptyRing)
        #expect(label(try snapshot { $0["menuBar"] = ["_tag": "Idle"] }).mark == .emptyRing)
        let none = try snapshot { json in
            var accounts = json["accounts"] as? [[String: Any]] ?? []
            for i in accounts.indices { accounts[i]["enabled"] = false }
            json["accounts"] = accounts
        }
        #expect(label(none).mark == .noAccounts)
    }

    @Test func `weekly says so in the text`() throws {
        let s = try snapshot { json in
            var bar = json["menuBar"] as? [String: Any] ?? [:]
            bar["metric"] = "weekly"
            json["menuBar"] = bar
        }
        #expect(label(s).text == "Wk 50%")
    }
}

@MainActor @Suite struct `Account cards` {
    @Test func `credits run short only before the plan renews`() throws {
        let renews = 1_900_000_000_000.0
        let early = try snapshot { work(&$0) { $0["monthlyRunsOutAt"] = renews - 86_400_000 } }
        let late = try snapshot { work(&$0) { $0["monthlyRunsOutAt"] = renews + 86_400_000 } }
        #expect(UsageStore(engine: store(early)).cards.first?.creditsRunShort == true)
        #expect(UsageStore(engine: store(late)).cards.first?.creditsRunShort == false)
    }

    @Test func `a cap forecast marks the card as capping`() throws {
        let capping = try snapshot { work(&$0) { $0["pace"] = ["_tag": "CapAt", "at": 1_800_003_600_000.0] } }
        let card = try #require(UsageStore(engine: store(capping)).cards.first)
        #expect(card.willCap)
        #expect(card.fiveHourCapAt == date(1_800_003_600_000))
        #expect(UsageStore(engine: store(try snapshot())).cards.first?.willCap == false)
    }

    @Test func `failed reads keep their numbers as stale, or offline, with the time they're from`() throws {
        let offline = try snapshot { work(&$0) { $0["state"] = ["_tag": "Stale", "problem": ["kind": "offline", "status": NSNull()]] } }
        let usage = UsageStore(engine: store(offline))
        #expect(usage.cards.first?.freshness == .offline(since: date(1_800_000_000_000)))
        #expect(usage.offlineSince == date(1_800_000_000_000))

        let server = try snapshot { work(&$0) { $0["state"] = ["_tag": "Stale", "problem": ["kind": "server", "status": 429]] } }
        let stale = UsageStore(engine: store(server))
        #expect(stale.cards.first?.freshness == .stale(.server(429), since: date(1_800_000_000_000)))
        #expect(stale.offlineSince == nil)
    }
}

@MainActor @Suite struct `Alert settings` {
    @Test func `the engine's mode and percent map to one choice`() {
        #expect(AlertChoice(mode: "off", at: 80) == .off)
        #expect(AlertChoice(mode: "willCap", at: 80) == .willCap)
        #expect(AlertChoice(mode: "threshold", at: 90) == .threshold(90))
        #expect(!AlertChoice.off.isOn)
        #expect(!MenuBarStyle.nextCap.usesAccount)
    }

    @Test func `cmd logs say why they can't be read`() throws {
        let denied = try snapshot { $0["cmdLogs"] = ["state": "denied", "path": "/home/me/.commandcode/projects"] }
        #expect(ModelUsageStore(engine: store(denied)).logs == .denied(path: "/home/me/.commandcode/projects"))
        let first = try snapshot { $0["lastRefresh"] = NSNull() }
        #expect(ModelUsageStore(engine: store(first)).logs == .firstLoad)
        #expect(ModelUsageStore(engine: store(try snapshot())).logs == .ok)
    }
}
