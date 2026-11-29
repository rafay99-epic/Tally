import AppKit
import TallyServices
import TallyState
import TallyUI

/// Builds the object graph once and wires it to AppKit. The only place live services are created.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let accounts: AccountStore
    private let usage: UsageStore
    private let models = ModelUsageStore()
    private let loginItem = LoginItem()
    private let updater: Updater
    private lazy var windows = WindowController(accounts: accounts, usage: usage, loginItem: loginItem, updater: updater)
    private var statusItem: StatusItemController?
    private var sleepObservers: [NSObjectProtocol] = []

    override init() {
        let keys = Keychain()
        let prefs = PreferencesStore()
        accounts = AccountStore(keys: keys, prefs: prefs)
        usage = UsageStore(accounts: accounts, fetcher: CommandCodeAPI(), keys: keys, prefs: prefs, history: HistoryFile())
        // Release builds only: dev builds and `swift run` have no published version to move to.
        updater = Updater(
            provider: GitHubUpdates(), prefs: prefs, currentVersion: AppInfo.version,
            isEnabled: !AppInfo.isDev && !AppInfo.version.isEmpty, bundle: Bundle.main.bundleURL,
            relaunch: Self.relaunch
        )
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MainMenu.make(target: self)
        // Created after launch: a status item made while NSApplication is still starting
        // can end up with a zero-height window.
        statusItem = StatusItemController(accounts: accounts, usage: usage, models: models, updater: updater, windows: windows)
        usage.start()
        updater.start()

        // No polling while the Mac sleeps. On wake, give Wi-Fi a few seconds to reconnect before
        // the first read, or every account would come back "Offline" until the next tick.
        let center = NSWorkspace.shared.notificationCenter
        sleepObservers = [
            center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.usage.stop() }
            },
            center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.resumeAfterWake() }
            },
        ]

        if CommandLine.arguments.contains("--show-panel") {
            // Give the status item a moment to get its window before anchoring the popover to it.
            Task { [weak self] in
                try? await Task.sleep(for: .seconds(1))
                self?.statusItem?.showPanel()
            }
        } else if CommandLine.arguments.contains("--show-settings") {
            windows.showSettings()
        } else if accounts.accounts.isEmpty {
            windows.showOnboarding()
        }
    }

    private func resumeAfterWake() {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            self?.usage.start()
        }
    }

    // MARK: Main menu

    @objc func showAbout(_ sender: Any?) {
        NSApp.activate()
        // Shows "Version 0.3", or "Version 0.3-dev (main@1a2b3c4)" on a dev build.
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationVersion: AppInfo.version,
            .version: AppInfo.buildInfo ?? "",
        ])
    }

    @objc func showSettings(_ sender: Any?) {
        statusItem?.openSettings()
    }

    @objc func checkNow(_ sender: Any?) {
        Task { await usage.refresh() }
    }

    /// Opens Settings, where the Updates card shows the result.
    @objc func checkForUpdates(_ sender: Any?) {
        statusItem?.openSettings()
        Task { await updater.check() }
    }

    /// Opens the freshly installed copy a moment after this one quits. If the opener can't start,
    /// Tally keeps running instead of quitting with nothing to come back; the new version loads
    /// at the next launch.
    private static func relaunch() {
        let opener = Process()
        opener.executableURL = URL(fileURLWithPath: "/bin/zsh")
        // The path goes in as $0, never into the script, so a quote in it can't inject.
        opener.arguments = ["-c", "sleep 1; exec /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        guard (try? opener.run()) != nil else { return }
        NSApp.terminate(nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        windows.showSettingsOrOnboarding()
        return false
    }
}
