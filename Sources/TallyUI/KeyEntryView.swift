import SwiftUI
import TallyState

/// Paste a key, optionally name it, save. The key is checked against Command Code before
/// anything is stored. Used by onboarding, "Add Account" and "Replace Key".
struct KeyEntryView: View {
    @Bindable var flow: KeyFlow
    var cancel: (() -> Void)?

    var body: some View {
        Card(title: flow.mode == .add ? "Command Code API key" : "New API key", symbol: "key.horizontal", tint: .accentColor) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    SecureField("user_…", text: $flow.key)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(submit)
                    PasteButton(payloadType: String.self) { strings in
                        if let pasted = strings.first { flow.key = pasted }
                    }
                    .labelStyle(.iconOnly)
                    .help("Paste from the clipboard")
                }
                if flow.mode == .add {
                    TextField("Label (optional, defaults to the plan name)", text: $flow.label)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(submit)
                }
                if case .failed(let message) = flow.phase {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }

        HStack {
            if flow.mode == .add, let cliKey = flow.cliKey {
                Button {
                    flow.key = cliKey
                    submit()
                } label: {
                    Label("Use my cmd login", systemImage: "terminal")
                }
                .disabled(flow.phase == .validating)
            }
            Spacer()
            if flow.phase == .validating {
                Text("Checking…").font(.callout).foregroundStyle(.secondary)
            }
            if let cancel {
                Button("Cancel", action: cancel).keyboardShortcut(.cancelAction)
            }
            Button("Save", action: submit)
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!flow.canSubmit)
        }
    }

    private func submit() {
        Task { await flow.submit() }
    }
}
