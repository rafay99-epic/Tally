import AppKit
import SwiftUI
import TallyState
import TallyUI

/// Opens the onboarding and Settings windows, one of each, reused while open.
///
/// Tally lives in the menu bar, but while one of its windows is open it also shows in the Dock
/// and the app switcher (⌘-Tab), like other menu bar apps with settings. Closing the last window
/// takes it out again.
@MainActor
final class WindowController: NSObject, NSWindowDelegate {
    private let accounts: AccountStore
    private let usage: UsageStore
    private let loginItem: LoginItem
    private var onboarding: NSWindow?
    private var settings: NSWindow?

    init(accounts: AccountStore, usage: UsageStore, loginItem: LoginItem) {
        self.accounts = accounts
        self.usage = usage
        self.loginItem = loginItem
    }

    /// Onboarding when there are no accounts yet, Settings otherwise.
    func showSettingsOrOnboarding() {
        accounts.accounts.isEmpty ? showOnboarding() : showSettings()
    }

    func showOnboarding() {
        // A closed onboarding window is rebuilt so it starts again at the welcome step.
        if onboarding?.isVisible != true {
            let view = OnboardingView(accounts: accounts, usage: usage, appIcon: appIcon) { [weak self] in
                self?.onboarding?.close()
            }
            onboarding = window("Welcome to \(AppInfo.name)", view.environment(usage))
        }
        present(onboarding)
    }

    func showSettings() {
        if settings == nil {
            let view = SettingsView(appIcon: appIcon)
                .environment(accounts)
                .environment(usage)
                .environment(loginItem)
            settings = window("\(AppInfo.name) Settings", view)
        }
        present(settings)
    }

    /// Whether onboarding or Settings is on screen.
    var hasOpenWindow: Bool { [onboarding, settings].contains { $0?.isVisible == true } }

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
        window.delegate = self
        window.center()
        return window
    }

    /// A menu bar app has to activate itself, or its windows open behind the frontmost app.
    private func present(_ window: NSWindow?) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        let closing = notification.object as? NSWindow
        let stillOpen = [onboarding, settings].contains { $0 !== closing && $0?.isVisible == true }
        if !stillOpen { NSApp.setActivationPolicy(.accessory) }
    }
}
