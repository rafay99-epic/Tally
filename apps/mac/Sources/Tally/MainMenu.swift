import AppKit
import TallyUI

/// The app's main menu. A menu bar app has no visible menu bar of its own, but AppKit still
/// routes key equivalents through `NSApp.mainMenu` whenever Tally is active: in the usage panel,
/// Settings, History and onboarding. Without it ⌘Q, ⌘W and even ⌘V in the key field do nothing.
/// No Minimize: Tally's windows have no minimize button.
@MainActor
enum MainMenu {
    /// `target` answers the Tally-specific items: `showAbout:`, `checkForUpdates:`,
    /// `showSettings:`, `showHistory:` and `checkNow:`.
    static func make(target: AnyObject) -> NSMenu {
        let name = AppInfo.name
        let menu = NSMenu()

        let app = submenu(of: menu, name)
        app.addItem(item("About \(name)", #selector(AppDelegate.showAbout(_:)), target: target))
        if AppInfo.receivesUpdates {
            app.addItem(item("Check for Updates…", #selector(AppDelegate.checkForUpdates(_:)), target: target))
        }
        app.addItem(.separator())
        app.addItem(item("Settings…", #selector(AppDelegate.showSettings(_:)), ",", target: target))
        app.addItem(item("History…", #selector(AppDelegate.showHistory(_:)), "y", target: target))
        app.addItem(item("Check Usage Now", #selector(AppDelegate.checkNow(_:)), "r", target: target))
        app.addItem(.separator())
        app.addItem(item("Hide \(name)", #selector(NSApplication.hide(_:)), "h"))
        let others = item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h")
        others.keyEquivalentModifierMask = [.command, .option]
        app.addItem(others)
        app.addItem(item("Show All", #selector(NSApplication.unhideAllApplications(_:))))
        app.addItem(.separator())
        app.addItem(item("Quit \(name)", #selector(NSApplication.terminate(_:)), "q"))

        // Standard text editing for the key field and account names, sent to the first responder.
        let edit = submenu(of: menu, "Edit")
        edit.addItem(item("Undo", Selector(("undo:")), "z"))
        let redo = item("Redo", Selector(("redo:")), "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(redo)
        edit.addItem(.separator())
        edit.addItem(item("Cut", #selector(NSText.cut(_:)), "x"))
        edit.addItem(item("Copy", #selector(NSText.copy(_:)), "c"))
        edit.addItem(item("Paste", #selector(NSText.paste(_:)), "v"))
        edit.addItem(item("Select All", #selector(NSText.selectAll(_:)), "a"))

        let window = submenu(of: menu, "Window")
        window.addItem(item("Close", #selector(NSWindow.performClose(_:)), "w"))
        NSApp.windowsMenu = window

        return menu
    }

    private static func submenu(of menu: NSMenu, _ title: String) -> NSMenu {
        let sub = NSMenu(title: title)
        let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        holder.submenu = sub
        menu.addItem(holder)
        return sub
    }

    private static func item(_ title: String, _ action: Selector, _ key: String = "", target: AnyObject? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = target
        return item
    }
}
