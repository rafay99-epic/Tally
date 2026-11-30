import Foundation
import TallyModels
import TallyServices
import TallyWire

/// One-time move of v0.5's accounts to the engine: their keys (Keychain items this app owns),
/// labels, order, focus, refresh interval and 5 hour history. The old Keychain items are deleted
/// only after the engine confirms; a failed import is retried on the next connect.
@MainActor
public struct LegacyImport {
    private let prefs: PreferencesStore
    private let keys: any KeyStoring
    private let history: any HistoryStoring
    private let log: AppLog

    public init(prefs: PreferencesStore, keys: any KeyStoring, history: any HistoryStoring, log: AppLog) {
        self.prefs = prefs
        self.keys = keys
        self.history = history
        self.log = log
    }

    public func run(_ client: RpcClient) async {
        guard !prefs.engineImported else { return }
        let old = prefs.accounts
        guard !old.isEmpty else {
            prefs.engineImported = true
            return
        }
        var accounts: [LegacyAccount] = []
        // Refused reads only. No item at all means it was already moved (or never saved).
        var unreadable = 0
        for account in old {
            do {
                guard let key = try keys.key(for: account.id) else { continue }
                accounts.append(LegacyAccount(id: account.id.uuidString, label: account.label, enabled: account.isEnabled, key: key))
            } catch {
                unreadable += 1
            }
        }
        var samples: [String: [LegacySample]] = [:]
        for (id, readings) in history.load() {
            samples[id.uuidString] = readings.map {
                LegacySample(at: $0.at.timeIntervalSince1970 * 1000, used: $0.used, cap: $0.cap, resetsAt: $0.resetsAt.map { $0.timeIntervalSince1970 * 1000 })
            }
        }
        struct Payload: Encodable, Sendable {
            let accounts: [LegacyAccount]
            let focused: String?
            let refreshMinutes: Int?
            let history: [String: [LegacySample]]
        }
        let payload = Payload(
            accounts: accounts,
            focused: prefs.focusedAccount?.uuidString,
            refreshMinutes: prefs.refreshMinutes == 0 ? nil : prefs.refreshMinutes,
            history: samples
        )
        do {
            let result: ImportResult = try await client.call("accounts.importLegacy", payload)
            for account in accounts {
                if let id = UUID(uuidString: account.id) { keys.delete(for: id) }
            }
            // Keys the Keychain wouldn't give up this time stay in their old items; try again on
            // the next connect rather than strand those accounts.
            if unreadable == 0 { prefs.engineImported = true }
            log.info("import", "v0.5 accounts moved to the engine", ["imported": result.imported, "skipped": result.skipped, "unreadable": unreadable])
        } catch {
            log.error("import", "v0.5 import failed, will retry", ["error": "\(error)", "accounts": accounts.count])
        }
    }
}
