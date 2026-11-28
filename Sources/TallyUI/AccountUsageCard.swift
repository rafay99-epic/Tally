import SwiftUI
import TallyModels
import TallyState

/// One account in the panel: an inset card with its name, plan, status and three meters
/// (5 hour, weekly, monthly credits) side by side.
struct AccountUsageCard: View {
    let account: Account
    let status: AccountStatus?
    let plan: PlanInfo?
    let monthly: UsageWindow?
    let isFocused: Bool
    let now: Date

    private let columns = [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)]

    var body: some View {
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
                Spacer()
                if let plan {
                    Text(plan.plan.name).font(.caption2.weight(.semibold)).capsuleTag(.accentColor)
                }
            }

            if let usage = status?.usage {
                LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                    Meter(label: "5 hour", window: usage.fiveHour, value: percent(usage.fiveHour),
                          detail: reset(usage.fiveHour))
                    Meter(label: "Weekly", window: usage.weekly, value: percent(usage.weekly),
                          detail: reset(usage.weekly))
                    Meter(label: "Month", window: monthly, value: Format.dollars(usage.monthlyRemaining),
                          detail: plan?.periodEnd.map { "renews \(Format.day($0))" } ?? "left")
                }
            }

            if let error = status?.error {
                Label(errorText(error, usage: status?.usage), systemImage: error == .revoked ? "key.slash" : "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(Style.tint(for: error))
            } else if status == nil {
                Text("Checking…").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(10)
        .insetCard(fill: 0.4, border: 0.4, cornerRadius: 10)
    }

    private func percent(_ window: UsageWindow?) -> String {
        window.map { "\($0.percent)%" } ?? "n/a"
    }

    private func reset(_ window: UsageWindow?) -> String {
        let text = Format.reset(at: window?.resetsAt, from: now)
        return text.isEmpty ? "" : "resets \(text)"
    }

    private func errorText(_ error: FetchError, usage: Usage?) -> String {
        guard let usage else { return error == .revoked ? "Key revoked. Replace it in Accounts." : error.message }
        return "\(error.message), showing \(Format.ago(usage.fetchedAt, from: now))"
    }
}
