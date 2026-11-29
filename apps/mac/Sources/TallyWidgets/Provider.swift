import AppIntents
import Foundation
import TallyWidgetModel
import WidgetKit

/// The extension's view of the app group: `widget.json`, and the URL that opens Tally's panel.
enum WidgetFile {
    /// `tally://open`, or `tally-dev://open` for Tally Dev; `build.sh` stamps the scheme.
    static var openURL: URL {
        let scheme = Bundle.main.object(forInfoDictionaryKey: "TallyURLScheme") as? String ?? "tally"
        return URL(string: "\(scheme)://open")!
    }

    /// The app's last write, or nil when there is none or it can't be read.
    static func load() -> WidgetData? {
        guard let url = WidgetData.url(group: WidgetData.bundleGroup), let data = try? Data(contentsOf: url) else { return nil }
        return try? WidgetData.decode(data)
    }
}

struct TallyEntry<Intent: WidgetConfigurationIntent>: TimelineEntry {
    let date: Date
    /// Nil when the app has never written widget.json (or it can't be read).
    let data: WidgetData?
    let intent: Intent
}

/// One provider for every widget: reads widget.json once per reload and lays out entries every
/// 5 minutes for 2 hours, so countdowns and ages move without another reload. The app reloads
/// the timelines when the data changes.
struct Provider<Intent: WidgetConfigurationIntent>: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> TallyEntry<Intent> {
        TallyEntry(date: Date(), data: .sample(now: Date()), intent: Intent())
    }

    func snapshot(for configuration: Intent, in context: Context) async -> TallyEntry<Intent> {
        let now = Date()
        // The gallery shows sample numbers until Tally has written real ones.
        let data = WidgetFile.load() ?? (context.isPreview ? .sample(now: now) : nil)
        return TallyEntry(date: now, data: data, intent: configuration)
    }

    func timeline(for configuration: Intent, in context: Context) async -> Timeline<TallyEntry<Intent>> {
        let now = Date()
        let data = WidgetFile.load()
        // Entries stop before the silence window, so a late reload can't make a running Tally read
        // as "isn't running"; WidgetKit asks again at the end and reads the fresh file.
        let entries = (0..<12).map { step in
            TallyEntry(date: now.addingTimeInterval(Double(step) * 300), data: data, intent: configuration)
        }
        return Timeline(entries: entries, policy: .atEnd)
    }
}

extension WidgetData {
    /// The design's sample accounts, for the widget gallery and previews.
    static func sample(now: Date) -> WidgetData {
        let hour: TimeInterval = 3600
        func w(_ p: Int, resets: TimeInterval?, capIn: TimeInterval? = nil) -> Window {
            Window(percent: p, fraction: Double(p) / 100, resetsAt: resets.map { now.addingTimeInterval($0) },
                   capAt: capIn.map { now.addingTimeInterval($0) })
        }
        return WidgetData(
            writtenAt: now, status: .live, lastData: now,
            accounts: [
                Account(id: "work", name: "Work", state: .ready, fiveHour: w(62, resets: 4 * hour, capIn: 2.5 * hour),
                        weekly: w(41, resets: 6 * 24 * hour),
                        monthly: Monthly(used: 42, remaining: 28, fraction: 0.6, runsOutAt: now.addingTimeInterval(18 * 24 * hour),
                                         renewsAt: now.addingTimeInterval(21 * 24 * hour)),
                        today: 4.89, period: 41.2, fetchedAt: now),
                Account(id: "spare", name: "Spare", state: .ready, fiveHour: w(88, resets: 0.75 * hour), weekly: w(70, resets: 6 * 24 * hour),
                        today: 1.12, fetchedAt: now),
                Account(id: "lab", name: "Syntax Lab Technology", state: .ready, fiveHour: w(22, resets: 3.6 * hour), weekly: w(20, resets: 6 * 24 * hour),
                        today: 0.62, fetchedAt: now),
                Account(id: "side", name: "Side", state: .ready, fiveHour: w(9, resets: 1.3 * hour), weekly: w(5, resets: 6 * 24 * hour),
                        today: 0.2, fetchedAt: now),
                Account(id: "old", name: "Old", state: .revoked),
            ],
            focused: "work", nextCap: "work", today: 6.83
        )
    }
}
