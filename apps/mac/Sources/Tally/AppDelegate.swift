import AppKit
import TallyServices
import TallyState
import TallyUI
import TallyWire

/// Builds the object graph once and wires it to AppKit. The only place live objects are created.
///
/// Usage data comes from the engine (`tally serve`, bundled at `Contents/Helpers/tally`), which
/// `EngineHost` starts as a child or attaches to when one is already running.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let engine: EngineStore
    private let accounts: AccountStore
    private let usage: UsageStore
    private let models: ModelUsageStore
    private let history: HistoryStore
    private let widgets: WidgetWriter
    private let loginItem = LoginItem()
    private let notifications = NotificationPermission()
    private let updater: Updater
    private lazy var windows = WindowController(accounts: accounts, usage: usage, loginItem: loginItem, updater: updater, history: history,
                                                   notifications: notifications)
    private var statusItem: StatusItemController?
    private lazy var alerts = AlertNotifier(log: engine.log)
    private var sleepObservers: [NSObjectProtocol] = []

    override init() {
        let prefs = PreferencesStore()
        let bundleID = Bundle.main.bundleIdentifier ?? "com.syntaxlabtechnology.tally"
        let dataDir = URL.applicationSupportDirectory.appending(path: bundleID)
        let log = AppLog(dataDir: dataDir, version: AppInfo.version)
        let env = ProcessInfo.processInfo.environment
        let binary = env["TALLY_ENGINE_PATH"].map { URL(filePath: $0) }
            ?? Bundle.main.bundleURL.appending(path: "Contents/Helpers/tally")
        let host = EngineHost(
            config: .init(binary: binary, channel: AppInfo.isDev ? "dev" : "stable", dataDir: dataDir,
                          version: AppInfo.version, attachOnly: env["TALLY_ENGINE"] == "attach"),
            log: log
        )
        let legacy = LegacyImport(prefs: prefs, keys: Keychain(), history: HistoryFile(), log: log)
        engine = EngineStore(host: host, log: log, onConnect: { client in await legacy.run(client) })
        accounts = AccountStore(engine: engine)
        usage = UsageStore(engine: engine)
        models = ModelUsageStore(engine: engine)
        history = HistoryStore(engine: engine)
        // widget.json for the widget extension, in the app group build.sh stamps into Info.plist.
        widgets = WidgetWriter(engine: engine, group: Bundle.main.object(forInfoDictionaryKey: "TallyAppGroup") as? String)
        log.info("app", "launched", ["version": AppInfo.version, "channel": AppInfo.isDev ? "dev" : "stable", "engine": binary.path])
        // Release builds only: dev builds and `swift run` have no published version to move to.
        updater = Updater(
            provider: GitHubUpdates(), prefs: prefs, currentVersion: AppInfo.version,
            isEnabled: AppInfo.receivesUpdates, bundle: Bundle.main.bundleURL,
            relaunch: Self.relaunch
        )
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MainMenu.make(target: self)
        // Created after launch: a status item made while NSApplication is still starting
        // can end up with a zero-height window.
        statusItem = StatusItemController(accounts: accounts, usage: usage, models: models, updater: updater, windows: windows)
        engine.onEvent = { [weak self] event in self?.alerts.handle(event) }
        engine.start()
        widgets.start()
        // Settings live in the engine, so the alert permission follows its snapshot.
        observeChanges(of: { [engine] in engine.snapshot.map { $0.settings.alertMode != "off" || $0.settings.alertRevoked } ?? false }) { [weak self] in
            self?.alerts.alertsChanged(enabled: $0)
        }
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
        } else {
            // Onboarding only once the engine has answered: until then "no accounts" is unknown.
            Task { [weak self] in
                for _ in 0..<50 {
                    guard let self else { return }
                    if self.engine.snapshot != nil {
                        if self.accounts.accounts.isEmpty { self.windows.showOnboarding() }
                        return
                    }
                    try? await Task.sleep(for: .milliseconds(200))
                }
            }
        }
    }

    // The child engine holds our stdin pipe, and exiting closes it, which stops the engine, so
    // quitting needs no engine work. The one thing done here is a small file write: the widgets
    // switch to "Tally isn't running" instead of waiting out their silence window.
    func applicationWillTerminate(_ notification: Notification) {
        widgets.stop()
    }

    /// `tally open` (and `tally-dev://open`) opens the usage panel.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard urls.contains(where: { $0.host() == "open" || $0.path() == "open" }) else { return }
        statusItem?.showPanel()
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

    /// ⌘Y: History for all accounts.
    @objc func showHistory(_ sender: Any?) {
        windows.showHistory()
    }

    @objc func checkNow(_ sender: Any?) {
        Task { await usage.refresh() }
    }

    /// Opens Settings, where the Updates card shows the result.
    @objc func checkForUpdates(_ sender: Any?) {
        statusItem?.openSettings()
        Task { await updater.check() }
    }

    /// Opens the freshly installed copy a moment after this one quits. Returns false, and keeps
    /// Tally running, if the opener can't start, rather than quitting with nothing to come back.
    private static func relaunch() -> Bool {
        let opener = Process()
        opener.executableURL = URL(fileURLWithPath: "/bin/zsh")
        // The path goes in as $0, never into the script, so a quote in it can't inject.
        opener.arguments = ["-c", "sleep 1; exec /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        guard (try? opener.run()) != nil else { return false }
        NSApp.terminate(nil)
        return true
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        windows.showSettingsOrOnboarding()
        return false
    }
}
