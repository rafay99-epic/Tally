import SwiftUI
import TallyModels
import TallyState

/// An expanded account in the panel: header with Copy key, Studio and Collapse; 5 hour, weekly and
/// monthly meters; forecast lines when something will cap; plan fit; and spend.
///
/// Colors: green is fine, amber means "will cap" and nothing else, red is at the cap. Numbers that
/// aren't current go secondary while a cap forecast keeps its color and gains the data's age.
struct AccountUsageCard: View {
    @Environment(AccountStore.self) private var accounts
    @Environment(\.openURL) private var openURL
    let card: AccountCard
    let tint: Color
    let now: Date
    /// The whole panel is offline: reset captions and "renews" drop, the strip above says why.
    let offline: Bool
    let collapse: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            switch card.freshness {
            case .revoked:
                status("nosign", "Key revoked. Replace it in Settings to keep tracking.", .red)
            case .firstRead:
                Text("Checking…").font(.system(size: 12)).foregroundStyle(.secondary)
            case .failed(let error):
                status("exclamationmark.circle", AccountUsageRow.failure(error), .orange)
            case .live, .stale, .offline:
                meters
                forecasts
                if case .stale(let error, _) = card.freshness {
                    status("exclamationmark.circle", AccountUsageRow.failure(error), .orange)
                        .help(AccountUsageRow.failureHelp(card, error))
                }
                planFit
                spend
            }
        }
        .padding(12)
        .insetCard(fill: 0.4, border: 0.4, cornerRadius: 10)
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 8) {
            IconTile(symbol: "terminal", tint: tint, size: 22, font: .system(size: 11, weight: .medium), cornerRadius: 6)
            // No plan capsule here, so long names fit; the plan is in the tooltip.
            Text(card.label)
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .truncationMode(.tail)
                .help(card.plan.map { "\(card.label) · \($0)" } ?? card.label)
            Spacer(minLength: 6)
            CopyButton(help: "Copy key for cmd") { await accounts.copyKey(card.id) }
            if let studio = card.studioURL {
                IconButton(symbol: "arrow.up.forward.square", help: "Open in Studio") { openURL(studio) }
            }
            Button(action: collapse) {
                Image(systemName: "chevron.down").font(.system(size: 11, weight: .semibold)).frame(width: 18, height: 18)
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .help("Collapse")
            .accessibilityLabel("Collapse \(card.label)")
        }
    }

    // MARK: Meters

    private var meters: some View {
        HStack(alignment: .top, spacing: 14) {
            if let five = card.fiveHour {
                Meter(
                    label: "5 hour", value: "\(five.percent)%", fraction: five.fraction,
                    tint: Style.value(atCap: card.fiveHourAtCap, willCap: card.fiveHourCapAt != nil, live: card.isLive),
                    glyph: glyph(atCap: card.fiveHourAtCap, capAt: card.fiveHourCapAt),
                    caption: resets(five), help: fiveHourHelp(five)
                )
            }
            if let weekly = card.weekly {
                Meter(
                    label: "Weekly", value: "\(weekly.percent)%", fraction: weekly.fraction,
                    tint: Style.value(atCap: card.weeklyAtCap, willCap: card.weeklyCapAt != nil, live: card.isLive),
                    glyph: glyph(atCap: card.weeklyAtCap, capAt: card.weeklyCapAt),
                    caption: resets(weekly)
                )
            }
            if let remaining = card.monthlyRemaining {
                let tint = Style.value(atCap: remaining <= 0, willCap: card.creditsRunShort, live: card.isLive)
                if let monthly = card.monthly {
                    Meter(
                        label: "Monthly", value: Format.dollars(monthly.used), fraction: monthly.fraction, tint: tint,
                        glyph: card.creditsRunShort ? "hourglass" : nil, caption: "\(Format.dollars(remaining)) left",
                        help: "Credits: \(Format.dollars(monthly.used)) of \(Format.dollars(monthly.cap)) used, \(Format.dollars(remaining)) left"
                    )
                } else {
                    Meter(label: "Monthly", value: Format.dollars(remaining), fraction: nil, tint: tint, caption: "left",
                          help: "Credits left this month")
                }
            }
            // Keep three columns so a card with two meters lines up with one that has three.
            ForEach(0..<max(0, 3 - meterCount), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
        }
    }

    private var meterCount: Int {
        [card.fiveHour != nil, card.weekly != nil, card.monthlyRemaining != nil].filter(\.self).count
    }

    private func glyph(atCap: Bool, capAt: Date?) -> String? {
        atCap ? "bolt.fill" : capAt != nil ? "hourglass" : nil
    }

    private func resets(_ window: UsageWindow) -> String {
        guard !offline, let at = window.resetsAt, at > now else { return "" }
        return "resets \(Format.when(at, from: now))"
    }

    private func fiveHourHelp(_ five: UsageWindow) -> String {
        var text = "\(five.percent)% used"
        if let trend = card.trend, trend > 0 { text += ", up \(trend)% in the last hour" }
        if card.fiveHourAtCap {
            text += ". At the cap" + (five.resetsAt.map { " until \(Format.time($0))." } ?? ".")
        } else if let capAt = card.fiveHourCapAt {
            text += ". At this pace it hits the cap at \(Format.time(capAt))"
            if let reset = five.resetsAt { text += ", \(Format.duration(reset.timeIntervalSince(capAt))) before the \(Format.time(reset)) reset" }
            text += "."
        } else {
            text += "."
        }
        return text
    }

    // MARK: Forecasts

    /// Only what will cap gets a line: the 5 hour and weekly caps, and credits running out before
    /// the plan renews. Old numbers add their age to the first line.
    @ViewBuilder private var forecasts: some View {
        let lines = forecastLines
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 5) {
                ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                    HStack(spacing: 5) {
                        Image(systemName: line.glyph).font(.system(size: 10, weight: .semibold)).foregroundStyle(line.tint)
                        Text(line.lead).foregroundStyle(line.tint).fontWeight(.medium)
                        Text(line.rest + (index == 0 ? age : "")).foregroundStyle(.secondary)
                    }
                    .font(.system(size: 12))
                    .lineLimit(1)
                }
            }
        }
    }

    private struct Line {
        let glyph: String
        let lead: String
        let rest: String
        let tint: Color
    }

    private var forecastLines: [Line] {
        var lines: [Line] = []
        if card.fiveHourAtCap {
            let reset = card.fiveHour?.resetsAt.flatMap { offline ? nil : " · resets \(Format.time($0))" } ?? ""
            lines.append(Line(glyph: "bolt.fill", lead: "At cap", rest: " 5 hour\(reset)", tint: .red))
        } else if let capAt = card.fiveHourCapAt {
            // Old numbers trade the trend for their age, so the line still fits.
            let trend = card.isLive ? card.trend.flatMap { $0 > 0 ? " · up \($0)% in the last hour" : nil } ?? "" : ""
            lines.append(Line(glyph: "hourglass", lead: "Cap \(Format.when(capAt, from: now))", rest: " 5 hour\(trend)", tint: .orange))
        }
        if card.weeklyAtCap {
            lines.append(Line(glyph: "bolt.fill", lead: "At cap", rest: " weekly", tint: .red))
        } else if let capAt = card.weeklyCapAt {
            lines.append(Line(glyph: "hourglass", lead: "Cap \(Format.when(capAt, from: now))", rest: " weekly", tint: .orange))
        }
        if card.creditsRunShort, let runsOut = card.creditsRunOutAt {
            let renews = card.renewsAt.flatMap { offline ? nil : " renews \(Format.day($0))" } ?? ""
            lines.append(Line(glyph: "hourglass", lead: "Credits last to \(Format.day(runsOut))", rest: renews, tint: .orange))
        }
        return lines
    }

    /// ` · 42m ago` for numbers from before a failed read; empty when current.
    private var age: String {
        switch card.freshness {
        case .stale(_, let since), .offline(let since): " · \(Format.ago(since, from: now))"
        default: ""
        }
    }

    // MARK: Plan fit and spend

    @ViewBuilder private var planFit: some View {
        let text: String? = switch card.planFit {
        case .tight(let hits)?: "Tight plan · \(hits) cap\(hits == 1 ? "" : "s") in the last 7 days"
        case .roomy(_, let cheaper?)?: "Roomy plan · \(cheaper) would likely cover it"
        case .roomy(let peak, nil)?: "Roomy plan · weekly use peaked at \(Format.percent(peak))"
        case .fits?, nil: nil
        }
        if let text {
            Label(text, systemImage: "gauge.with.dots.needle.33percent")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .labelStyle(TightLabel())
                .help("From the last 30 days of this account's use")
        }
    }

    @ViewBuilder private var spend: some View {
        if card.today != nil || card.period != nil {
            HStack(spacing: 5) {
                Image(systemName: "dollarsign.circle").font(.system(size: 11)).foregroundStyle(.secondary)
                if let today = card.today {
                    Text("\(Format.cents(today)) today")
                        .fontWeight(.medium)
                        .foregroundStyle(card.isLive ? .primary : .secondary)
                }
                if let period = card.period {
                    Text("\(Format.cents(period)) this period").foregroundStyle(.secondary)
                }
            }
            .font(.system(size: 12))
            .monospacedDigit()
            .help("Spend from Command Code's usage summary, every client counted")
        }
    }

    private func status(_ symbol: String, _ text: String, _ tint: Color) -> some View {
        Label(text, systemImage: symbol)
            .font(.system(size: 12))
            .foregroundStyle(tint)
            .labelStyle(TightLabel())
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// An icon and title 5 pt apart, the icon a size smaller.
struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon.font(.system(size: 10, weight: .semibold))
            configuration.title
        }
    }
}

