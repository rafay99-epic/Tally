import AppKit

/// The general pasteboard, for "Copy key for cmd", "Copy diagnostics" and copied commands.
/// The one place the app's state layer writes to it, so the views stay free of AppKit.
@MainActor
public enum Pasteboard {
    public static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
