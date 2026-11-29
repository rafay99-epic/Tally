import Foundation
import TallyWire
import UserNotifications

/// Shows the engine's alerts as notifications. The engine decides when an alert fires (once per
/// window, only when turned on); this asks for permission the first time an alert is turned on
/// and posts what arrives.
@MainActor
final class AlertNotifier {
    private let log: AppLog
    private var asked = false

    init(log: AppLog) {
        self.log = log
    }

    /// `swift run` has no bundle, and the notification center traps without one.
    private var center: UNUserNotificationCenter? {
        Bundle.main.bundleIdentifier == nil ? nil : .current()
    }

    /// Called when the alert settings change; asks once, when any alert is on.
    func alertsChanged(enabled: Bool) {
        guard enabled, !asked, let center else { return }
        asked = true
        let log = log
        center.requestAuthorization(options: [.alert, .sound]) { granted, error in
            log.info("alerts", "notification permission", ["granted": granted, "error": error.map { "\($0)" } ?? ""])
        }
    }

    func handle(_ event: EngineEvent) {
        guard case .alert(_, let label, let kind, let percent, let resetsAt) = event, let center else { return }
        let content = UNMutableNotificationContent()
        if kind == "revoked" {
            content.title = "\(label): key revoked"
            content.body = "Command Code stopped accepting this key. Replace it in Tally's Settings."
        } else if kind == "willCap" {
            content.title = "\(label): will cap before reset"
            content.body = "\(percent ?? 0)% of the 5 hour window used at the current pace."
                + (resetsAt.map { " Resets at \(date($0).formatted(date: .omitted, time: .shortened))." } ?? "")
        } else {
            content.title = "\(label): \(percent ?? 0)% of the 5 hour window used"
            content.body = resetsAt.map { "Resets at \(date($0).formatted(date: .omitted, time: .shortened))." } ?? "Close to the cap."
        }
        content.sound = .default
        let log = log
        center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)) { error in
            if let error { log.warn("alerts", "notification failed", ["error": "\(error)"]) }
        }
        log.info("alerts", "notification posted", ["kind": kind])
    }
}
