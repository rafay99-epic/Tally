import SwiftUI
import TallyModels
import TallyState

/// Tally's settings window, in Vitals' card layout: Accounts (live status, menu bar account,
/// on/off, reorder, rename, replace key, remove), General (refresh, launch at login), Menu bar
/// (label style and account), Alerts, Diagnostics, Updates and About. The window takes its
/// content's height up to a cap, then scrolls.
public struct SettingsView: View {
    @Environment(AccountStore.self) private var accounts
    @Environment(UsageStore.self) private var usage
    @Environment(LoginItem.self) private var loginItem
    @Environment(Updater.self) private var updater
    @State private var sheet: KeyFlow.Mode?
    @State private var removing: Account?
    /// Measured after the first layout. It starts at the cap so the window is first sized and
    /// centered at full height; shrinking to fit keeps the top edge, so it stays on screen.
    @State private var contentHeight: CGFloat = Self.maxHeight
    private let appIcon: Image

    /// Tallest the window gets before the cards scroll, so it fits a 13 inch screen.
    private static let maxHeight: CGFloat = 720

    /// `appIcon` is the app's own icon, passed in so this view stays free of AppKit.
    public init(appIcon: Image) {
        self.appIcon = appIcon
    }

    public var body: some View {
        @Bindable var usage = usage
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider().opacity(0.5)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    accountsCard
                    generalCard
                    MenuBarCard()
                    AlertsCard()
                    DiagnosticsCard()
                    updatesCard
                    aboutCard
                }
                .padding(24)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(contentHeight, Self.maxHeight))
        }
        .frame(width: 560)
        .sheet(item: $sheet) { mode in
            KeyFlowSheet(mode: mode, accounts: accounts, usage: usage) { sheet = nil }
        }
        .confirmationDialog(
            "Remove \(removing?.label ?? "this account")?",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            presenting: removing
        ) { account in
            Button("Remove Account", role: .destructive) { accounts.remove(account.id) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Tally deletes its key from your Keychain. The key itself stays active in Command Code.")
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 12) {
            appIcon
                .resizable()
                .frame(width: 52, height: 52)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 7) {
                    Text("Settings").font(.system(size: 22, weight: .bold))
                    ChannelBadge()
                }
                Text(summary).font(.callout).foregroundStyle(.secondary).monospacedDigit()
            }
            Spacer()
        }
        .padding(.horizontal, 24)
        .padding(.top, 30)
        .padding(.bottom, 14)
    }

    private var summary: String {
        let total = accounts.accounts.count
        guard total > 0 else { return "Add an account to get started" }
        let on = accounts.enabled.count
        let counted = total == 1 ? "1 account" : "\(total) accounts"
        return on == total ? counted : "\(counted), \(on) on"
    }

    // MARK: Accounts

    private var accountsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 9) {
                IconTile(symbol: "person.2", tint: .blue)
                Text("Accounts").font(.system(size: 13, weight: .semibold))
                Spacer()
                Button { sheet = .add } label: { Label("Add Account", systemImage: "plus") }
                    .controlSize(.small)
            }

            if accounts.accounts.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("See each account's 5 hour, weekly and monthly usage in the menu bar.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Button("Add Your First Account") { sheet = .add }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
            } else {
                VStack(spacing: 6) {
                    ForEach(accounts.accounts) { account in
                        AccountRow(
                            account: account,
                            canReorder: accounts.accounts.count > 1,
                            replaceKey: { sheet = .replace(account.id) },
                            remove: { removing = account }
                        )
                    }
                }
                if accounts.accounts.count > 1 {
                    Text("Drag accounts to reorder them. The account marked In menu bar is the one the menu bar shows.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .insetCard(fill: 0.35)
    }

    // MARK: General

    private var generalCard: some View {
        @Bindable var usage = usage
        return Card(title: "General", symbol: "gearshape", tint: .gray) {
            VStack(alignment: .leading, spacing: 12) {
                row("Check usage", caption: "Tally also checks when you open the menu, and after the Mac wakes.") {
                    Picker("Check usage", selection: $usage.refreshMinutes) {
                        ForEach(UsageStore.refreshChoices, id: \.self) { Text("Every \($0) minutes").tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                Divider().opacity(0.5)
                row("Launch at login", caption: loginItem.error ?? "Start Tally in the menu bar when you log in.") {
                    Toggle("Launch at login", isOn: Binding(get: { loginItem.isEnabled }, set: { loginItem.set($0) }))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                }
            }
        }
    }

    // MARK: Updates

    private var updatesCard: some View {
        @Bindable var updater = updater
        return Card(title: "Updates", symbol: "arrow.down.circle", tint: .green) {
            VStack(alignment: .leading, spacing: 12) {
                if updater.isEnabled {
                    row("Check automatically", caption: "Looks for a new release when Tally opens and every 6 hours.") {
                        Toggle("Check automatically", isOn: $updater.checksAutomatically)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }
                    Divider().opacity(0.5)
                    row("Tally \(updater.currentVersion)", caption: updateCaption) {
                        if let release = updater.available {
                            Button("Install \(release.version)") { Task { await updater.install() } }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                        } else {
                            Button("Check Now") { Task { await updater.check() } }
                                .controlSize(.small)
                                .disabled(updater.isBusy)
                        }
                    }
                } else {
                    Text(AppInfo.isDev ? "Dev builds don't update. Run ./dev.sh to build a newer one."
                         : "Only release builds update. Build with ./build.sh or install a release.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var updateCaption: String {
        switch updater.status {
        case .idle: "Updates come from Tally's GitHub releases, signed by Syntax Labs."
        case .checking: "Checking for updates…"
        case .upToDate:
            "You're up to date" + (updater.lastChecked.map { ". Checked \($0.formatted(date: .omitted, time: .shortened))." } ?? ".")
        case .available(let release): "Tally \(release.version) is available. Tally restarts to finish installing."
        case .installFailed(_, let message): message
        case .installing(let release): "Installing \(release.version). Tally will restart in a moment."
        case .restartNeeded(let release): "Tally \(release.version) is installed. Quit Tally and open it again to finish."
        case .failed(let message): message
        }
    }

    private func row(_ label: String, caption: String, @ViewBuilder control: () -> some View) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(label).font(.system(size: 12.5))
                Text(caption).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            control()
        }
    }

    // MARK: About

    /// "Tally 0.3", or "Tally Dev 0.3-dev · main@1a2b3c4" so a dev build names its checkout.
    private var versionLine: String {
        let line = "\(AppInfo.name) \(AppInfo.version)"
        return AppInfo.buildInfo.map { "\(line) · \($0)" } ?? line
    }

    private var aboutCard: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(versionLine)
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .textSelection(.enabled)
                Text("Reads usage with your API keys. Keys stay in your Keychain.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Link("Command Code Studio", destination: URL(string: "https://commandcode.ai/studio")!)
                .font(.caption)
        }
        .padding(.horizontal, 4)
    }
}

// MARK: - Account row

private struct AccountRow: View {
    @Environment(AccountStore.self) private var accounts
    @Environment(UsageStore.self) private var usage
    @Environment(\.openURL) private var openURL
    let account: Account
    let canReorder: Bool
    let replaceKey: () -> Void
    let remove: () -> Void
    @State private var label = ""
    @State private var isDropTarget = false
    @FocusState private var editing: Bool

    private var isFocused: Bool { accounts.focused?.id == account.id }
    private var status: AccountStatus? { usage.statuses[account.id] }

    var body: some View {
        HStack(spacing: 10) {
            if canReorder {
                Image(systemName: "line.3.horizontal")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .frame(width: 14)
                    .help("Drag to reorder")
                    .accessibilityHidden(true)
            }
            IconTile(symbol: "terminal", tint: account.isEnabled ? Style.tint(for: status?.error) : .secondary,
                     size: 30, font: .system(size: 13, weight: .medium), cornerRadius: 8)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    TextField("Account name", text: $label)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13, weight: .semibold))
                        .focused($editing)
                        .onSubmit(commit)
                        .onChange(of: editing) { if !editing { commit() } }
                        .fixedSize()
                        .accessibilityLabel("Account name")
                    if isFocused && accounts.enabled.count > 1 {
                        Label("In menu bar", systemImage: "menubar.rectangle")
                            .font(.caption2.weight(.semibold))
                            .capsuleTag(.accentColor)
                    }
                    if let plan = usage.plans[account.id]?.plan {
                        Text(plan.name).font(.caption2.weight(.semibold)).capsuleTag(.secondary, fill: 0.12)
                    }
                }
                statusLine
                Text(account.keyHint).font(.caption2).foregroundStyle(.tertiary).monospaced()
            }

            Spacer(minLength: 8)

            Toggle("Track \(account.label)", isOn: Binding(get: { account.isEnabled }, set: { enabled in
                Task { await usage.setEnabled(account.id, enabled) }
            }))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
            .help(account.isEnabled ? "Stop checking this account" : "Start checking this account")

            Menu {
                Button("Show in Menu Bar") { accounts.focusedID = account.id }
                    .disabled(isFocused || !account.isEnabled)
                Button("Rename") { editing = true }
                Button("Check Now") { Task { await usage.recheck(account.id) } }
                    .disabled(!account.isEnabled)
                if let studio = usage.studioURL(for: account.id) {
                    Button("Open in Command Code Studio") { openURL(studio) }
                }
                Divider()
                Button("Replace Key…", action: replaceKey)
                Button("Remove…", role: .destructive, action: remove)
            } label: {
                Image(systemName: "ellipsis.circle").font(.system(size: 14))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("More actions for \(account.label)")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(isDropTarget ? AnyShapeStyle(Color.accentColor.opacity(0.12)) : AnyShapeStyle(.quaternary.opacity(0.3)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(isDropTarget ? AnyShapeStyle(Color.accentColor.opacity(0.6)) : AnyShapeStyle(.separator.opacity(0.4)))
        )
        .opacity(account.isEnabled ? 1 : 0.65)
        .contentShape(Rectangle())
        .draggable(account.id.uuidString) {
            Label(account.label, systemImage: "terminal").padding(6)
        }
        .dropDestination(for: String.self) { items, _ in
            guard canReorder, let id = items.first.flatMap(UUID.init(uuidString:)) else { return false }
            accounts.move(id, onto: account.id)
            return true
        } isTargeted: { isDropTarget = $0 && canReorder }
        .onAppear { label = account.label }
        .onChange(of: account.label) { label = account.label }
    }

    /// Live usage when the account reads fine; otherwise what is wrong and what to do about it.
    @ViewBuilder
    private var statusLine: some View {
        if !account.isEnabled {
            Text("Off. Turn it on to check usage.").font(.caption).foregroundStyle(.secondary)
        } else if let error = status?.error {
            Label(Self.advice(for: error), systemImage: error == .revoked ? "key.slash" : "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(Style.tint(for: error))
        } else if let reading = status?.usage {
            Text(Self.summary(reading, monthly: usage.monthly(for: account.id)))
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        } else {
            Text("Checking…").font(.caption).foregroundStyle(.secondary)
        }
    }

    static func summary(_ reading: Usage, monthly: UsageWindow?) -> String {
        var parts: [String] = []
        if let fiveHour = reading.fiveHour { parts.append("\(fiveHour.percent)% of 5 hour") }
        if let weekly = reading.weekly { parts.append("\(weekly.percent)% of week") }
        parts.append("\(Format.dollars(reading.monthlyRemaining)) left this month")
        return parts.joined(separator: " · ")
    }

    /// What happened and how to fix it, in one line.
    static func advice(for error: FetchError) -> String {
        switch error {
        case .revoked: "Command Code no longer accepts this key. Replace the key to keep tracking."
        case .keychain: "Tally can't read the key from your Keychain. Check now and choose Always Allow."
        case .offline: "Can't reach Command Code. Tally tries again on the next check."
        case .server(let code): "Command Code had a problem (error \(code)). Tally tries again on the next check."
        case .unreadable: "Command Code changed how it reports usage. A Tally update will fix this."
        }
    }

    private func commit() {
        accounts.rename(account.id, to: label)
        label = accounts.accounts.first { $0.id == account.id }?.label ?? label
    }
}

// MARK: - Add and replace

/// "Add Account" and "Replace Key" share the onboarding key entry.
private struct KeyFlowSheet: View {
    @State private var flow: KeyFlow
    private let close: () -> Void

    init(mode: KeyFlow.Mode, accounts: AccountStore, usage: UsageStore, close: @escaping () -> Void) {
        _flow = State(initialValue: KeyFlow(mode: mode, accounts: accounts, usage: usage))
        self.close = close
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if case .saved(let account) = flow.phase {
                HStack(spacing: 12) {
                    IconTile(symbol: "checkmark.seal.fill", tint: .green, size: 36, font: .system(size: 16, weight: .medium), cornerRadius: 9)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(flow.mode == .add ? "\(account.label) added" : "Key replaced for \(account.label)")
                            .font(.system(size: 15, weight: .semibold))
                        Text("Usage shows in the menu bar.").font(.callout).foregroundStyle(.secondary)
                    }
                }
                HStack {
                    if flow.mode == .add { Button("Add Another Account") { flow.reset() } }
                    Spacer()
                    Button("Done", action: close)
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                }
            } else {
                KeyEntryView(flow: flow, cancel: close)
            }
        }
        .padding(20)
        .frame(width: 460)
    }
}
