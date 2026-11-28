import Foundation
import Testing
import TallyModels
@testable import TallyState

@MainActor @Suite struct `Accounts` {
    @Test func `the same key cannot be added twice`() throws {
        let h = Harness()
        try h.add("user_aaaaaaaaaaaa")
        #expect(throws: AccountStore.AddError.duplicate) { try h.add(" user_aaaaaaaaaaaa\n") }
    }

    @Test func `accounts survive a relaunch without their keys in defaults`() throws {
        let h = Harness()
        let a = try h.add("user_aaaaaaaaaaaa", label: "Personal")
        let reloaded = AccountStore(keys: h.keys, prefs: h.prefs)
        #expect(reloaded.accounts == [a])
        #expect(reloaded.focusedID == a.id)
        #expect(a.keyHint == "user_…aaaa")
    }

    @Test func `removing deletes the key and moves focus to the next enabled account`() throws {
        let h = Harness()
        let a = try h.add("user_aaaaaaaaaaaa", label: "A")
        let b = try h.add("user_bbbbbbbbbbbb", label: "B")
        h.accounts.remove(a.id)
        #expect(h.keys.key(for: a.id) == nil)
        #expect(h.keys.count == 1)
        #expect(h.accounts.focused == b)
    }

    @Test func `moving follows SwiftUI onMove offsets`() throws {
        let h = Harness()
        for label in ["A", "B", "C"] { try h.add("user_\(label)aaaaaaaaaaa", label: label) }
        h.accounts.move(fromOffsets: [0], toOffset: 3)
        #expect(h.accounts.accounts.map(\.label) == ["B", "C", "A"])
        h.accounts.move(fromOffsets: [2], toOffset: 0)
        #expect(h.accounts.accounts.map(\.label) == ["A", "B", "C"])
    }

    @Test func `default labels number repeats of a plan name`() throws {
        let h = Harness()
        try h.add("user_aaaaaaaaaaaa", label: "GOAT")
        #expect(h.accounts.defaultLabel(for: goat.plan) == "GOAT 2")
        #expect(h.accounts.defaultLabel(for: .free) == "Free")
    }
}

@MainActor @Suite struct `Key flow` {
    @Test func `a working key is saved with a label from its plan and shows usage at once`() async {
        let h = Harness()
        h.api.setUsage("user_aaaaaaaaaaaa", .success(reading()))
        h.api.setPlan("user_aaaaaaaaaaaa", .success(goat))
        let flow = KeyFlow(accounts: h.accounts, usage: h.usage)
        flow.key = "user_aaaaaaaaaaaa"

        await flow.submit()

        guard case .saved(let account) = flow.phase else { Issue.record("not saved: \(flow.phase)"); return }
        #expect(account.label == "GOAT")
        #expect(h.keys.key(for: account.id) == "user_aaaaaaaaaaaa")
        #expect(h.usage.statuses[account.id] == .ready(reading()))
        #expect(flow.key.isEmpty)
    }

    @Test func `a rejected key is never saved`() async {
        let h = Harness()
        h.api.setUsage("user_aaaaaaaaaaaa", .failure(.revoked))
        let flow = KeyFlow(accounts: h.accounts, usage: h.usage)
        flow.key = "user_aaaaaaaaaaaa"

        await flow.submit()

        #expect(flow.phase == .failed("Command Code rejected this key."))
        #expect(h.accounts.accounts.isEmpty)
        #expect(h.keys.count == 0)
    }

    @Test func `replacing a key keeps the account and clears its revoked state`() async throws {
        let h = Harness()
        let a = try h.add("user_aaaaaaaaaaaa", label: "Work")
        h.api.setUsage("user_aaaaaaaaaaaa", .failure(.revoked))
        await h.usage.refresh()

        h.api.setUsage("user_cccccccccccc", .success(reading()))
        let flow = KeyFlow(mode: .replace(a.id), accounts: h.accounts, usage: h.usage)
        flow.key = "user_cccccccccccc"
        await flow.submit()

        #expect(flow.phase == .saved(h.accounts.accounts[0]))
        #expect(h.accounts.accounts.map(\.label) == ["Work"])
        #expect(h.keys.key(for: a.id) == "user_cccccccccccc")
        #expect(h.usage.statuses[a.id] == .ready(reading()))
    }
}
