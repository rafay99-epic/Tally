import AppKit
import TallyServices
import TallyState

/// Builds the object graph once and wires it to AppKit. The only place live services are created.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let accounts: AccountStore
    private let usage: UsageStore
    private let loginItem = LoginItem()
    private lazy var windows = WindowController(accounts: accounts, usage: usage, loginItem: loginItem)
    private var statusItem: StatusItemController?
    private var wakeObserver: NSObjectProtocol?

    override init() {
        let keys = Keychain()
        let prefs = PreferencesStore()
        accounts = AccountStore(keys: keys, prefs: prefs)
        usage = UsageStore(accounts: accounts, fetcher: CommandCodeAPI(), keys: keys, prefs: prefs)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Created after launch: a status item made while NSApplication is still starting
        // can end up with a zero-height window.
        statusItem = StatusItemController(accounts: accounts, usage: usage, windows: windows)
        usage.start()

        // The loop's sleep does not count time the Mac spent asleep, so read fresh numbers on wake.
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.usage.start() }
        }

        if accounts.accounts.isEmpty { windows.showOnboarding() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        accounts.accounts.isEmpty ? windows.showOnboarding() : windows.showAccounts()
        return false
    }
}
