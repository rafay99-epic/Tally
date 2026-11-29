import Observation
import ServiceManagement

/// "Launch at login", backed by `SMAppService.mainApp`. macOS may need the user to approve it
/// in System Settings, so `isEnabled` re-reads the real status after every change.
@MainActor @Observable
public final class LoginItem {
    public private(set) var isEnabled = SMAppService.mainApp.status == .enabled
    public private(set) var error: String?

    public init() {}

    public func set(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        isEnabled = SMAppService.mainApp.status == .enabled
    }
}
