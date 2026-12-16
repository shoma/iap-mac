import SwiftUI
import IAPMacCore

@MainActor
private final class ConnectionFormState: ObservableObject {
    @Published var draft: TunnelConnection
    @Published var remotePortText: String
    @Published var localPortText: String

    init(initialConnection: TunnelConnection) {
        self.draft = initialConnection
        self.remotePortText = String(initialConnection.remotePort)
        self.localPortText = String(initialConnection.localPort)
    }

    var parsedConnection: TunnelConnection {
        var copy = draft
        copy.remotePort = Int(remotePortText.trimmingCharacters(in: .whitespaces)) ?? -1
        let trimmedLocal = localPortText.trimmingCharacters(in: .whitespaces)
        copy.localPort = trimmedLocal.isEmpty ? 0 : (Int(trimmedLocal) ?? -1)
        return copy
    }
}

struct ConnectionFormSheet: View {
    let title: String
    let onSave: (TunnelConnection) -> Void

    @Environment(\.dismiss) private var dismiss
    @StateObject private var formState: ConnectionFormState

    init(
        title: String,
        initialConnection: TunnelConnection,
        onSave: @escaping (TunnelConnection) -> Void
    ) {
        self.title = title
        self.onSave = onSave
        _formState = StateObject(wrappedValue: ConnectionFormState(initialConnection: initialConnection))
    }

    var body: some View {
        let parsed = formState.parsedConnection

        VStack(alignment: .leading, spacing: 16) {
            Text(title)
                .font(.title3.weight(.semibold))

            Form {
                Section("Profile") {
                    TextField("Display Name (optional)", text: $formState.draft.name, prompt: Text("e.g. prod-bastion"))
                }

                Section("Google Cloud Target") {
                    TextField("Project ID", text: $formState.draft.project, prompt: Text("e.g. my-gcp-project"))
                    TextField("Zone", text: $formState.draft.zone, prompt: Text("e.g. asia-northeast1-a"))
                    TextField("Instance Name", text: $formState.draft.instance, prompt: Text("e.g. bastion-vm-1"))

                    HStack {
                        TextField("Remote Port", text: $formState.remotePortText)
                        Menu("Presets") {
                            Button("22 — SSH") { formState.remotePortText = "22" }
                            Button("3389 — RDP") { formState.remotePortText = "3389" }
                            Button("5432 — PostgreSQL") { formState.remotePortText = "5432" }
                            Button("3306 — MySQL") { formState.remotePortText = "3306" }
                            Button("8080 — HTTP Alt") { formState.remotePortText = "8080" }
                        }
                        .fixedSize()
                    }
                }

                Section("Local Listener") {
                    TextField("Local Host", text: $formState.draft.localHost, prompt: Text("localhost"))
                    TextField("Local Port (0 = auto)", text: $formState.localPortText, prompt: Text("0"))
                }
            }
            .formStyle(.grouped)

            VStack(alignment: .leading, spacing: 4) {
                Text("CLI Preview")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(parsed.commandPreview())
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .textSelection(.enabled)
            }

            if let validationError = parsed.validationError {
                Text(validationError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel) {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("Save") {
                    let finalConn = formState.parsedConnection
                    guard finalConn.isValid else { return }
                    onSave(finalConn)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .disabled(!parsed.isValid)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 480, height: 520)
    }
}
