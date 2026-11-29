import Foundation
import Observation
import TallyModels
import TallyWire

/// Paste a key, have the engine validate and save it. Drives onboarding, "Add account" and
/// "Replace key". The engine only saves a key after Command Code returns usage for it.
@MainActor @Observable
public final class KeyFlow {
    public enum Mode: Hashable, Identifiable {
        case add
        case replace(UUID)
        public var id: Self { self }
    }

    public enum Phase: Hashable {
        case editing
        case validating
        case failed(String)
        case saved(Account)
    }

    public let mode: Mode
    public var key = "" {
        didSet { if case .failed = phase { phase = .editing } }
    }
    public var label = ""
    public private(set) var phase: Phase = .editing

    private let accounts: AccountStore
    private let usage: UsageStore

    public init(mode: Mode = .add, accounts: AccountStore, usage: UsageStore) {
        self.mode = mode
        self.accounts = accounts
        self.usage = usage
    }

    /// The `cmd login` key's hint (`user_…1234`) when there is one, for "Use my cmd login".
    /// The key itself stays with the engine.
    public var cmdLoginHint: String? {
        guard mode == .add, let login = usage.engine.snapshot?.cmdLogin, login.available else { return nil }
        return login.keyHint ?? "…"
    }

    public var canSubmit: Bool {
        phase != .validating && key.trimmingCharacters(in: .whitespacesAndNewlines).count > 8
    }

    public func submit() async {
        guard canSubmit else { return }
        phase = .validating
        let name = label.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            switch mode {
            case .add:
                struct Add: Encodable, Sendable { let key: String; let label: String? }
                let added: WireAccount = try await usage.engine.call("accounts.add", Add(key: key.trimmingCharacters(in: .whitespacesAndNewlines), label: name.isEmpty ? nil : name))
                finish(added.account)
            case .replace(let id):
                struct Replace: Encodable, Sendable { let id: String; let key: String }
                try await usage.engine.call("accounts.update", Replace(id: id.uuidString, key: key.trimmingCharacters(in: .whitespacesAndNewlines)))
                finish(accounts.accounts.first { $0.id == id })
            }
        } catch {
            phase = .failed(Self.message(for: error))
        }
    }

    /// Adds the key `cmd login` saved, read by the engine (Tally never writes the CLI's file).
    public func useCmdLogin() async {
        guard phase != .validating else { return }
        phase = .validating
        let name = label.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            struct Add: Encodable, Sendable { let label: String? }
            let added: WireAccount = try await usage.engine.call("accounts.addCmdLogin", Add(label: name.isEmpty ? nil : name))
            finish(added.account)
        } catch {
            phase = .failed(Self.message(for: error))
        }
    }

    private func finish(_ account: Account?) {
        guard let account else {
            phase = .failed("This account was removed.")
            return
        }
        key = ""
        label = ""
        phase = .saved(account)
    }

    /// What went wrong, and what to do next.
    static func message(for error: any Error) -> String {
        guard let rpc = error as? RpcError else { return "Something went wrong. Try again." }
        switch rpc.tag {
        case "KeyRejected": return message(for: rpc.problem.map(FetchError.init) ?? .unreadable)
        case "DuplicateKey": return "This key is already in Tally. Paste a key for a different account."
        case "SecretStoreError": return message(for: .keychain)
        case "NoCmdLogin": return "No cmd login found. Run `cmd login` in Terminal, or paste a key."
        default:
            if rpc == .disconnected { return "Tally's engine isn't running yet. Try again in a moment." }
            return "Something went wrong. Try again, and see Settings › Diagnostics if it keeps happening."
        }
    }

    static func message(for error: FetchError) -> String {
        switch error {
        case .revoked: "Command Code didn't accept this key. Check that you copied all of it, or create a new one in Command Code Studio."
        case .offline: "Can't reach Command Code. Check your internet connection and try again."
        case .server(let code): "Command Code had a problem (error \(code)). Try again in a minute."
        case .keychain: "Tally couldn't use your Keychain. Try again, and allow access if macOS asks."
        case .unreadable: "Command Code answered in a way Tally doesn't understand yet. Check for a Tally update."
        }
    }

    /// Back to an empty form, for "Add another".
    public func reset() {
        key = ""
        label = ""
        phase = .editing
    }
}
