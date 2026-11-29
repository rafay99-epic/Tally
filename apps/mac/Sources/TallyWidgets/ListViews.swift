import SwiftUI
import TallyWidgetModel
import WidgetKit

/// Medium and large: every account for one window, most urgent first. Medium uses compact rows
/// with 2 pt bars; large spreads taller rows over the height and adds the spend footer.
struct AccountsView: View {
    let entry: TallyEntry<AccountsIntent>
    @Environment(\.widgetFamily) private var family

    var body: some View {
        AccountsList(entry: entry, large: family == .systemLarge)
    }
}

struct AccountsList: View {
    let entry: TallyEntry<AccountsIntent>
    let large: Bool

    private var now: Date { entry.date }
    private var window: WindowChoice { entry.intent.window }
    private var title: String { "Command Code · \(window.title)" }

    var body: some View {
        Gate(title: title, availability: Availability(entry.data, at: now), now: now) { data in
            let rows = data.rows(window.metric)
            let fits = large ? 6 : 5
            // Past the limit, the last slot says how many more there are.
            let shown = rows.count > fits ? Array(rows.prefix(fits - 1)) : rows
            VStack(alignment: .leading, spacing: 0) {
                Header(title: title, time: data.lastData, stale: data.stale, now: now)
                    .padding(.bottom, large ? 10 : 4)
                VStack(spacing: 0) {
                    ForEach(shown) { account in
                        Row(account: account, metric: window.metric, stale: data.stale || account.state == .stale, large: large, now: now)
                        if large || account.id != shown.last?.id { Spacer(minLength: large ? 4 : 2) }
                    }
                    if rows.count > shown.count {
                        Text("\(rows.count - shown.count) more")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                if large { footer(data, first: shown.first) }
            }
        }
    }

    /// Today's total and the top account's period spend.
    private func footer(_ data: WidgetData, first: WidgetData.Account?) -> some View {
        VStack(spacing: 10) {
            Divider()
            HStack(alignment: .top, spacing: 24) {
                if let today = data.today {
                    figure(WidgetFormat.usd(today), "today, all accounts", stale: data.stale)
                }
                if let first, let period = first.period {
                    figure(WidgetFormat.usd(period), "\(first.name) this period", stale: data.stale || first.state == .stale)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.top, 6)
    }

    private func figure(_ value: String, _ caption: String, stale: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value).font(.system(size: 15, weight: .semibold, design: .rounded)).monospacedDigit()
                .foregroundStyle(stale ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
            Text(caption).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}

/// One account: name, status words and % on one line, the bar under it. No reading: one line.
private struct Row: View {
    let account: WidgetData.Account
    let metric: WidgetData.WindowMetric
    let stale: Bool
    let large: Bool
    let now: Date

    var body: some View {
        let w = account.window(metric)
        let tone = Tone(w)
        VStack(alignment: .leading, spacing: large ? 5 : 2) {
            HStack(spacing: 8) {
                Text(account.name)
                    .font(.system(size: large ? 13 : 11, weight: large ? .medium : .regular))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: large ? 170 : 150, alignment: .leading)
                Spacer(minLength: 4)
                if let w {
                    WindowStatus(window: w, now: now).font(.system(size: 11))
                    Text("\(w.percent)%")
                        .font(.system(size: large ? 13 : 11, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(tone.style(stale: stale))
                        .frame(minWidth: 30, alignment: .trailing)
                } else {
                    NoReading(state: account.state).font(.system(size: 11))
                }
            }
            if let w {
                Bar(fraction: w.fraction, style: tone.style(stale: stale), height: large ? 5 : 2)
            }
        }
    }
}

/// Medium, one account: its three meters, the data's time at top right, then its forecasts.
struct AccountView: View {
    let entry: TallyEntry<AccountIntent>

    private var now: Date { entry.date }

    var body: some View {
        Gate(title: "Command Code", availability: Availability(entry.data, at: now), now: now) { data in
            if let account = data.account(entry.intent.account?.id) ?? data.account(data.focused) ?? data.accounts.first {
                let stale = data.stale || account.state == .stale
                VStack(alignment: .leading, spacing: 0) {
                    Header(title: account.name, time: account.fetchedAt ?? data.lastData, stale: stale, now: now)
                    if account.fiveHour == nil && account.weekly == nil {
                        VStack(spacing: 3) {
                            NoReading(state: account.state).font(.system(size: 12, weight: .medium))
                            if account.state == .revoked || account.state == .failing {
                                Text("Open Tally to fix").font(.system(size: 11)).foregroundStyle(.secondary)
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        Spacer(minLength: 8)
                        meters(account, stale: stale)
                        Spacer(minLength: 8)
                        forecasts(account)
                    }
                }
            }
        }
    }

    private func meters(_ a: WidgetData.Account, stale: Bool) -> some View {
        HStack(alignment: .top, spacing: 16) {
            meter("5 hour", window: a.fiveHour, stale: stale) { w in
                w.resetsAt.map { "resets \(WidgetFormat.when($0, now: now))" } ?? ""
            }
            meter("Weekly", window: a.weekly, stale: stale) { w in
                w.resetsAt.map { "resets \(WidgetFormat.when($0, now: now))" } ?? ""
            }
            monthly(a.monthly, stale: stale)
        }
    }

    private func meter(_ label: String, window: WidgetData.Window?, stale: Bool, caption: (WidgetData.Window) -> String) -> some View {
        let tone = Tone(window)
        return VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 11)).foregroundStyle(.secondary)
            if let window {
                HStack(spacing: 3) {
                    Text("\(window.percent)%").font(.system(size: 15, weight: .semibold, design: .rounded)).monospacedDigit()
                    if tone == .willCap { Image(systemName: "hourglass").font(.system(size: 10, weight: .semibold)) }
                    if tone == .atCap { Image(systemName: "bolt.fill").font(.system(size: 10, weight: .semibold)) }
                }
                .foregroundStyle(tone.style(stale: stale))
                Bar(fraction: window.fraction, style: tone.style(stale: stale), height: 3)
                Text(caption(window)).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
            } else {
                Text("-").font(.system(size: 15, weight: .semibold, design: .rounded)).foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func monthly(_ m: WidgetData.Monthly?, stale: Bool) -> some View {
        let tone: Tone = m?.willRunOut == true ? .willCap : .calm
        return VStack(alignment: .leading, spacing: 4) {
            Text("Monthly").font(.system(size: 11)).foregroundStyle(.secondary)
            if let m {
                HStack(spacing: 3) {
                    Text(WidgetFormat.usd(m.used, whole: true)).font(.system(size: 15, weight: .semibold, design: .rounded)).monospacedDigit()
                    if tone == .willCap { Image(systemName: "hourglass").font(.system(size: 10, weight: .semibold)) }
                }
                .foregroundStyle(tone.style(stale: stale))
                Bar(fraction: m.fraction ?? 0, style: tone.style(stale: stale), height: 3)
                Text("\(WidgetFormat.usd(m.remaining, whole: true)) left").font(.system(size: 11)).foregroundStyle(.secondary)
            } else {
                Text("-").font(.system(size: 15, weight: .semibold, design: .rounded)).foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The forecasts that matter: a 5 hour cap and credits running out, or the calm words.
    private func forecasts(_ a: WidgetData.Account) -> some View {
        HStack(spacing: 14) {
            if let w = a.fiveHour, Tone(w) != .calm {
                WindowStatus(window: w, now: now)
            }
            if let m = a.monthly, m.willRunOut, let runsOut = m.runsOutAt {
                Glyphed(symbol: "hourglass", text: "Credits last to \(WidgetFormat.when(runsOut, now: now))").foregroundStyle(.orange)
            }
            if Tone(a.fiveHour) == .calm, a.monthly?.willRunOut != true {
                Glyphed(symbol: "checkmark", text: "Lasts to every reset").foregroundStyle(.secondary)
            }
        }
        .font(.system(size: 11))
        
        .imageScale(.small)
        .lineLimit(1)
    }
}
