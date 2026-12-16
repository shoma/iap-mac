import SwiftUI
import AppKit
import IAPMacCore

struct MenuBarContentView: View {
    @ObservedObject var manager: TunnelManager
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Text("IAP Status: \(manager.aggregateStatus.summaryText)")
            .disabled(true)

        Divider()

        if manager.connections.isEmpty {
            Text("No saved connections")
                .disabled(true)
        } else {
            ForEach(manager.connections) { connection in
                connectionMenuItem(for: connection)
            }
        }

        Divider()

        if manager.hasActiveTunnels {
            Button("Disconnect All Tunnels") {
                manager.disconnectAll()
            }
            Divider()
        }

        Button("Open IAP Desktop…") {
            openMainWindow()
        }
        .keyboardShortcut("o")

        Button("Quit IAP Desktop") {
            manager.disconnectAll()
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q")
    }

    @ViewBuilder
    private func connectionMenuItem(for connection: TunnelConnection) -> some View {
        let status = manager.status(for: connection.id)
        Menu {
            Text("\(connection.trimmedProject) / \(connection.trimmedZone)")
                .disabled(true)
            Text("Target: \(connection.trimmedInstance):\(connection.remotePort)")
                .disabled(true)
            Text("Status: \(status.shortLabel)")
                .disabled(true)

            if let endpoint = status.endpointString(localHost: connection.effectiveLocalHost) {
                Divider()
                Button("Copy \(endpoint)") {
                    Clipboard.copy(endpoint)
                }
            }

            Divider()

            if status.isActive {
                Button("Disconnect") {
                    manager.disconnect(id: connection.id)
                }
            } else {
                Button("Connect") {
                    manager.connect(connection)
                }
            }
        } label: {
            Text("\(statusEmoji(for: status)) \(connection.displayName) — \(status.shortLabel)")
        }
    }

    private func statusEmoji(for status: TunnelStatus) -> String {
        switch status {
        case .disconnected:
            return "⚪️"
        case .connecting:
            return "🟡"
        case .connected:
            return "🟢"
        case .error:
            return "🔴"
        }
    }

    private func openMainWindow() {
        NSApp.setActivationPolicy(.regular)
        openWindow(id: "main")
        NSApp.activate(ignoringOtherApps: true)
    }
}

enum Clipboard {
    static func copy(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }
}
