import AppKit
import SwiftUI
import TallyState
import TallyUI

/// Opens the onboarding and Accounts windows, one of each, reused while open.
@MainActor
final class WindowController {
    private let accounts: AccountStore
    private let usage: UsageStore
    private let loginItem: LoginItem
    private var onboarding: NSWindow?
    private var accountsWindow: NSWindow?

    init(accounts: AccountStore, usage: UsageStore, loginItem: LoginItem) {
        self.accounts = accounts
        self.usage = usage
        self.loginItem = loginItem
    }

    /// Onboarding when there are no accounts yet, the Accounts window otherwise.
    func showAccountsOrOnboarding() {
        accounts.accounts.isEmpty ? showOnboarding() : showAccounts()
    }

    func showOnboarding() {
        // A closed onboarding window is rebuilt so it starts again at the welcome step.
        if onboarding?.isVisible != true {
            let view = OnboardingView(accounts: accounts, usage: usage) { [weak self] in
                self?.onboarding?.close()
            }
            onboarding = window("Welcome to Tally", view.environment(usage))
        }
        present(onboarding)
    }

    func showAccounts() {
        if accountsWindow == nil {
            let view = AccountsView()
                .environment(accounts)
                .environment(usage)
                .environment(loginItem)
            accountsWindow = window("Accounts", view)
        }
        present(accountsWindow)
    }

    /// Vitals-style window: content runs under a transparent title bar, so the view's own header
    /// sits beside the traffic lights. The title stays for the Window menu and accessibility.
    private func window(_ title: String, _ view: some View) -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = title
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }

    /// A menu bar app has to activate itself, or its windows open behind the frontmost app.
    private func present(_ window: NSWindow?) {
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }
}
