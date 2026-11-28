import Foundation
import Observation
import TallyModels
import TallyServices

/// Paste a key, validate it against Command Code, save it. Drives onboarding, "Add account"
/// and "Replace key". A key is only saved after it returns usage.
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
    /// The key `cmd login` saved, read once. Whether it still works is up to `submit`.
    public let cliKey: String?

    private let accounts: AccountStore
    private let usage: UsageStore

    public init(mode: Mode = .add, accounts: AccountStore, usage: UsageStore) {
        self.mode = mode
        self.accounts = accounts
        self.usage = usage
        cliKey = mode == .add ? CLILogin.savedKey() : nil
    }

    public var canSubmit: Bool {
        phase != .validating && key.trimmingCharacters(in: .whitespacesAndNewlines).count > 8
    }

    public func submit() async {
        guard canSubmit else { return }
        phase = .validating
        let reading: (Usage, PlanInfo?)
        do {
            reading = try await usage.probe(key: key)
        } catch {
            phase = .failed(error == .revoked ? "Command Code rejected this key." : error.message)
            return
        }
        let (snapshot, plan) = reading
        do {
            let account: Account
            switch mode {
            case .add:
                let name = label.trimmingCharacters(in: .whitespacesAndNewlines)
                account = try accounts.add(key: key, label: name.isEmpty ? accounts.defaultLabel(for: plan?.plan ?? .free) : name)
            case .replace(let id):
                try accounts.replaceKey(id, with: key)
                guard let updated = accounts.accounts.first(where: { $0.id == id }) else {
                    phase = .failed("This account was removed.")
                    return
                }
                account = updated
            }
            usage.seed(account.id, usage: snapshot, plan: plan)
            key = ""
            label = ""
            phase = .saved(account)
        } catch {
            phase = .failed(error == .duplicate ? "This key is already added." : "Could not save the key to the Keychain.")
        }
    }

    /// Back to an empty form, for "Add another".
    public func reset() {
        key = ""
        label = ""
        phase = .editing
    }
}
