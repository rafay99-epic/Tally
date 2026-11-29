import Foundation
import Observation
import UserNotifications

/// Whether macOS lets Tally post the engine's alerts, for Settings' Alerts card. Read again each
/// time Settings appears, because the user changes it in System Settings.
@MainActor @Observable
public final class NotificationPermission {
    public enum Status: Hashable, Sendable {
        case unknown
        /// Tally hasn't asked yet; it asks when an alert is first turned on.
        case notAsked
        case denied
        /// `banners` is false for persistent alerts.
        case allowed(banners: Bool, sound: Bool)
    }

    public private(set) var status: Status = .unknown

    public init() {}

    /// `swift run` has no bundle, and the notification center traps without one.
    private var center: UNUserNotificationCenter? {
        Bundle.main.bundleIdentifier == nil ? nil : .current()
    }

    public func refresh() async {
        guard let center else { return }
        let settings = await center.notificationSettings()
        status = switch settings.authorizationStatus {
        case .notDetermined: .notAsked
        case .denied: .denied
        default: .allowed(banners: settings.alertStyle != .alert, sound: settings.soundSetting == .enabled)
        }
    }
}
