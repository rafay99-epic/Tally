import SwiftUI
import TallyState

// Settings' Menu bar, Alerts and Diagnostics cards. Every value comes from the engine's snapshot
// or doctor report; changes go back as engine calls.

// MARK: - Menu bar

/// The label style as standard radios, and the account it follows. "Next cap" picks its own
/// account, so the Account picker hides for it.
struct MenuBarCard: View {
    @Environment(AccountStore.self) private var accounts
    @Environment(UsageStore.self) private var usage

    var body: some View {
        @Bindable var usage = usage
        Card(title: "Menu bar", symbol: "menubar.rectangle", tint: .blue) {
            VStack(alignment: .leading, spacing: 12) {
                Picker("Label", selection: $usage.labelStyle) {
                    ForEach(MenuBarStyle.allCases) { style in
                        VStack(alignment: .leading, spacing: 1) {
                            Text(title(style)).font(.system(size: 12.5))
                            Text(subtitle(style)).font(.caption).foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 2)
                        .tag(style)
                    }
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
                Text("The label never shows a name. Hover it to see the account.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if usage.labelStyle.usesAccount, accounts.enabled.count > 1 {
                    Divider().opacity(0.5)
                    SettingRow(title: "Account") { accountMenu }
                }
            }
        }
    }

    /// Enabled accounts; a revoked one is a disabled item with "Key revoked" under its name.
    private var accountMenu: some View {
        Menu(accounts.focused?.label ?? "None") {
            ForEach(accounts.enabled) { account in
                let revoked = accounts.isRevoked(account.id)
                Button {
                    accounts.focusedID = account.id
                } label: {
                    if accounts.focused?.id == account.id { Image(systemName: "checkmark") }
                    Text(account.label)
                    if revoked { Text("Key revoked") }
                }
                .disabled(revoked)
            }
        }
        .fixedSize()
        .controlSize(.small)
    }

    private func title(_ style: MenuBarStyle) -> String {
        switch style {
        case .focused: "5 hour"
        case .ring: "5 hour, ring only"
        case .nextCap: "Next cap"
        case .weekly: "Weekly"
        }
    }

    private func subtitle(_ style: MenuBarStyle) -> String {
        let name = accounts.focused?.label ?? "The menu bar account"
        return switch style {
        case .focused, .ring: "\(name), 5 hour"
        case .nextCap: "Whichever account caps soonest. If none will cap, the highest 5 hour use."
        case .weekly: "\(name), weekly"
        }
    }
}

// MARK: - Alerts

/// When the engine alerts: the 5 hour popup (Off, Will cap before reset, Reaches N%) and the
/// revoked key toggle. Alerts apply to every account that's on. With notifications turned off
/// for Tally, the controls dim and the card says how to turn them on.
struct AlertsCard: View {
    @Environment(UsageStore.self) private var usage
    @Environment(NotificationPermission.self) private var permission: NotificationPermission?
    @Environment(\.openURL) private var openURL

    private var denied: Bool { permission?.status == .denied }

    var body: some View {
        @Bindable var usage = usage
        Card(title: "Alerts", symbol: "bell", tint: .teal) {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 12) {
                    SettingRow(title: "Alert when 5 hour use…", subtitle: "For every account that's on") {
                        Picker("Alert when 5 hour use", selection: $usage.alert) {
                            Text("Off").tag(AlertChoice.off)
                            Text("Will cap before reset").tag(AlertChoice.willCap)
                            Divider()
                            ForEach(AlertChoice.thresholds, id: \.self) { Text("Reaches \($0)%").tag(AlertChoice.threshold($0)) }
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                    Divider().opacity(0.5)
                    SettingRow(title: "Key revoked", subtitle: "When Command Code stops accepting a key") {
                        Toggle("Key revoked", isOn: $usage.alertRevoked)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }
                }
                .opacity(denied ? 0.45 : 1)
                notifications
            }
        }
        .task { await permission?.refresh() }
        .onChange(of: usage.alert) {
            // Turning an alert on makes the app ask; read the answer once the prompt has had a moment.
            Task {
                try? await Task.sleep(for: .seconds(2))
                await permission?.refresh()
            }
        }
    }

    @ViewBuilder private var notifications: some View {
        switch permission?.status {
        case .denied?:
            HStack(spacing: 8) {
                Image(systemName: "bell.slash").foregroundStyle(.orange)
                Text("Notifications are off for \(AppInfo.name)").font(.system(size: 12))
                Spacer()
                Button("Turn on in System Settings") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") { openURL(url) }
                }
                .controlSize(.small)
            }
            .padding(10)
            .insetCard(fill: 0.3, border: 0.4, cornerRadius: 8)
        case .allowed(let banners, let sound)?:
            Divider().opacity(0.5)
            Label("Notifications allowed: \(banners ? "banners" : "alerts"), \(sound ? "with sound" : "no sound")", systemImage: "checkmark.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .notAsked?:
            Divider().opacity(0.5)
            Label("\(AppInfo.name) asks to show notifications when you turn an alert on.", systemImage: "bell")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .unknown?, nil:
            EmptyView()
        }
    }
}

// MARK: - Diagnostics

/// Engine, logs, the `tally` command and Copy diagnostics, each row with a fixed tile. State is in
/// the subtitle and buttons, never in the tile.
struct DiagnosticsCard: View {
    @Environment(UsageStore.self) private var usage
    @Environment(\.openURL) private var openURL
    @State private var installing = false
    @State private var installFailure: EngineStore.InstallFailure?

