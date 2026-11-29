import SwiftUI
import TallyModels
import TallyState

/// The popover under the status item, in Vitals' menu bar panel layout: a header with the
/// focused account's 5 hour reading, one card per enabled account, then actions.
/// Countdowns tick once a minute, and only while the panel is on screen.
public struct UsagePanel: View {
    @Environment(AccountStore.self) private var accounts
    @Environment(UsageStore.self) private var usage
    @Environment(ModelUsageStore.self) private var models
    @Environment(Updater.self) private var updater
    private let openAccounts: () -> Void
    private let quit: () -> Void

    public init(openAccounts: @escaping () -> Void, quit: @escaping () -> Void) {
        self.openAccounts = openAccounts
        self.quit = quit
    }

    public var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            VStack(alignment: .leading, spacing: 12) {
                header(now: context.date)
                if accounts.accounts.isEmpty {
                    empty
                } else {
                    let roomiest = usage.roomiestAccountID
                    ForEach(accounts.enabled) { account in
                        AccountUsageCard(
                            account: account,
                            isFocused: accounts.enabled.count > 1 && accounts.focused?.id == account.id,
                            hasMostRoom: roomiest == account.id,
                            now: context.date
                        )
                    }
                    let disabled = accounts.accounts.count - accounts.enabled.count
                    if disabled > 0 {
                        Text(disabled == 1 ? "1 account turned off" : "\(disabled) accounts turned off")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                ModelsSection(models: models, now: context.date)
                updateRow
                Divider().opacity(0.5)
                actions
            }
            .padding(14)
            .frame(width: 380)
        }
    }

    // MARK: Header

    private func header(now: Date) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text("Command Code")
                        .font(.system(size: 15, weight: .semibold))
                    ChannelBadge()
                }
                if !accounts.enabled.isEmpty {
                    HStack(spacing: 5) {
                        Circle().fill(statusTint).frame(width: 6, height: 6)
                        Text(statusText(now: now))
                            .font(.caption.weight(.medium))
                            .monospacedDigit()
                    }
                    .capsuleTag(statusTint, fill: 0.14)
                }
            }
            Spacer()
            if let today = usage.todaySpend {
                VStack(alignment: .trailing, spacing: 1) {
                    Text(Format.dollars(today.cost))
                        .readout(.system(size: 24, weight: .semibold, design: .rounded))
                    Text(today.of == 1 ? "spent today"
                         : today.counted == today.of ? "spent today · all accounts"
                         : "spent today · \(today.counted) of \(today.of) accounts")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            } else if case .fiveHour(let window) = usage.menuBarSummary {
                VStack(alignment: .trailing, spacing: 1) {
                    Text("\(window.percent)%")
                        .readout(.system(size: 24, weight: .semibold, design: .rounded))
                        .foregroundStyle(Style.tint(for: window.fraction))
                    Text(accounts.enabled.count > 1 ? "5 hour · \(accounts.focused?.label ?? "")" : "5 hour used")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
    }

    private var statusTint: Color {
        let errors = accounts.enabled.compactMap { usage.statuses[$0.id]?.error }
        if errors.contains(.revoked) { return .red }
        return errors.isEmpty ? .green : .orange
    }

    private func statusText(now: Date) -> String {
        if usage.isRefreshing { return "Updating…" }
        guard let last = usage.lastRefresh else { return "Not checked yet" }
        return "Updated \(Format.ago(last, from: now))"
    }

    // MARK: Empty state

    private var empty: some View {
        VStack(spacing: 8) {
            IconTile(symbol: "key.horizontal", tint: .accentColor, size: 40, font: .system(size: 18, weight: .medium), cornerRadius: 10)
            Text("No accounts yet").font(.system(size: 13, weight: .semibold))
            Text("Add a Command Code API key to see its usage here.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button("Add Account", action: openAccounts)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .insetCard(fill: 0.4, border: 0.4, cornerRadius: 10)
    }

    // MARK: Update

    /// One line while a new release is available or installing; nothing otherwise.
    @ViewBuilder private var updateRow: some View {
        switch updater.status {
        case .available(let release):
            HStack(spacing: 8) {
                Image(systemName: "arrow.down.circle.fill").foregroundStyle(.green)
                Text("Tally \(release.version) is available").font(.system(size: 12, weight: .medium))
                Spacer()
                Button("Install") { Task { await updater.install() } }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
            .padding(10)
            .insetCard(fill: 0.4, border: 0.4, cornerRadius: 10)
        case .installFailed(let release, let message):
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                Text(message)
                    .font(.system(size: 12))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Try Again") { Task { await updater.install() } }
                    .controlSize(.small)
                    .accessibilityLabel("Try installing Tally \(release.version) again")
            }
            .padding(10)
            .insetCard(fill: 0.4, border: 0.4, cornerRadius: 10)
        case .installing(let release), .restartNeeded(let release):
            HStack(spacing: 8) {
                Image(systemName: "arrow.down.circle").foregroundStyle(.secondary)
                Text(updater.status == .installing(release)
                     ? "Installing \(release.version). Tally will restart in a moment."
                     : "Tally \(release.version) is installed. Quit and open Tally to finish.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(10)
            .insetCard(fill: 0.4, border: 0.4, cornerRadius: 10)
        default:
            EmptyView()
        }
    }

    // MARK: Actions

    private var actions: some View {
        HStack(spacing: 8) {
            Button(action: openAccounts) {
                Label("Settings", systemImage: "gearshape")
                    .font(.system(size: 12, weight: .medium))
            }
            .help("Settings (⌘,)")
            Spacer()
            Button { Task { await usage.refresh() } } label: {
                Image(systemName: "arrow.clockwise").font(.system(size: 12))
            }
            .disabled(usage.isRefreshing || accounts.enabled.isEmpty)
            .help("Check usage now (⌘R)")
            .accessibilityLabel("Check usage now")
            Button(action: quit) {
                Image(systemName: "power").font(.system(size: 12))
            }
            .help("Quit \(AppInfo.name) (⌘Q)")
            .accessibilityLabel("Quit \(AppInfo.name)")
        }
        .controlSize(.small)
    }
}
