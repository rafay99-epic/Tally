import SwiftUI
import TallyModels
import TallyState

/// The popover under the status item: a pinned header, a scrolling middle capped so the panel
/// never passes 640 pt, and a pinned footer.
///
/// The middle holds one expanded card for each account that will cap (or, with none capping, the
/// menu bar account), a list of collapsed rows for the rest, then the cmd logs card. A click on a
/// row or a card's chevron overrides that choice until Tally quits.
/// Countdowns tick once a minute, and only while the panel is on screen.
public struct UsagePanel: View {
    @Environment(AccountStore.self) private var accounts
    @Environment(UsageStore.self) private var usage
    @Environment(ModelUsageStore.self) private var models
    @Environment(Updater.self) private var updater
    private let openAccounts: () -> Void
    private let openHistory: () -> Void
    private let quit: () -> Void
    @State private var expanded: [UUID: Bool] = [:]
    @State private var contentHeight: CGFloat = 0
    @State private var scrolled = false

    /// The scrolling middle's cap: 640 pt panel minus the pinned header and footer.
    private static let maxScrollHeight: CGFloat = 510

    public init(openAccounts: @escaping () -> Void, openHistory: @escaping () -> Void, quit: @escaping () -> Void) {
        self.openAccounts = openAccounts
        self.openHistory = openHistory
        self.quit = quit
    }

    public var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let now = context.date
            VStack(spacing: 0) {
                header(now: now)
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                    .padding(.bottom, 10)
                Divider().opacity(scrolled ? 1 : 0)
                ScrollView {
                    middle(now: now)
                        .padding(.horizontal, 16)
                        .padding(.top, 2)
                        .padding(.bottom, 10)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: min(contentHeight, Self.maxScrollHeight))
                .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > 1 } action: { scrolled = $1 }
                footer
                    .padding(.horizontal, 16)
                    .padding(.bottom, 14)
                    .padding(.top, 4)
            }
            .frame(width: 340)
        }
    }

    // MARK: Header

    private func header(now: Date) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text("Command Code").font(.system(size: 14, weight: .semibold))
                    ChannelBadge()
                }
                if !accounts.enabled.isEmpty, usage.offlineSince == nil {
                    subtitle(now: now)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            Spacer()
            if let today = usage.todaySpend {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("Today").font(.system(size: 12)).foregroundStyle(.secondary)
                    Text(Format.dollars(today.cost))
                        .readout(.system(size: 15, weight: .semibold))
                        .foregroundStyle(usage.engineStoppedAt == nil ? .primary : .secondary)
                    if today.of > 1 {
                        Text(today.counted == today.of ? "· all accounts" : "· \(today.counted) of \(today.of) accounts")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 1)
            }
        }
    }

    /// "Updated 1m ago", "Checking…", or the data's age with a clock while the engine is away.
    @ViewBuilder private func subtitle(now: Date) -> some View {
        if usage.engineStoppedAt != nil, let last = usage.lastRefresh {
            Label(Format.ago(last, from: now), systemImage: "clock").labelStyle(TightLabel())
        } else if usage.isRefreshing || usage.lastRefresh == nil {
            Text("Checking…")
        } else if let last = usage.lastRefresh {
            Text("Updated \(Format.ago(last, from: now))")
        }
    }

    // MARK: Middle

    @ViewBuilder private func middle(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if accounts.accounts.isEmpty {
                empty
            } else {
                let cards = usage.cards
                let offline = usage.offlineSince
                if let offline { offlineStrip(since: offline) }
                let anyCapping = cards.contains { $0.willCap && $0.isLive }
                let open = cards.filter { isExpanded($0, anyCapping: anyCapping) }
                let closed = cards.filter { !isExpanded($0, anyCapping: anyCapping) }
                ForEach(open) { card in
                    AccountUsageCard(card: card, tint: tint(card), now: now, offline: offline != nil) {
                        expanded[card.id] = false
                    }
                }
                if !closed.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(Array(closed.enumerated()), id: \.element.id) { index, card in
                            if index > 0 { Divider().opacity(0.6) }
                            AccountUsageRow(card: card, tint: tint(card), now: now, offline: offline != nil) {
                                expanded[card.id] = true
                            }
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .insetCard(fill: 0.4, border: 0.4, cornerRadius: 10)
                }
                let disabled = accounts.accounts.count - accounts.enabled.count
                if disabled > 0 {
                    Text(disabled == 1 ? "1 account turned off" : "\(disabled) accounts turned off")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            ModelsSection(models: models, stale: usage.engineStoppedAt != nil, now: now)
            updateRow
        }
    }

    /// The user's choice if they made one; else expanded when it will cap, or when nothing does
    /// and it's the menu bar account. A revoked or unread account starts collapsed.
    private func isExpanded(_ card: AccountCard, anyCapping: Bool) -> Bool {
        if let choice = expanded[card.id] { return choice }
        guard card.fiveHour != nil, !card.isRevoked else { return false }
        return anyCapping ? card.willCap : card.id == accounts.focused?.id
    }

    private func tint(_ card: AccountCard) -> Color {
        Style.accountTint(accounts.accounts.firstIndex { $0.id == card.id } ?? 0)
    }

    private func offlineStrip(since: Date) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "wifi.slash").font(.system(size: 11, weight: .medium))
            Text("Offline · data from \(Format.time(since))").font(.system(size: 12))
            Spacer()
            Button("Retry") { Task { await usage.refresh() } }
                .controlSize(.small)
                .disabled(usage.isRefreshing)
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .insetCard(fill: 0.4, border: 0.4, cornerRadius: 10)
    }

    // MARK: Empty state

    private var empty: some View {
        VStack(spacing: 8) {
            IconTile(symbol: "key.horizontal", tint: .secondary, size: 28, font: .system(size: 13, weight: .medium), cornerRadius: 7)
            Text("No accounts yet").font(.system(size: 13, weight: .semibold))
            Text("Add a Command Code key to see 5 hour, weekly and monthly use.")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Button("Add account…", action: openAccounts)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
        .padding(.horizontal, 12)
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

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: 6) {
            Button("Settings…", action: openAccounts)
                .controlSize(.small)
                .help("Settings ⌘,")
            Spacer()
            IconButton(symbol: "chart.bar", help: "History ⌘Y", action: openHistory)
                .keyboardShortcut("y")
                .disabled(accounts.accounts.isEmpty)
            IconButton(symbol: "arrow.clockwise", help: "Check now ⌘R") { Task { await usage.refresh() } }
                .disabled(usage.isRefreshing || accounts.enabled.isEmpty)
            IconButton(symbol: "power", help: "Quit \(AppInfo.name) ⌘Q", action: quit)
        }
    }
}
