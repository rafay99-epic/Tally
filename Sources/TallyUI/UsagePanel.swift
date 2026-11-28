import SwiftUI
import TallyModels
import TallyState

/// The popover under the status item: every account, enabled ones first, disabled ones dimmed.
/// Countdowns tick once a minute, and only while the panel is on screen.
public struct UsagePanel: View {
    @Environment(AccountStore.self) private var accounts
    @Environment(UsageStore.self) private var usage
    private let openAccounts: () -> Void
    private let quit: () -> Void

    public init(openAccounts: @escaping () -> Void, quit: @escaping () -> Void) {
        self.openAccounts = openAccounts
        self.quit = quit
    }

    public var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Command Code")
                    Spacer()
                    Text(updatedText(now: context.date)).monospacedDigit()
                }
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .padding(.bottom, 4)

                if accounts.accounts.isEmpty {
                    Text("No accounts yet.")
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 12)
                }
                ForEach(Array(sorted.enumerated()), id: \.element.id) { index, account in
                    if index > 0 { Divider().overlay(Style.separator) }
                    if account.isEnabled {
                        AccountUsageRow(
                            account: account,
                            status: usage.statuses[account.id],
                            plan: usage.plans[account.id],
                            monthly: usage.monthly(for: account.id),
                            now: context.date
                        )
                    } else {
                        HStack {
                            Text(account.label).fontWeight(.semibold)
                            Spacer()
                            Text("Disabled").font(.system(size: 11.5))
                        }
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                    }
                }

                Divider().overlay(Style.separator)
                HStack {
                    Button("Refresh") { Task { await usage.refresh() } }
                        .disabled(usage.isRefreshing)
                    Spacer()
                    Button("Accounts", action: openAccounts)
                    Spacer()
                    Button("Quit", action: quit)
                }
                .buttonStyle(.plain)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .padding(.top, 8)
            }
        }
        .font(.system(size: 12.5))
        .foregroundStyle(.white)
        .padding(12)
        .frame(width: 320)
        .background(Style.background)
    }

    private var sorted: [Account] {
        accounts.enabled + accounts.accounts.filter { !$0.isEnabled }
    }

    private func updatedText(now: Date) -> String {
        if usage.isRefreshing { return "Updating…" }
        return usage.lastRefresh.map { "Updated \(Format.ago($0, from: now))" } ?? ""
    }
}
