import Carbon.HIToolbox
import Foundation

/// The global shortcut that opens the panel, from the engine's `settings.hotkey` preset.
/// Carbon's `RegisterEventHotKey` works without Accessibility permission, unlike event monitors.
@MainActor
final class HotKey {
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private var current = "off"

    /// Carbon calls back through a C function pointer, which can't capture; the one action lives here.
    nonisolated(unsafe) private static var action: (@MainActor () -> Void)?

    init(action: @escaping @MainActor () -> Void) {
        Self.action = action
    }

    /// Registers the preset's shortcut, replacing the previous one. "off" or an unknown preset clears it.
    func set(_ preset: String) {
        guard preset != current else { return }
        current = preset
        if let ref { UnregisterEventHotKey(ref) }
        ref = nil
        guard let (key, modifiers) = Self.combo(for: preset) else { return }
        if handler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { HotKey.action?() } }
                return noErr
            }, 1, &spec, nil, &handler)
        }
        let id = EventHotKeyID(signature: OSType(0x544C_4C59), id: 1)  // "TLLY"
        RegisterEventHotKey(UInt32(key), UInt32(modifiers), id, GetApplicationEventTarget(), 0, &ref)
    }

    private static func combo(for preset: String) -> (Int, Int)? {
        switch preset {
        case "optionCommandT": (kVK_ANSI_T, optionKey | cmdKey)
        case "controlOptionT": (kVK_ANSI_T, controlKey | optionKey)
        case "shiftCommandT": (kVK_ANSI_T, shiftKey | cmdKey)
        default: nil
        }
    }
}
