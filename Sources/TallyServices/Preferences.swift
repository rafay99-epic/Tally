import Foundation
import TallyModels

/// Non-secret app data persisted in `UserDefaults`: the account list (without keys) and settings.
/// Takes a `UserDefaults` so tests can pass a throwaway suite.
public struct PreferencesStore: @unchecked Sendable {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    private enum Key {
        static let accounts = "accounts.v1"
        static let focusedAccount = "focusedAccount"
        static let refreshMinutes = "refreshMinutes"
        static let checkForUpdates = "checkForUpdates"
    }

    public var accounts: [Account] {
        get {
            guard let data = defaults.data(forKey: Key.accounts) else { return [] }
            return (try? JSONDecoder().decode([Account].self, from: data)) ?? []
        }
        nonmutating set { defaults.set(try? JSONEncoder().encode(newValue), forKey: Key.accounts) }
    }

    public var focusedAccount: UUID? {
        get { defaults.string(forKey: Key.focusedAccount).flatMap(UUID.init(uuidString:)) }
        nonmutating set { defaults.set(newValue?.uuidString, forKey: Key.focusedAccount) }
    }

    /// Minutes between automatic refreshes. Zero means unset.
    public var refreshMinutes: Int {
        get { defaults.integer(forKey: Key.refreshMinutes) }
        nonmutating set { defaults.set(newValue, forKey: Key.refreshMinutes) }
    }

    /// Whether Tally looks for new releases on its own. On until turned off.
    public var checkForUpdates: Bool {
        get { defaults.object(forKey: Key.checkForUpdates) as? Bool ?? true }
        nonmutating set { defaults.set(newValue, forKey: Key.checkForUpdates) }
    }
}
