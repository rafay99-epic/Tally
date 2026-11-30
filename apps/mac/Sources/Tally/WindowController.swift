import AppKit
import SwiftUI
import TallyState
import TallyUI

/// Opens the onboarding, Settings and History windows, one of each, reused while open.
///
/// Tally lives in the menu bar, but while one of its windows is open it also shows in the Dock
/// and the app switcher (⌘-Tab), like other menu bar apps with settings. Closing the last window,
/// About included, takes it out again.
@MainActor
final class WindowController: NSObject {
    private let accounts: AccountStore
    private let usage: UsageStore
    private let loginItem: LoginItem
    private let updater: Updater
    private let history: HistoryStore
    private let notifications: NotificationPermission
    private var onboarding: NSWindow?
    private var settings: NSWindow?
    private var historyWindow: NSWindow?

    init(accounts: AccountStore, usage: UsageStore, loginItem: LoginItem, updater: Updater, history: HistoryStore,
         notifications: NotificationPermission) {
        self.accounts = accounts
        self.usage = usage
        self.loginItem = loginItem
        self.updater = updater
        self.history = history
        self.notifications = notifications
        super.init()
        // Every window, not just ours: the About panel is AppKit's and has no delegate we set.
        NotificationCenter.default.addObserver(self, selector: #selector(windowWillClose(_:)),
                                               name: NSWindow.willCloseNotification, object: nil)
    }

    /// Onboarding when there are no accounts yet, Settings otherwise.
    func showSettingsOrOnboarding() {
        accounts.accounts.isEmpty ? showOnboarding() : showSettings()
    }

    func showOnboarding() {
        // A closed onboarding window is rebuilt so it starts again at the welcome step.
        let isNew = onboarding?.isVisible != true
        if isNew {
            let view = OnboardingView(accounts: accounts, usage: usage, appIcon: appIcon) { [weak self] in
                self?.onboarding?.close()
            }
            onboarding = window("Welcome to \(AppInfo.name)", view.environment(usage))
        }
        present(onboarding, center: isNew)
    }

    func showSettings() {
        let isNew = settings == nil
        if isNew {
            let view = SettingsView(appIcon: appIcon)
                .environment(accounts)
                .environment(usage)
                .environment(loginItem)
                .environment(updater)
                .environment(notifications)
            settings = window("\(AppInfo.name) Settings", view)
        }
        present(settings, center: isNew)
    }

    /// The History window, scoped to one account or all of them (nil). Reused while open, so a
    /// second call only changes the scope.
    func showHistory(account: UUID? = nil) {
        history.scope = account
        let isNew = historyWindow == nil
        if isNew {
            let actions = HistoryActions(
                copy: { text in
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                },
                updateKey: { [weak self] in self?.showSettings() }
            )
            let host = NSHostingController(rootView: HistoryView(store: history, actions: actions))
            host.sizingOptions = .preferredContentSize
            // A native unified toolbar: SwiftUI's .toolbar lands on this window.
            // The title stays for the Window menu and accessibility; the toolbar draws its own first.
            host.sceneBridgingOptions = [.toolbars]
            let window = NSWindow(contentViewController: host)
            window.title = "Usage history"
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.toolbarStyle = .unified
            window.titleVisibility = .hidden
            window.isReleasedWhenClosed = false
            historyWindow = window
        }
        present(historyWindow, center: isNew)
    }

    private var appIcon: Image { Image(nsImage: NSApp.applicationIconImage) }

    /// Vitals-style window: content runs under a transparent title bar, so the view's own header
    /// sits beside the traffic lights. The title stays for the Window menu and accessibility.
    /// The window takes the height its content asks for.
    private func window(_ title: String, _ view: some View) -> NSWindow {
        let host = NSHostingController(rootView: view)
        host.sizingOptions = .preferredContentSize
        let window = NSWindow(contentViewController: host)
        window.title = title
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        return window
    }

    /// A menu bar app has to activate itself, or its windows open behind the frontmost app.
    /// A new window is centered once it's on screen: SwiftUI sizes it on the first layout, and a
    /// window that grows keeps its top edge, so centering it before that left a tall one
    /// (Settings) running off the bottom of the screen.
    private func present(_ window: NSWindow?, center: Bool = false) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
        if center, let window {
            DispatchQueue.main.async { window.center() }
        }
    }

    /// The last window closing takes Tally out of the Dock and hands focus back to the app the
    /// user came from, so keystrokes don't land in a menu bar app with nothing on screen.
    @objc private func windowWillClose(_ notification: Notification) {
        // The panel and the status item are untitled; sheets close over a window that stays.
        guard let closing = notification.object as? NSWindow, closing.styleMask.contains(.titled),
              closing.sheetParent == nil, !NSApp.hasTitledWindow(except: closing) else { return }
        NSApp.setActivationPolicy(.accessory)
        NSApp.hide(nil)
    }
}

extension NSApplication {
    /// Whether a titled window (Settings, onboarding, About) other than `closing` is on screen.
    /// The status item and the usage panel are untitled, so they never count.
    func hasTitledWindow(except closing: NSWindow? = nil) -> Bool {
        windows.contains { $0 !== closing && $0.isVisible && $0.styleMask.contains(.titled) }
    }
}
