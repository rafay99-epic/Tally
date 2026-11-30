import SwiftUI
import TallyWidgetModel
import WidgetKit

/// The small widget: one account's 5 hour, weekly or monthly use, today's spend across accounts,
/// or the next cap.
struct UsageView: View {
    let entry: TallyEntry<UsageIntent>

    private var now: Date { entry.date }
    private var metric: UsageMetric { entry.intent.metric }

    private var title: String {
        switch metric {
        case .spendToday: "Spend today"
        case .nextCap: "Next cap"
        default: "Command Code"
        }
    }

    var body: some View {
        Gate(title: title, availability: Availability(entry.data, at: now), now: now) { data in
            switch metric {
            case .spendToday: SpendToday(data: data, now: now)
            case .nextCap: NextCap(data: data, now: now)
            case .fiveHour, .weekly, .monthly:
                if let account = data.account(entry.intent.account?.id) ?? data.account(data.focused) ?? data.accounts.first {
                    Metric(account: account, metric: metric, stale: data.stale || account.state == .stale, now: now)
                }
            }
        }
    }
}

/// One account's window or monthly credits: the value, its bar and what happens next.
private struct Metric: View {
    let account: WidgetData.Account
    let metric: UsageMetric
    let stale: Bool
    let now: Date

    private var name: String {
        switch metric {
        case .weekly: "Weekly"
        case .monthly: "Monthly"
        default: "5 hour"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Text("\(account.name) · \(name)").font(.system(size: 11, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
            }
            Spacer(minLength: 6)
            content
        }
    }

    @ViewBuilder private var content: some View {
        switch metric {
        case .monthly:
            if let m = account.monthly { monthly(m) } else { missing }
        default:
            if let w = metric == .weekly ? account.weekly : account.fiveHour { window(w) } else { missing }
        }
    }

    private func window(_ w: WidgetData.Window) -> some View {
        let tone = Tone(w)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(w.percent)%").headline().foregroundStyle(tone.style(stale: stale))
                glyph(tone)
            }
            Bar(fraction: w.fraction, style: tone.style(stale: stale))
            Spacer(minLength: 4)
            VStack(alignment: .leading, spacing: 2) {
                WindowStatus(window: w, now: now)
                if tone == .willCap, let resets = w.resetsAt {
                    Text("Resets \(WidgetFormat.when(resets, now: now))").foregroundStyle(.secondary)
                }
                if stale, let at = account.fetchedAt {
                    Glyphed(symbol: "clock", text: WidgetFormat.ago(at, now: now)).foregroundStyle(.secondary)
                }
            }
            .font(.system(size: 11))
        }
    }

    private func monthly(_ m: WidgetData.Monthly) -> some View {
        let tone: Tone = m.willRunOut ? .willCap : .calm
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(WidgetFormat.usd(m.used, whole: true)).headline().foregroundStyle(tone.style(stale: stale))
                glyph(tone)
            }
            if let fraction = m.fraction { Bar(fraction: fraction, style: tone.style(stale: stale)) }
            Spacer(minLength: 4)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(WidgetFormat.usd(m.remaining, whole: true)) left")
                if let runsOut = m.runsOutAt, m.willRunOut {
                    Glyphed(symbol: "hourglass", text: "Credits last to \(WidgetFormat.when(runsOut, now: now))")
                        .foregroundStyle(.orange)
                } else if let renews = m.renewsAt {
                    Text("Renews \(WidgetFormat.when(renews, now: now))").foregroundStyle(.secondary)
                }
                if stale, let at = account.fetchedAt {
                    Glyphed(symbol: "clock", text: WidgetFormat.ago(at, now: now)).foregroundStyle(.secondary)
                }
            }
            .font(.system(size: 11))
            .lineLimit(1)
        }
    }

    @ViewBuilder private func glyph(_ tone: Tone) -> some View {
        switch tone {
        case .willCap: Image(systemName: "hourglass").font(.system(size: 13, weight: .semibold)).foregroundStyle(.orange)
        case .atCap: Image(systemName: "bolt.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(.red)
        case .calm: EmptyView()
        }
    }

    /// No reading: revoked, failing or not read yet.
    private var missing: some View {
        VStack(spacing: 3) {
            NoReading(state: account.state).font(.system(size: 12, weight: .medium))
            if account.state == .revoked || account.state == .failing {
                Text("Open Tally to fix").font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Today's spend across accounts, with the two biggest spenders and the rest as "2 more", so the
/// footer adds up to the total.
private struct SpendToday: View {
    let data: WidgetData
    let now: Date

    var body: some View {
        let spenders = data.accounts.compactMap { a in a.today.map { (name: a.name, cost: $0) } }
            .filter { $0.cost > 0 }
            .sorted { $0.cost > $1.cost }
        let shown = spenders.prefix(2)
        let rest = spenders.dropFirst(2)
        VStack(alignment: .leading, spacing: 0) {
            Header(title: "Spend today", time: data.stale ? data.lastData : nil, stale: data.stale, now: now)
            Spacer(minLength: 6)
            Text(WidgetFormat.usd(data.today ?? 0)).headline()
                .foregroundStyle(data.stale ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
            Text("all accounts").font(.system(size: 11)).foregroundStyle(.secondary)
            Spacer(minLength: 4)
            VStack(alignment: .leading, spacing: 2) {
                Text(shown.map { "\($0.name) \(WidgetFormat.usd($0.cost))" }.joined(separator: " · "))
                if !rest.isEmpty {
                    Text("\(rest.count) more \(WidgetFormat.usd(rest.reduce(0) { $0 + $1.cost }))")
                }
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
    }
}

/// The account that caps soonest across all accounts, as a countdown. When nothing will cap:
/// "No cap ahead" and the highest use.
private struct NextCap: View {
    let data: WidgetData
    let now: Date

    var body: some View {
        if let account = data.account(data.nextCap), let w = account.fiveHour {
            let tone = Tone(w)
            let stale = data.stale || account.state == .stale
            VStack(alignment: .leading, spacing: 0) {
                Header(title: tone == .calm ? "No cap ahead" : "Next cap", time: stale ? account.fetchedAt : nil, stale: stale, now: now)
                Spacer(minLength: 6)
                Group {
                    switch tone {
                    case .willCap: Text(WidgetFormat.countdown(to: w.capAt ?? now, from: now))
                    case .atCap: Text("At cap")
                    case .calm: Text("\(w.percent)%")
                    }
                }
                .headline(tone == .calm ? 30 : 24)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .foregroundStyle(tone.style(stale: stale))
                if tone == .calm {
                    Text("\(account.name) · 5 hour").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 4)
                VStack(alignment: .leading, spacing: 2) {
                    WindowStatus(window: w, now: now)
                    if tone != .calm {
                        Text("\(account.name) · 5 hour \(w.percent)%").foregroundStyle(.secondary)
                    }
                }
                .font(.system(size: 11))
                .lineLimit(1)
            }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                Header(title: "Next cap", now: now)
                StateMessage(title: "No readings yet", detail: "Open Tally to fix", opensTally: true)
            }
        }
    }
}
