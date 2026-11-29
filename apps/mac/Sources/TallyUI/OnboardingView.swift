import SwiftUI
import TallyModels
import TallyState

/// First launch: welcome, paste a key, it is validated and saved, then add another or finish.
public struct OnboardingView: View {
    @Environment(UsageStore.self) private var usage
    @State private var flow: KeyFlow
    @State private var started = false
    private let appIcon: Image
    private let done: () -> Void

    /// `appIcon` is the app's own icon, passed in so this view stays free of AppKit.
    public init(accounts: AccountStore, usage: UsageStore, appIcon: Image, done: @escaping () -> Void) {
        _flow = State(initialValue: KeyFlow(accounts: accounts, usage: usage))
        self.appIcon = appIcon
        self.done = done
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !started {
                welcome
            } else if case .saved(let account) = flow.phase {
                saved(account)
            } else {
                header(symbol: "key.horizontal", tint: .accentColor, title: "Add an account",
                       subtitle: "Tally checks the key with Command Code before saving it to your Keychain.")
                KeyEntryView(flow: flow)
            }
        }
        .padding(.horizontal, 28)
        .padding(.top, 36)
        .padding(.bottom, 24)
        .frame(width: 480, height: 360, alignment: .top)
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 14) {
                appIcon.resizable().frame(width: 64, height: 64).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 7) {
                        Text("Welcome to Tally").font(.system(size: 22, weight: .bold))
                        ChannelBadge()
                    }
                    Text("Command Code usage for every account, right in your menu bar.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                feature("menubar.rectangle", "5 hour usage of the account you pick, always visible")
                feature("chart.bar.xaxis", "Weekly and monthly limits with reset times, one click away")
                feature("person.2", "As many accounts as you have keys, kept in your Keychain")
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .insetCard(fill: 0.35)
            Spacer(minLength: 0)
            HStack {
                Spacer()
                Button("Add Account") { started = true }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func saved(_ account: Account) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            header(symbol: "checkmark.seal.fill", tint: .green, title: "\(account.label) added", subtitle: summary(for: account))
            Spacer(minLength: 0)
            HStack {
                Button("Add Another") { flow.reset() }
                    .controlSize(.large)
                Spacer()
                Button("Done", action: done)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func header(symbol: String, tint: Color, title: String, subtitle: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            IconTile(symbol: symbol, tint: tint, size: 48, font: .system(size: 22, weight: .medium), cornerRadius: 12)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 22, weight: .bold))
                Text(subtitle).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func feature(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 10) {
            IconTile(symbol: symbol, tint: .accentColor, size: 22, font: .system(size: 11, weight: .medium), cornerRadius: 6)
            Text(text).font(.system(size: 12.5))
        }
    }

    private func summary(for account: Account) -> String {
        var parts: [String] = []
        if let plan = usage.plans[account.id] { parts.append(plan.plan.name) }
        if let reading = usage.statuses[account.id]?.usage {
            if let fiveHour = reading.fiveHour { parts.append("\(fiveHour.percent)% of the 5 hour window used") }
            parts.append("\(Format.dollars(reading.monthlyRemaining)) left this month")
        }
        return parts.joined(separator: " · ")
    }
}
