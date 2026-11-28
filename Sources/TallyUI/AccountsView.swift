import SwiftUI
import TallyModels
import TallyState

/// The Accounts window, laid out like Vitals' Settings: an Accounts card (rename, turn on or off,
/// pick the menu bar account, drag to reorder, replace key, remove) and a General card.
public struct AccountsView: View {
    @Environment(AccountStore.self) private var accounts
    @Environment(UsageStore.self) private var usage
    @Environment(LoginItem.self) private var loginItem
    @State private var sheet: KeyFlow.Mode?
    @State private var removing: Account?

    public init() {}

    public var body: some View {
        @Bindable var usage = usage
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Accounts").font(.system(size: 24, weight: .bold))
                Spacer()
                Button { sheet = .add } label: { Label("Add Account", systemImage: "plus") }
                    .controlSize(.small)
            }
            .padding(.horizontal, 24)
            .padding(.top, 34)
            .padding(.bottom, 14)
            Divider().opacity(0.5)

            VStack(alignment: .leading, spacing: 18) {
                Card(title: "Command Code accounts", symbol: "person.2", tint: .blue) {
                    if accounts.accounts.isEmpty {
                        Text("No accounts yet. Add a Command Code API key to start.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    } else {
                        List {
                            ForEach(accounts.accounts) { account in
                                AccountRow(
                                    account: account,
                                    status: usage.statuses[account.id],
                                    plan: usage.plans[account.id]?.plan,
                                    isFocused: accounts.focused?.id == account.id,
                                    replaceKey: { sheet = .replace(account.id) },
                                    remove: { removing = account }
                                )
                                .listRowInsets(EdgeInsets(top: 3, leading: 0, bottom: 3, trailing: 0))
                                .listRowSeparator(.hidden)
                                .listRowBackground(Color.clear)
                            }
                            .onMove { accounts.move(fromOffsets: $0, toOffset: $1) }
                        }
                        .listStyle(.plain)
                        .scrollContentBackground(.hidden)
                        .frame(height: CGFloat(min(accounts.accounts.count, 4)) * 58)
                    }
                }

                Card(title: "General", symbol: "gearshape", tint: .gray) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Refresh").font(.system(size: 12.5))
                            Spacer()
                            Picker("Refresh", selection: $usage.refreshMinutes) {
                                ForEach(UsageStore.refreshChoices, id: \.self) { Text("Every \($0) minutes").tag($0) }
                            }
                            .labelsHidden()
                            .fixedSize()
                        }
                        HStack(alignment: .firstTextBaseline) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Launch at login").font(.system(size: 12.5))
                                if let error = loginItem.error {
                                    Text(error).font(.caption).foregroundStyle(.red)
                                }
                            }
                            Spacer()
                            Toggle("Launch at login", isOn: Binding(get: { loginItem.isEnabled }, set: { loginItem.set($0) }))
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.small)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(24)
        }
        .frame(width: 560, height: 520)
        .sheet(item: $sheet) { mode in
            KeyFlowSheet(mode: mode, accounts: accounts, usage: usage) { sheet = nil }
        }
        .confirmationDialog(
            "Remove \(removing?.label ?? "")?",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            presenting: removing
        ) { account in
            Button("Remove", role: .destructive) { accounts.remove(account.id) }
        } message: { _ in
            Text("Its key is deleted from the Keychain. Command Code keeps the key active.")
        }
    }
}

private struct AccountRow: View {
    @Environment(AccountStore.self) private var accounts
    @Environment(UsageStore.self) private var usage
    let account: Account
    let status: AccountStatus?
    let plan: Plan?
    let isFocused: Bool
    let replaceKey: () -> Void
    let remove: () -> Void
    @State private var label = ""
    @FocusState private var editing: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "line.3.horizontal")
                .font(.caption)
                .foregroundStyle(.tertiary)
                .help("Drag to reorder")

            Button { accounts.focusedID = account.id } label: { SelectionMark(selected: isFocused) }
                .buttonStyle(.plain)
                .disabled(!account.isEnabled)
                .help("Show in the menu bar")

            VStack(alignment: .leading, spacing: 3) {
                TextField("Label", text: $label)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13, weight: .semibold))
                    .focused($editing)
                    .onSubmit(commit)
                    .onChange(of: editing) { if !editing { commit() } }
                HStack(spacing: 6) {
                    HStack(spacing: 4) {
                        Circle().fill(statusTint).frame(width: 6, height: 6)
                        Text(statusText)
                    }
                    .font(.caption2.weight(.medium))
                    .capsuleTag(statusTint, fill: 0.14)
                    Text(([plan?.name, account.keyHint] as [String?]).compactMap { $0 }.joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Toggle("Enabled", isOn: Binding(get: { account.isEnabled }, set: { enabled in
                Task { await usage.setEnabled(account.id, enabled) }
            }))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)

            Menu {
                Button("Replace Key…", action: replaceKey)
                Button("Re-check") { Task { await usage.recheck(account.id) } }
                    .disabled(!account.isEnabled)
                Divider()
                Button("Remove…", role: .destructive, action: remove)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .insetCard(fill: isFocused ? 0.5 : 0.3, border: 0.4, cornerRadius: 9)
        .opacity(account.isEnabled ? 1 : 0.6)
        .onAppear { label = account.label }
        .onChange(of: account.label) { label = account.label }
    }

    private var statusText: String {
        guard account.isEnabled else { return "Off" }
        guard let status else { return "Not checked" }
        return status.error?.message ?? "OK"
    }

    private var statusTint: Color {
        guard account.isEnabled, status != nil else { return .secondary }
        return Style.tint(for: status?.error)
    }

    private func commit() {
        accounts.rename(account.id, to: label)
        label = accounts.accounts.first { $0.id == account.id }?.label ?? label
    }
}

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
                    Text("\(account.label) saved").font(.system(size: 15, weight: .semibold))
                }
                HStack {
                    if flow.mode == .add { Button("Add Another") { flow.reset() } }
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
        .frame(width: 440)
    }
}
