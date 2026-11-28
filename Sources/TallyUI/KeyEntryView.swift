import SwiftUI
import TallyState

/// Paste a key, optionally name it, save. The key is checked against Command Code before
/// anything is stored. Used by onboarding, "Add account" and "Replace key".
struct KeyEntryView: View {
    @Bindable var flow: KeyFlow

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(flow.mode == .add ? "Paste a Command Code API key" : "Paste the new key")
                .font(.headline)
            HStack {
                SecureField("user_…", text: $flow.key)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(submit)
                PasteButton(payloadType: String.self) { strings in
                    if let pasted = strings.first { flow.key = pasted }
                }
                .labelStyle(.iconOnly)
            }
            if flow.mode == .add {
                TextField("Label (optional, defaults to the plan name)", text: $flow.label)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(submit)
            }
            if case .failed(let message) = flow.phase {
                Text(message).foregroundStyle(Style.bad).font(.callout)
            }
            HStack {
                if flow.mode == .add, let cliKey = flow.cliKey {
                    Button("Use my cmd login") {
                        flow.key = cliKey
                        submit()
                    }
                    .disabled(flow.phase == .validating)
                }
                Spacer()
                if flow.phase == .validating {
                    Text("Checking…").foregroundStyle(.secondary)
                }
                Button("Save", action: submit)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!flow.canSubmit)
            }
        }
    }

    private func submit() {
        Task { await flow.submit() }
    }
}
