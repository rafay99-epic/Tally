import AppKit
import SwiftUI
import TallyState
import TallyUI

/// The menu bar item. Left click opens the usage panel; right click picks the focused account.
///
/// The label is a template image plus plain text set straight on the button, redrawn only when
/// the summary changes. No SwiftUI and nothing animated in the bar: macOS re-renders a status
/// item on every change, so a moving label costs CPU even with every window closed.
@MainActor
final class StatusItemController: NSObject, NSPopoverDelegate {
    private let accounts: AccountStore
    private let usage: UsageStore
    private let models: ModelUsageStore
    private let updater: Updater
    private let windows: WindowController
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private lazy var popover = makePopover()

    init(accounts: AccountStore, usage: UsageStore, models: ModelUsageStore, updater: Updater, windows: WindowController) {
        self.accounts = accounts
        self.usage = usage
        self.models = models
        self.updater = updater
        self.windows = windows
        super.init()
        guard let button = item.button else { return }
        button.target = self
        button.action = #selector(clicked)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.imagePosition = .imageLeading
        button.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        render(usage.menuBarSummary)
        observeChanges(of: { usage.menuBarSummary }) { [weak self] in self?.render($0) }
    }

    /// Dev builds draw the ring and percentage in orange, so they never pass for the release.
    private let tint: NSColor? = AppInfo.isDev ? .systemOrange : nil

    private func render(_ summary: MenuBarSummary) {
        guard let button = item.button else { return }
        button.image = StatusIcon.image(for: summary, tint: tint)
        switch summary {
        case .idle:
            button.title = ""
            button.setAccessibilityLabel(AppInfo.name)
        case .revoked:
            button.title = ""
            button.setAccessibilityLabel("\(AppInfo.name), key revoked")
        case .fiveHour(let window):
            setTitle("\(window.percent)%")
            button.setAccessibilityLabel("\(AppInfo.name), \(window.percent)% of the 5 hour window used")
        }
    }

    private func setTitle(_ text: String) {
        guard let button = item.button else { return }
        guard let tint else { button.title = text; return }
        button.attributedTitle = NSAttributedString(string: text, attributes: [
            .font: button.font ?? .menuBarFont(ofSize: 0), .foregroundColor: tint,
        ])
    }

    @objc private func clicked() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showMenu()
        } else if popover.isShown {
            popover.performClose(nil)
        } else {
            showPanel()
        }
    }

    /// Opens the usage panel under the status item. Launching with `--show-panel` calls this once,
    /// so the panel can be checked without clicking.
    func showPanel() {
        guard let button = item.button else { return }
        // Active, so the main menu's shortcuts (⌘R, ⌘, and ⌘Q) reach the panel.
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        Task { await usage.refreshIfStale() }
        // Local logs are only read while someone is looking, and only the new lines.
        Task { await models.refresh() }
    }

    /// Settings (or onboarding with no accounts). The window opens before the panel closes, so
    /// `popoverDidClose` sees it and keeps Tally active.
    func openSettings() {
        windows.showSettingsOrOnboarding()
        if popover.isShown { popover.performClose(nil) }
    }

    /// Opening the panel activated Tally. With no window of its own open, hand focus back to
    /// the app that had it, or keystrokes would go nowhere until the next click.
    func popoverDidClose(_ notification: Notification) {
        if !NSApp.hasTitledWindow() { NSApp.hide(nil) }
    }

    private func makePopover() -> NSPopover {
        let panel = UsagePanel(
            openAccounts: { [weak self] in self?.openSettings() },
            quit: { NSApp.terminate(nil) }
        )
        .environment(accounts)
        .environment(usage)
        .environment(models)
        .environment(updater)
        let host = NSHostingController(rootView: panel)
        host.sizingOptions = .preferredContentSize
        let popover = NSPopover()
        popover.contentViewController = host
        popover.behavior = .transient
        popover.delegate = self
        return popover
    }

    // MARK: Right-click menu

    private func showMenu() {
        let menu = NSMenu()
        for account in accounts.enabled {
            let entry = NSMenuItem(title: account.label, action: #selector(focus(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = account.id
            entry.state = accounts.focused?.id == account.id ? .on : .off
            menu.addItem(entry)
        }
        if !accounts.enabled.isEmpty { menu.addItem(.separator()) }
        if let release = updater.available {
            menu.addItem(action("Install Tally \(release.version)", #selector(installUpdate), key: ""))
        }
        menu.addItem(action("Check Usage Now", #selector(refresh), key: "r"))
        menu.addItem(action(accounts.accounts.isEmpty ? "Add Account…" : "Settings…", #selector(openAccounts), key: ","))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit \(AppInfo.name)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        // Attach only for this click so a left click keeps opening the panel.
        item.menu = menu
        item.button?.performClick(nil)
        item.menu = nil
    }

    private func action(_ title: String, _ selector: Selector, key: String) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: selector, keyEquivalent: key)
        entry.target = self
        return entry
    }

    @objc private func focus(_ sender: NSMenuItem) {
        accounts.focusedID = sender.representedObject as? UUID
    }

    @objc private func refresh() {
        Task { await usage.refresh() }
    }

    @objc private func installUpdate() {
        Task { await updater.install() }
    }

    @objc private func openAccounts() {
        openSettings()
    }
}
