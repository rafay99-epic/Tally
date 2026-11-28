import SwiftUI
import TallyModels
import TallyState

/// First launch: welcome, paste a key, it is validated and saved, then add another or finish.
public struct OnboardingView: View {
    @Environment(UsageStore.self) private var usage
    @State private var flow: KeyFlow
    @State private var started = false
    private let done: () -> Void

    public init(accounts: AccountStore, usage: UsageStore, done: @escaping () -> Void) {
        _flow = State(initialValue: KeyFlow(accounts: accounts, usage: usage))
        self.done = done
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !started {
                Text("Tally").font(.largeTitle.weight(.semibold))
                Text("Command Code usage for every account, in your menu bar.")
                    .foregroundStyle(.secondary)
                Spacer()
                HStack {
                    Spacer()
                    Button("Add an account") { started = true }
                        .keyboardShortcut(.defaultAction)
                }
            } else if case .saved(let account) = flow.phase {
                Text("\(account.label) added").font(.title2.weight(.semibold))
                Text(summary(for: account)).foregroundStyle(.secondary).monospacedDigit()
                Spacer()
                HStack {
                    Button("Add another") { flow.reset() }
                    Spacer()
                    Button("Done", action: done).keyboardShortcut(.defaultAction)
                }
            } else {
                KeyEntryView(flow: flow)
                Spacer()
            }
        }
        .padding(24)
        .frame(width: 440, height: 240)
        .foregroundStyle(.white)
        .background(Style.background)
    }

    private func summary(for account: Account) -> String {
        var parts: [String] = []
        if let plan = usage.plans[account.id] { parts.append(plan.plan.name) }
        if let fiveHour = usage.statuses[account.id]?.usage?.fiveHour {
            parts.append("\(Format.percent(fiveHour.fraction)) of the 5 hour window used")
        }
        if let usage = usage.statuses[account.id]?.usage {
            parts.append("\(Format.dollars(usage.monthlyRemaining)) left this month")
        }
        return parts.joined(separator: " · ")
    }
}
