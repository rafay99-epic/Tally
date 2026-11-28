import AppKit

// Menu bar only: no Dock icon, no main window. Info.plist also sets LSUIElement.
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.appearance = NSAppearance(named: .darkAqua)
app.run()
