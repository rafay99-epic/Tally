import SwiftUI
import TallyModels
import TallyState

/// One account in the panel: name, plan, and its 5 hour, weekly and monthly meters.
struct AccountUsageRow: View {
    let account: Account
    let status: AccountStatus?
    let plan: PlanInfo?
    let monthly: UsageWindow?
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .firstTextBaseline) {
                Text(account.label).fontWeight(.semibold)
                Spacer()
                Text(planText).font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
            if let usage = status?.usage {
                Meter(label: "5 hour", window: usage.fiveHour, value: windowText(usage.fiveHour))
                Meter(label: "Weekly", window: usage.weekly, value: windowText(usage.weekly))
                Meter(label: "Month", window: monthly, value: "\(Format.dollars(usage.monthlyRemaining)) left")
            }
            if let error = status?.error {
                Text(errorText(error, usage: status?.usage))
                    .font(.system(size: 11.5))
                    .foregroundStyle(error == .revoked ? Style.bad : Style.warn)
            } else if status == nil {
                Text("Checking…").font(.system(size: 11.5)).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 8)
    }

    private var planText: String {
        guard let plan else { return "" }
        guard let end = plan.periodEnd else { return plan.plan.name }
        return "\(plan.plan.name) · renews \(Format.day(end))"
    }

    private func windowText(_ window: UsageWindow?) -> String {
        guard let window else { return "n/a" }
        let reset = Format.countdown(to: window.resetsAt, from: now)
        return reset.isEmpty ? Format.percent(window.fraction) : "\(Format.percent(window.fraction)) · \(reset)"
    }

    private func errorText(_ error: FetchError, usage: Usage?) -> String {
        guard let usage else { return error == .revoked ? "Key revoked. Replace it in Accounts." : error.message }
        return "\(error.message), showing \(Format.ago(usage.fetchedAt, from: now))"
    }
}
