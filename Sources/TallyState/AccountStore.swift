import Foundation
import Observation
import TallyModels
import TallyServices

/// The user's accounts: order, labels, on/off, which one the menu bar shows.
/// Keys go to the Keychain; everything else to defaults. Does no networking.
@MainActor @Observable
public final class AccountStore {
    public enum AddError: Error, Hashable {
        case duplicate
        case keychain
    }

    public private(set) var accounts: [Account]
    /// The account the menu bar label shows. Falls back to the first enabled account.
    public var focusedID: UUID? {
        didSet { prefs.focusedAccount = focusedID }
    }

    private let keys: any KeyStoring
    private let prefs: PreferencesStore

    public init(keys: any KeyStoring, prefs: PreferencesStore) {
        self.keys = keys
        self.prefs = prefs
        accounts = prefs.accounts
        focusedID = prefs.focusedAccount
    }

    public var enabled: [Account] { accounts.filter(\.isEnabled) }

    public var focused: Account? { enabled.first { $0.id == focusedID } ?? enabled.first }

    /// Saves a key that has already been validated. The first account becomes the focused one.
    @discardableResult
    public func add(key: String, label: String) throws(AddError) -> Account {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let fingerprint = KeyHint.fingerprint(of: key)
        guard !accounts.contains(where: { $0.keyFingerprint == fingerprint }) else { throw .duplicate }
        let account = Account(label: label, keyHint: KeyHint.hint(for: key), keyFingerprint: fingerprint)
        do { try keys.save(key, for: account.id) } catch { throw .keychain }
        accounts.append(account)
        if focusedID == nil { focusedID = account.id }
        persist()
        return account
    }

    /// Returns whether the key actually changed; pasting the same key again is a no-op.
    @discardableResult
    public func replaceKey(_ id: UUID, with key: String) throws(AddError) -> Bool {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let fingerprint = KeyHint.fingerprint(of: key)
        guard !accounts.contains(where: { $0.keyFingerprint == fingerprint && $0.id != id }) else { throw .duplicate }
        guard let index = accounts.firstIndex(where: { $0.id == id }) else { return false }
        guard accounts[index].keyFingerprint != fingerprint else { return false }
        do { try keys.save(key, for: id) } catch { throw .keychain }
        accounts[index].keyHint = KeyHint.hint(for: key)
        accounts[index].keyFingerprint = fingerprint
        persist()
        return true
    }

    public func rename(_ id: UUID, to label: String) {
        let label = label.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !label.isEmpty else { return }
        update(id) { $0.label = label }
    }

    public func setEnabled(_ id: UUID, _ isEnabled: Bool) {
        update(id) { $0.isEnabled = isEnabled }
    }

    /// Same contract as SwiftUI's `onMove`: `destination` is an index in the list before the move.
    public func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        let moving = source.map { accounts[$0] }
        var rest = accounts.enumerated().filter { !source.contains($0.offset) }.map(\.element)
        rest.insert(contentsOf: moving, at: destination - source.count { $0 < destination })
        accounts = rest
        persist()
    }

    /// Drag and drop: `id` takes `target`'s place. Dragging down lands after the target and
    /// dragging up lands before it, so every position, including the last, can be reached.
    public func move(_ id: UUID, onto target: UUID) {
        guard id != target, let from = accounts.firstIndex(where: { $0.id == id }),
              let to = accounts.firstIndex(where: { $0.id == target }) else { return }
        move(fromOffsets: [from], toOffset: from < to ? to + 1 : to)
    }

    /// Removes the account and deletes its key from the Keychain.
    public func remove(_ id: UUID) {
        accounts.removeAll { $0.id == id }
        keys.delete(for: id)
        if focusedID == id { focusedID = enabled.first?.id }
        persist()
    }

    /// "GOAT", or "GOAT 2" when that name is taken.
    public func defaultLabel(for plan: Plan) -> String {
        let taken = Set(accounts.map(\.label))
        guard taken.contains(plan.name) else { return plan.name }
        return (2...).lazy.map { "\(plan.name) \($0)" }.first { !taken.contains($0) }!
    }

    private func update(_ id: UUID, _ change: (inout Account) -> Void) {
        guard let index = accounts.firstIndex(where: { $0.id == id }) else { return }
        change(&accounts[index])
        persist()
    }

    private func persist() {
        prefs.accounts = accounts
    }
}