// MARK: - Collapsed row

/// A collapsed account: name over its status in words, and the 5 hour percent. Hovering shows a
/// chevron and the full name and plan in a tooltip; a click expands it.
///
/// Status severity: secondary for fine, amber for "will cap" or "Couldn't refresh", red for
/// "Key revoked" or at the cap.
struct AccountUsageRow: View {
    let card: AccountCard
    let tint: Color
    let now: Date
    let offline: Bool
    let expand: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: expand) {
            HStack(spacing: 9) {
                // The same tile color as the expanded card, so an account reads the same either way.
                IconTile(symbol: "terminal", tint: tint, size: 20, font: .system(size: 10, weight: .medium), cornerRadius: 5)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(card.label)
                        .font(.system(size: 13))
                        .lineLimit(1)
                        .truncationMode(.tail)
                    let status = status
                    Label(status.text, systemImage: status.symbol)
                        .font(.system(size: 11))
                        .foregroundStyle(status.tint)
                        .labelStyle(TightLabel())
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                if let five = card.fiveHour, !card.isRevoked {
                    Text("\(five.percent)%")
                        .readout(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(Style.value(atCap: card.fiveHourAtCap, willCap: card.fiveHourCapAt != nil, live: card.isLive))
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .opacity(hovering ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .padding(.leading, 9)
            .padding(.trailing, 10)
            .padding(.vertical, 7)
            .contentShape(Rectangle())
            .background(hovering ? AnyShapeStyle(.quaternary.opacity(0.6)) : AnyShapeStyle(.clear))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityHint("Expands the account")
    }

    private var status: (symbol: String, text: String, tint: Color) {
        if card.checking, !card.isLive { return ("arrow.clockwise", "Checking…", .secondary) }
        switch card.freshness {
        case .revoked: return ("nosign", "Key revoked", .red)
        case .firstRead: return ("arrow.clockwise", "Checking…", .secondary)
        case .failed(let error), .stale(let error, _): return ("exclamationmark.circle", Self.failure(error), .orange)
        // Offline keeps the second line (rows don't change height) but drops reset times.
        case .offline(let since): return ("clock", "As of \(Format.time(since))", .secondary)
        case .live: break
        }
        if card.fiveHourAtCap { return ("bolt.fill", "At cap" + resetSuffix, .red) }
        if let capAt = card.fiveHourCapAt { return ("hourglass", "Cap \(Format.when(capAt, from: now))", .orange) }
        if let capAt = card.weeklyCapAt { return ("hourglass", "Weekly cap \(Format.when(capAt, from: now))", .orange) }
        if let reset = card.fiveHour?.resetsAt, reset > now { return ("checkmark", "Resets \(Format.when(reset, from: now))", .secondary) }
        return ("checkmark", "No use this window", .secondary)
    }

    private var resetSuffix: String {
        card.fiveHour?.resetsAt.map { " · resets \(Format.time($0))" } ?? ""
    }

    private var help: String {
        if case .stale(let error, _) = card.freshness { return Self.failureHelp(card, error) }
        var parts: [String] = []
        if let plan = card.plan { parts.append(plan) }
        if let five = card.fiveHour, !card.isRevoked { parts.append("\(five.percent)% of 5 hour") }
        parts.append(status.text)
        return "\(card.label)\n\(parts.joined(separator: " · "))"
    }

    /// One line for a read that failed: "Couldn't refresh · retrying", or what to do.
    static func failure(_ error: FetchError) -> String {
        switch error {
        case .server(429): "Rate limited · retrying"
        case .keychain: "Keychain refused the key · check Settings"
        case .unreadable: "Command Code changed its API · update Tally"
        default: "Couldn't refresh · retrying"
        }
    }

    /// The tooltip for a failed read: when the numbers are from, what happened, what Tally does.
    static func failureHelp(_ card: AccountCard, _ error: FetchError) -> String {
        var text = card.label
        if case .stale(_, let since) = card.freshness { text += ": last checked \(Format.time(since))." } else { text += "." }
        switch error {
        case .server(let code): text += " Command Code answered \(code)."
        case .offline: text += " Command Code didn't answer."
        default: text += " \(error.message)."
        }
        return text + " Tally retries on its own; Check now retries at once."
    }
}
