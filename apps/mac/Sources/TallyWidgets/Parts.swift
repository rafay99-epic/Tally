import AppIntents
import SwiftUI
import TallyWidgetModel
import WidgetKit

// Pieces every widget shares. Meaning never rides on color alone: the desktop draws widgets
// desaturated, so a will cap row has its hourglass, a calm one its check, a revoked one its nosign.

/// What a widget can draw at an entry's time.
enum Availability {
    case live(WidgetData)
    /// Tally quit, its engine can't start, or the app hasn't written for an hour.
    case notRunning(last: Date?)
    case checking
    case noAccounts

    /// The app rewrites widget.json at least every 30 minutes while it runs.
    static let silence: TimeInterval = 60 * 60

    init(_ data: WidgetData?, at date: Date) {
        guard let data else { self = .notRunning(last: nil); return }
        if data.status == .notRunning || date.timeIntervalSince(data.writtenAt) > Self.silence {
            self = .notRunning(last: data.lastData)
            return
        }
        switch data.status {
        case .checking: self = .checking
        case .noAccounts: self = .noAccounts
        case .live, .notRunning: self = .live(data)
        }
    }
}

enum Tone {
    case calm, willCap, atCap

    init(_ window: WidgetData.Window?) {
        self = window?.atCap == true ? .atCap : window?.willCap == true ? .willCap : .calm
    }

    /// Amber means "will cap" and nothing else.
    var color: Color {
        switch self {
        case .calm: .green
        case .willCap: .orange
        case .atCap: .red
        }
    }

    /// Stale values go secondary, but a capping forecast keeps its color.
    func style(stale: Bool) -> AnyShapeStyle {
        stale && self == .calm ? AnyShapeStyle(.secondary) : AnyShapeStyle(color)
    }
}

/// A rounded track with the used share filled in.
struct Bar: View {
    let fraction: Double
    let style: AnyShapeStyle
    var height: CGFloat = 4

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(style)
                    .frame(width: max(geo.size.width * min(max(fraction, 0), 1), fraction > 0 ? height : 0))
                    .widgetAccentable()
            }
        }
        .frame(height: height)
    }
}

/// "Cap 4:40 PM" with an hourglass when the window will cap, "At cap" with a bolt when it has,
/// "Resets 2:55 PM" with a check otherwise.
struct WindowStatus: View {
    let window: WidgetData.Window
    let now: Date
    var showsReset = true

    var body: some View {
        let tone = Tone(window)
        HStack(spacing: 3) {
            switch tone {
            case .willCap:
                Image(systemName: "hourglass")
                Text("Cap \(WidgetFormat.when(window.capAt ?? now, now: now))")
            case .atCap:
                Image(systemName: "bolt.fill")
                Text(window.resetsAt.map { "At cap, resets \(WidgetFormat.when($0, now: now))" } ?? "At cap")
            case .calm:
                Image(systemName: "checkmark")
                Text(window.resetsAt.map { "Resets \(WidgetFormat.when($0, now: now))" } ?? "Lasts to reset")
            }
        }
        .foregroundStyle(tone == .calm ? AnyShapeStyle(.secondary) : AnyShapeStyle(tone.color))
        .lineLimit(1)
    }
}

/// A small glyph and its words, set tight like the status lines.
struct Glyphed: View {
    let symbol: String
    let text: String

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
            Text(text)
        }
    }
}

/// "Key revoked", "Couldn't refresh" or "Checking…" for an account with no reading.
struct NoReading: View {
    let state: WidgetData.State

    var body: some View {
        switch state {
        case .revoked:
            Glyphed(symbol: "nosign", text: "Key revoked").foregroundStyle(.red)
        case .failing:
            Glyphed(symbol: "exclamationmark.triangle", text: "Couldn't refresh").foregroundStyle(.orange)
        default:
            Text("Checking…").foregroundStyle(.secondary)
        }
    }
}

/// A widget's top line: title on the left; the data's time, or its age when stale, on the right.
struct Header: View {
    let title: String
    var time: Date?
    var stale = false
    let now: Date

    var body: some View {
        HStack(spacing: 6) {
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.primary).lineLimit(1)
            Spacer(minLength: 4)
            if let time {
                if stale {
                    Glyphed(symbol: "clock", text: WidgetFormat.ago(time, now: now))
                } else {
                    Text(time.formatted(date: .omitted, time: .shortened))
                }
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .imageScale(.small)
    }
}

/// A centered message for the error, empty and Checking… states.
struct StateMessage: View {
    var symbol: String?
    var tint: Color = .secondary
    let title: String
    var detail: String?
    var opensTally = false

    var body: some View {
        VStack(spacing: 4) {
            if let symbol {
                Image(systemName: symbol).font(.system(size: 15)).foregroundStyle(tint).padding(.bottom, 2)
            }
            Text(title).font(.system(size: 12, weight: .medium))
            if let detail {
                if opensTally {
                    Button(intent: OpenTallyIntent()) { Text(detail) }
                        .buttonStyle(.plain)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                } else {
                    Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The not running, empty and Checking… frames, or the live content.
struct Gate<Content: View>: View {
    let title: String
    let availability: Availability
    let now: Date
    @ViewBuilder let content: (WidgetData) -> Content

    var body: some View {
        switch availability {
        case .live(let data):
            content(data)
        case .notRunning(let last):
            frame {
                StateMessage(symbol: "exclamationmark.circle", tint: .orange, title: "Tally isn't running",
                             detail: (last.map { "Last data \($0.formatted(date: .omitted, time: .shortened)). " } ?? "") + "Open Tally to fix.",
                             opensTally: true)
            }
        case .checking:
            frame { StateMessage(title: "Checking…") }
        case .noAccounts:
            frame { StateMessage(symbol: "key", title: "No accounts yet", detail: "Open Tally to add one", opensTally: true) }
        }
    }

    private func frame(_ message: () -> StateMessage) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Header(title: title, now: now)
            message()
        }
    }
}

/// Big rounded digits for a widget's headline value.
extension View {
    func headline(_ size: CGFloat = 30) -> some View {
        font(.system(size: size, weight: .semibold, design: .rounded)).monospacedDigit()
    }
}
