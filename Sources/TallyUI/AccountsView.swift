import SwiftUI
import TallyModels
import TallyState

/// The Accounts window: every account (rename, enable, focus, reorder, replace key, remove),
/// then refresh interval and launch at login.
public struct AccountsView: View {
    @Environment(AccountStore.self) private var accounts
    @Environment(UsageStore.self) private var usage
    @Environment(LoginItem.self) private var loginItem
    @State private var sheet: KeyFlow.Mode?
    @State private var removing: Account?

    public init() {}

    public var body: some View {
        @Bindable var usage = usage
        VStack(alignment: .leading, spacing: 0) {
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
                }
                .onMove { accounts.move(fromOffsets: $0, toOffset: $1) }
            }
            .scrollContentBackground(.hidden)
            .overlay {
                if accounts.accounts.isEmpty { Text("No accounts yet.").foregroundStyle(.secondary) }
            }

            Divider().overlay(Style.separator)
            Form {
                HStack {
                    Button("Add account") { sheet = .add }
                    Spacer()
                }
                Picker("Refresh", selection: $usage.refreshMinutes) {
                    ForEach(UsageStore.refreshChoices, id: \.self) { Text("Every \($0) min").tag($0) }
                }
                Toggle("Launch at login", isOn: Binding(get: { loginItem.isEnabled }, set: { loginItem.set($0) }))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                if let error = loginItem.error {
                    Text(error).font(.callout).foregroundStyle(Style.bad)
                }
            }
            .formStyle(.columns)
            .padding(16)
        }
        .frame(width: 520, height: 420)
        .foregroundStyle(.white)
        .background(Style.background)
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
                .foregroundStyle(.tertiary)
                .help("Drag to reorder")

            Button { accounts.focusedID = account.id } label: {
                Image(systemName: isFocused ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(isFocused ? Color.accentColor : .secondary)
            }
            .buttonStyle(.plain)
            .disabled(!account.isEnabled)
            .help("Show in the menu bar")

            VStack(alignment: .leading, spacing: 2) {
                TextField("Label", text: $label)
                    .textFieldStyle(.plain)
                    .fontWeight(.semibold)
                    .focused($editing)
                    .onSubmit(commit)
                    .onChange(of: editing) { if !editing { commit() } }
                HStack(spacing: 5) {
                    Circle().fill(statusColor).frame(width: 6, height: 6)
                    Text(([statusText, plan?.name, account.keyHint] as [String?]).compactMap { $0 }.joined(separator: " · "))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer()

            Toggle("", isOn: Binding(get: { account.isEnabled }, set: { enabled in
                Task { await usage.setEnabled(account.id, enabled) }
            }))
            .toggleStyle(.switch)
            .controlSize(.small)
            .labelsHidden()

            Menu {
                Button("Replace key…", action: replaceKey)
                Button("Re-check") { Task { await usage.recheck(account.id) } }
                    .disabled(!account.isEnabled)
                Divider()
                Button("Remove…", role: .destructive, action: remove)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .padding(.vertical, 4)
        .onAppear { label = account.label }
        .onChange(of: account.label) { label = account.label }
    }

    private var statusText: String {
        guard account.isEnabled else { return "Disabled" }
        guard let status else { return "Not checked" }
        return status.error?.message ?? "OK"
    }

    /// Shape and text carry the state too; the dot is a glance aid, not the only signal.
    private var statusColor: Color {
        guard account.isEnabled, let status else { return .secondary }
        switch status.error {
        case nil: return .green
        case .revoked?: return Style.bad
        default: return Style.warn
        }
    }

    private func commit() {
        accounts.rename(account.id, to: label)
        label = accounts.accounts.first { $0.id == account.id }?.label ?? label
    }
}

/// "Add account" and "Replace key" share the onboarding key entry.
private struct KeyFlowSheet: View {
    @State private var flow: KeyFlow
    private let close: () -> Void

    init(mode: KeyFlow.Mode, accounts: AccountStore, usage: UsageStore, close: @escaping () -> Void) {
        _flow = State(initialValue: KeyFlow(mode: mode, accounts: accounts, usage: usage))
        self.close = close
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if case .saved(let account) = flow.phase {
                Text("\(account.label) saved").font(.headline)
                HStack {
                    if flow.mode == .add { Button("Add another") { flow.reset() } }
                    Spacer()
                    Button("Done", action: close).keyboardShortcut(.defaultAction)
                }
            } else {
                KeyEntryView(flow: flow)
                HStack {
                    Spacer()
                    Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                }
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}
