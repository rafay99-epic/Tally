import AppKit

// Menu bar only: no Dock icon, no main window. Info.plist also sets LSUIElement.
// Follows the Mac's light or dark appearance, like every native app.
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
