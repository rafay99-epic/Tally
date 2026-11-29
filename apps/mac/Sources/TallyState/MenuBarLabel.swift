import Foundation
import TallyWire

/// What the status item draws: a mark, a short text, trailing glyphs and a tooltip. The engine
/// already chose the account and window (`snapshot.menuBar`); this adds the connection and turns
/// it into something the app draws without deciding anything. The label never shows a name; the
/// account is in the tooltip and the accessibility label.
public struct MenuBarLabel: Hashable, Sendable {
    public enum Mark: Hashable, Sendable {
        /// The window's used share, 0...1.
        case ring(Double)
        /// Waiting for the first reading.
        case emptyRing
        case noAccounts
        /// The read failed for lack of a network; replaces the ring so offline reads differently from stale.
        case offline
        case stopped
        case revoked
    }

    public enum Glyph: Hashable, Sendable {
        /// The shown window caps before it resets.
        case willCap
        /// The shown window is at its cap.
        case atCap
        /// The numbers are from before a failed read.
        case stale
    }

    public var mark: Mark
    public var text: String
    public var glyphs: [Glyph]
    /// The numbers are older than the last read: the mark and text draw secondary, while a forecast
    /// glyph keeps full strength.
    public var secondary: Bool
    public var tooltip: String
    public var accessibility: String

    public init(mark: Mark, text: String = "", glyphs: [Glyph] = [], secondary: Bool = false, tooltip: String, accessibility: String) {
        self.mark = mark
        self.text = text
        self.glyphs = glyphs
        self.secondary = secondary
        self.tooltip = tooltip
        self.accessibility = accessibility
    }
}

extension MenuBarLabel {
    /// The label for a snapshot. `stoppedAt` is set while the engine is unreachable after having
    /// answered; `restarting` covers a restart the user asked for, which reads as Checking….
    /// `failure` is a problem a restart can't fix (the engine is missing from the app).
    static func make(snapshot: Snapshot?, stoppedAt: Date?, restarting: Bool, appName: String, failure: String? = nil) -> MenuBarLabel {
        let checking = MenuBarLabel(mark: .emptyRing, tooltip: "\(appName) · Checking…", accessibility: "\(appName), checking")
        if let failure {
            return MenuBarLabel(mark: .stopped, text: "Stopped", tooltip: "\(appName): \(failure)", accessibility: "\(appName), engine stopped")
        }
        if let stoppedAt, !restarting {
            return MenuBarLabel(
                mark: .stopped, text: "Stopped",
                tooltip: "\(appName)'s engine stopped at \(clock(stoppedAt)). Click to open \(appName) and restart it.",
                accessibility: "\(appName), engine stopped"
            )
        }
        guard let snapshot, !restarting else { return checking }
        let enabled = snapshot.accounts.filter(\.enabled)
        guard !enabled.isEmpty else {
            return MenuBarLabel(mark: .noAccounts, tooltip: "\(appName) · Add an account to see usage", accessibility: appName)
        }
        let name = { (id: String) in snapshot.accounts.first { $0.id == id }?.label ?? "" }

        switch snapshot.menuBar {
        case .idle:
            return checking
        case .revoked(let id):
            return MenuBarLabel(
                mark: .revoked, text: "Revoked",
                tooltip: "\(name(id)): key revoked. Click to open \(appName) and update it.",
                accessibility: "\(appName), \(name(id)) key revoked"
            )
        case .window(let id, let window, let metric, let showText, let forecast, let freshness):
            let account = snapshot.accounts.first { $0.id == id }
            let weekly = metric == "weekly"
            let span = weekly ? "weekly" : "5 hour"
            let capAt: Date? = switch weekly ? account?.weeklyPace : account?.pace {
            case .capAt(let at)?: date(at)
            default: nil
            }
            let percent = "\(Int(window.percent))%"
            var glyphs: [Glyph] = forecast == "atCap" ? [.atCap] : forecast == "willCap" ? [.willCap] : []
            if freshness == "stale" { glyphs.append(.stale) }

            let label = name(id)
            let dataFrom = account?.fetchedAt.map { "data from \(clock(date($0)))" }
            let reset = window.resetsAt.map { "Resets \(clock(date($0)))" }
            let cap = forecast == "willCap" ? capAt.map { "Cap \(clock($0))" } : nil
            var tooltip: String = switch (freshness, forecast) {
            case ("offline", _):
                ["Offline", dataFrom, "\(label) \(percent)" + (cap.map { ", \($0)" } ?? "")].compactMap(\.self).joined(separator: " · ")
            case (_, "atCap"):
                ["\(label) · \(span) at the cap", reset, freshness == "stale" ? dataFrom : nil].compactMap(\.self).joined(separator: " · ")
            default:
                ["\(label) · \(span) \(percent)", cap ?? reset, freshness == "stale" ? dataFrom : nil].compactMap(\.self).joined(separator: " · ")
            }
            // The label shows "Revoked" only for its own account; other revoked keys still get a line.
            for other in enabled where other.id != id && other.isRevoked {
                tooltip += "\n\(other.label): key revoked"
            }

            var spoken = "\(appName), \(label), \(span) \(Int(window.percent)) percent"
            if forecast == "atCap" { spoken += ", at the cap" } else if forecast == "willCap", let capAt { spoken += ", caps at \(clock(capAt))" }
            if freshness != "live" { spoken += freshness == "offline" ? ", offline" : ", not current" }

            return MenuBarLabel(
                mark: freshness == "offline" ? .offline : .ring(window.fraction),
                text: showText ? (weekly ? "Wk \(percent)" : percent) : "",
                glyphs: glyphs,
                secondary: freshness != "live",
                tooltip: tooltip,
                accessibility: spoken
            )
        }
    }

    /// `4:40 PM` today, `Thu 4:40 PM` on another day.
    static func clock(_ date: Date, now: Date = .now) -> String {
        Calendar.current.isDate(date, inSameDayAs: now)
            ? date.formatted(date: .omitted, time: .shortened)
            : date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }
}

extension WireAccount {
    var isRevoked: Bool {
        if case .failed(let problem) = state { problem.kind == "revoked" } else { false }
    }
}
