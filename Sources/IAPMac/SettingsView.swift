import SwiftUI
import IAPMacCore

@MainActor
private final class SettingsFormState: ObservableObject {
    @Published var gcloudOverride: String = ""
}

struct SettingsView: View {
    @ObservedObject var manager: TunnelManager
    @StateObject private var formState = SettingsFormState()

    var body: some View {
        Form {
            Section("Google Cloud SDK") {
                TextField(
                    "Custom gcloud Path (optional)",
                    text: $formState.gcloudOverride,
                    prompt: Text("Auto-detect (e.g. /opt/homebrew/bin/gcloud)")
                )

                LabeledContent("Resolved Executable") {
                    if let resolved = manager.resolvedGcloudPath {
                        Text(resolved)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.green)
                            .textSelection(.enabled)
                    } else {
                        Text("Not found")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                HStack {
                    Button("Apply") {
                        manager.updateSettings(AppSettings(gcloudPathOverride: formState.gcloudOverride))
                    }
                    .buttonStyle(.borderedProminent)

                    Button("Use Auto-Detect") {
                        formState.gcloudOverride = ""
                        manager.updateSettings(AppSettings(gcloudPathOverride: ""))
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding(16)
        .frame(width: 480, height: 220)
        .onAppear {
            formState.gcloudOverride = manager.settings.gcloudPathOverride
        }
    }
}

struct SettingsSheetWrapper: View {
    @ObservedObject var manager: TunnelManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            SettingsView(manager: manager)
            HStack {
                Spacer()
                Button("Done") {
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 16)
        }
    }
}
