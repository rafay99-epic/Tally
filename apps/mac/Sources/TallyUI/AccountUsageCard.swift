import SwiftUI
import TallyModels
import TallyState

/// One account in the panel: name, plan and Studio link; 5 hour, weekly and monthly meters;
/// the last day of 5 hour use with its pace; and what the account has spent.
struct AccountUsageCard: View {
    @Environment(UsageStore.self) private var usage
    let account: Account
    let isFocused: Bool
    let hasMostRoom: Bool
    let now: Date

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
        let status = usage.statuses[account.id]
        let plan = usage.plans[account.id]
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                IconTile(symbol: "terminal", tint: Style.tint(for: status?.error), size: 22,
                         font: .system(size: 11, weight: .medium), cornerRadius: 6)
                Text(account.label)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                if isFocused {
                    Image(systemName: "menubar.rectangle")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .help("Shown in the menu bar")
                }
                if hasMostRoom {
                    Text("Most room").font(.caption2.weight(.semibold)).capsuleTag(.green)
                        .help("The account with the most 5 hour room left right now")
                }
                Spacer()
                if let plan {
                    Text(plan.plan.name).font(.caption2.weight(.semibold)).capsuleTag(.accentColor)
                }
                if let studio = usage.studioURL(for: account.id) {
                    Link(destination: studio) {
                        Image(systemName: "arrow.up.forward.square").font(.system(size: 13))
                    }
                    .foregroundStyle(.secondary)
                    .help("Open usage in Command Code Studio")
                    .accessibilityLabel("Open \(account.label) in Command Code Studio")
                }
            }

            if let reading = status?.usage {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                    Meter(label: "5 hour", window: reading.fiveHour, value: percent(reading.fiveHour),
                          detail: reset(reading.fiveHour))
                    Meter(label: "Weekly", window: reading.weekly, value: percent(reading.weekly),
                          detail: reset(reading.weekly))
                    Meter(label: "Month", window: usage.monthly(for: account.id), value: Format.dollars(reading.monthlyRemaining),
                          detail: plan?.periodEnd.map { "renews \(Format.day($0))" } ?? "left")
                }
                trend
                spendLine
            }

            if let error = status?.error {
                Label(errorText(error, reading: status?.usage), systemImage: error == .revoked ? "key.slash" : "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(Style.tint(for: error))
            } else if status == nil {
                Text("Checking…").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .insetCard(fill: 0.4, border: 0.4, cornerRadius: 10)
    }

    // MARK: Trend

    /// The last day of 5 hour use, and where it is heading. Hidden until there are two readings.
    @ViewBuilder
    private var trend: some View {
        let points = usage.sparkline(for: account.id)
        if points.count >= 2 {
            HStack(alignment: .center, spacing: 10) {
                Sparkline(values: points, tint: Style.tint(for: points.last ?? 0))
                    .frame(height: 24)
                if let pace = usage.pace(for: account.id, at: now) {
                    paceLabel(pace)
                }
            }
            .padding(8)
            .insetCard(fill: 0.25, border: 0.3, cornerRadius: 8)
        }
    }

    private func paceLabel(_ pace: Pace) -> some View {
        let (text, symbol, tint): (String, String, Color) = switch pace {
        case .capIn(let eta): ("Cap in ~\(Format.duration(eta))", "speedometer", eta < 30 * 60 ? .red : .orange)
        case .resetsFirst: ("Resets before cap", "checkmark.circle", .green)
        case .idle: ("Idle", "pause.circle", .secondary)
        }
        return Label(text, systemImage: symbol)
            .font(.caption.weight(.medium))
            .foregroundStyle(tint)
            .fixedSize()
            .help("Pace over the last hour of readings")
    }

    // MARK: Spend

    @ViewBuilder
    private var spendLine: some View {
        if let spend = usage.spend[account.id], spend.period != nil || spend.today != nil {
            HStack(spacing: 6) {
                Image(systemName: "dollarsign.circle").foregroundStyle(.secondary)
                if let period = spend.period {
                    Text("\(Format.dollars(period.cost)) this period")
                    Text("·").foregroundStyle(.tertiary)
                    Text("\(period.requests.formatted()) requests").foregroundStyle(.secondary)
                }
                Spacer()
                if let today = spend.today {
                    Text("\(Format.dollars(today.cost)) today").foregroundStyle(.secondary)
                }
            }
            .font(.caption)
            .monospacedDigit()
        }
    }

    // MARK: Text

    private func percent(_ window: UsageWindow?) -> String {
        window.map { "\($0.percent)%" } ?? "n/a"
    }

    private func reset(_ window: UsageWindow?) -> String {
        let text = Format.reset(at: window?.resetsAt, from: now)
        return text.isEmpty ? "" : "resets \(text)"
    }

    private func errorText(_ error: FetchError, reading: Usage?) -> String {
        guard let reading else { return error == .revoked ? "Key revoked. Replace it in Accounts." : error.message }
        return "\(error.message), showing \(Format.ago(reading.fetchedAt, from: now))"
    }
}