    private var engine: EngineStore { usage.engine }

    var body: some View {
        Card(title: "Diagnostics", symbol: "stethoscope", tint: .gray) {
            VStack(alignment: .leading, spacing: 12) {
                TimelineView(.periodic(from: .now, by: 60)) { context in engineRow(now: context.date) }
                Divider().opacity(0.5)
                logsRow
                Divider().opacity(0.5)
                cliRow
                Divider().opacity(0.5)
                SettingRow(title: "Copy diagnostics", subtitle: "Versions and recent errors, never keys", symbol: "doc.on.clipboard", tint: .teal) {
                    CopyButton(title: "Copy", help: "Copies the engine's report for a bug report") {
                        guard let text = await engine.diagnostics(appVersion: AppInfo.version) else { return false }
                        Pasteboard.copy(text)
                        return true
                    }
                }
            }
        }
        .task { await engine.loadDoctor() }
        .onChange(of: engine.connection) { Task { await engine.loadDoctor() } }
    }

    // MARK: Engine

    /// Fixed title "Engine"; running, restarting or stopped is in the subtitle.
    private func engineRow(now: Date) -> some View {
        let (subtitle, failed): (String, Bool) = {
            if engine.isRestarting { return ("Restarting…", false) }
            if case .failed(let message) = engine.connection { return (message, true) }
            if let stopped = engine.stoppedAt { return ("Stopped at \(Format.time(stopped)) after an error", true) }
            guard engine.connection == .connected, let info = engine.info else { return ("Starting…", false) }
            let started = Date(timeIntervalSince1970: info.startedAt / 1000)
            return ("Running · port \(info.port) · up \(Format.uptime(now.timeIntervalSince(started)))", false)
        }()
        return SettingRow(title: "Engine", subtitle: subtitle, symbol: "engine.combustion", tint: .blue, subtitleTint: failed ? .red : nil) {
            HStack(spacing: 6) {
                if failed {
                    Button("View log") { openURL(engine.log.directory) }
                }
                Button("Restart") { engine.restart() }
                    .disabled(engine.isRestarting)
            }
            .controlSize(.small)
        }
    }

    // MARK: Logs

    private var logsRow: some View {
        let logs = engine.doctor?.logs
        let subtitle: String = switch logs {
        case nil: "Checking…"
        case let logs? where logs.bytes > 0:
            [Format.bytes(logs.bytes), logs.since.map { "since \(Format.day(Date(timeIntervalSince1970: $0 / 1000)))" }]
                .compactMap(\.self).joined(separator: " · ")
        default: "No logs yet: \((engine.log.directory.path as NSString).abbreviatingWithTildeInPath) is empty"
        }
        return SettingRow(title: "Logs", subtitle: subtitle, symbol: "doc.text", tint: .gray) {
            Button("Reveal") { openURL(engine.log.directory) }
                .controlSize(.small)
                .disabled((logs?.bytes ?? 0) == 0)
        }
    }

    // MARK: Command line tool

    private var cliRow: some View {
        let cli = engine.doctor?.cli
        let (subtitle, failed): (String, Bool) = {
            if installing { return ("Installing…", false) }
            if let installFailure { return ("Couldn't install: \(installFailure.message)", true) }
            guard let cli else { return ("Checking…", false) }
            if let path = cli.installedAt { return ("Installed at \(path)", false) }
            if cli.binary == nil { return ("This engine runs from source; use pnpm tally", false) }
            return ("tally is not on your PATH", false)
        }()
        return SettingRow(title: "Command line tool", subtitle: subtitle, symbol: "terminal", tint: .purple, subtitleTint: failed ? .red : nil) {
            HStack(spacing: 6) {
                if let failure = installFailure {
                    // Fallbacks: run the command by hand, or link into a folder that needs no admin rights.
                    if let command = failure.command {
                        CopyButton(title: "Copy command", help: command) {
                            Pasteboard.copy(command)
                            return true
                        }
                    }
                    if !failure.dir.hasSuffix("/.local/bin") {
                        Button("Use ~/.local/bin") { install(into: "~/.local/bin") }
                            .help("Links tally into ~/.local/bin, which needs no admin password")
                    }
                } else if let path = cli?.installedAt {
                    Button("Reveal") { openURL(URL(filePath: path).deletingLastPathComponent()) }
                } else if cli?.binary != nil {
                    Button("Install") { install(into: nil) }
                        .disabled(installing)
                        .help("Links tally into /usr/local/bin")
                }
            }
            .controlSize(.small)
        }
    }

    private func install(into dir: String?) {
        installing = true
        Task {
            installFailure = await engine.installCli(into: dir)
            installing = false
        }
    }
}
