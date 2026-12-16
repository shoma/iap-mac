import SwiftUI
import IAPMacCore

@MainActor
private final class MainWindowUIState: ObservableObject {
    @Published var selectedConnectionID: UUID?
    @Published var editorMode: MainWindowView.EditorMode?
    @Published var showingSettingsSheet = false
    @Published var deleteConfirmationTarget: TunnelConnection?
}

@MainActor
private final class DetailCopyFeedbackState: ObservableObject {
    @Published var message: String?

    func show(_ text: String) {
        message = text
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.8))
            if self?.message == text {
                self?.message = nil
            }
        }
    }
}

struct MainWindowView: View {
    @ObservedObject var manager: TunnelManager
    @StateObject private var uiState = MainWindowUIState()

    enum EditorMode: Identifiable {
        case create
        case edit(TunnelConnection)

        var id: String {
            switch self {
            case .create:
                return "create"
            case .edit(let conn):
                return "edit-\(conn.id.uuidString)"
            }
        }
    }

    private var selectedConnection: TunnelConnection? {
        if let id = uiState.selectedConnectionID,
           let match = manager.connections.first(where: { $0.id == id }) {
            return match
        }
        return manager.connections.first
    }

    var body: some View {
        VStack(spacing: 0) {
            if manager.resolvedGcloudPath == nil {
                gcloudMissingBanner
            }

            if let persistenceError = manager.lastPersistenceError {
                errorBanner(text: persistenceError)
            }

            NavigationSplitView {
                sidebarView
                    .navigationSplitViewColumnWidth(min: 230, ideal: 260, max: 340)
            } detail: {
                if let connection = selectedConnection {
                    ConnectionDetailView(
                        connection: connection,
                        status: manager.status(for: connection.id),
                        logs: manager.logs(for: connection.id),
                        gcloudPath: manager.resolvedGcloudPath ?? "gcloud",
                        onToggleConnect: { manager.toggle(connection) },
                        onEdit: { uiState.editorMode = .edit(connection) },
                        onDelete: { uiState.deleteConfirmationTarget = connection }
                    )
                } else {
                    emptyStateView
                }
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    uiState.editorMode = .create
                } label: {
                    Label("New Connection", systemImage: "plus")
                }
                .help("Add a new IAP tunnel connection")

                if manager.hasActiveTunnels {
                    Button {
                        manager.disconnectAll()
                    } label: {
                        Label("Disconnect All", systemImage: "stop.circle")
                    }
                    .help("Disconnect all active IAP tunnels")
                }

                Button {
                    uiState.showingSettingsSheet = true
                } label: {
                    Label("Settings", systemImage: "gearshape")
                }
                .help("Configure gcloud CLI path")
            }
        }
        .sheet(item: $uiState.editorMode) { mode in
            switch mode {
            case .create:
                ConnectionFormSheet(
                    title: "New IAP Connection",
                    initialConnection: TunnelConnection(),
                    onSave: { newConn in
                        manager.addConnection(newConn)
                        uiState.selectedConnectionID = newConn.id
                    }
                )
            case .edit(let existing):
                ConnectionFormSheet(
                    title: "Edit IAP Connection",
                    initialConnection: existing,
                    onSave: { updated in
                        manager.updateConnection(updated)
                        uiState.selectedConnectionID = updated.id
                    }
                )
            }
        }
        .sheet(isPresented: $uiState.showingSettingsSheet) {
            SettingsSheetWrapper(manager: manager)
        }
        .alert(
            "Delete Connection?",
            isPresented: Binding(
                get: { uiState.deleteConfirmationTarget != nil },
                set: { if !$0 { uiState.deleteConfirmationTarget = nil } }
            ),
            presenting: uiState.deleteConfirmationTarget
        ) { target in
            Button("Delete", role: .destructive) {
                manager.deleteConnection(id: target.id)
                if uiState.selectedConnectionID == target.id {
                    uiState.selectedConnectionID = manager.connections.first?.id
                }
                uiState.deleteConfirmationTarget = nil
            }
            Button("Cancel", role: .cancel) {
                uiState.deleteConfirmationTarget = nil
            }
        } message: { target in
            Text("Are you sure you want to delete \"\(target.displayName)\"? Any active tunnel for this connection will be stopped.")
        }
        .onAppear {
            if uiState.selectedConnectionID == nil {
                uiState.selectedConnectionID = manager.connections.first?.id
            }
        }
    }

    private var sidebarView: some View {
        List(selection: $uiState.selectedConnectionID) {
            Section("Saved Connections") {
                ForEach(manager.connections) { connection in
                    SidebarConnectionRow(
                        connection: connection,
                        status: manager.status(for: connection.id)
                    )
                    .tag(connection.id)
                    .contextMenu {
                        let status = manager.status(for: connection.id)
                        Button(status.isActive ? "Disconnect" : "Connect") {
                            manager.toggle(connection)
                        }
                        Button("Edit…") {
                            uiState.editorMode = .edit(connection)
                        }
                        Divider()
                        Button("Delete…", role: .destructive) {
                            uiState.deleteConfirmationTarget = connection
                        }
                    }
                }
            }
        }
        .listStyle(.sidebar)
    }

    private var emptyStateView: some View {
        VStack(spacing: 14) {
            Image(systemName: "point.3.connected.trianglepath.dotted")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text("No IAP Tunnel Connections")
                .font(.title3.weight(.semibold))
            Text("Create a connection profile to forward local TCP ports to Compute Engine VMs through Google Cloud Identity-Aware Proxy.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 400)
            Button {
                uiState.editorMode = .create
            } label: {
                Label("Create Connection", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var gcloudMissingBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)
            Text("Google Cloud SDK (`gcloud`) was not detected automatically.")
                .font(.callout)
            Spacer()
            Button("Configure Path…") {
                uiState.showingSettingsSheet = true
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.orange.opacity(0.15))
    }

    private func errorBanner(text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "xmark.octagon.fill")
                .foregroundStyle(.red)
            Text(text)
                .font(.callout)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Color.red.opacity(0.12))
    }
}

private struct SidebarConnectionRow: View {
    let connection: TunnelConnection
    let status: TunnelStatus

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(statusColor)
                .frame(width: 9, height: 9)

            VStack(alignment: .leading, spacing: 2) {
                Text(connection.displayName)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                Text("\(connection.trimmedProject) • \(connection.trimmedZone)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            if let port = status.activeLocalPort {
                Text(":\(port)")
                    .font(.caption2.monospacedDigit())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.green.opacity(0.18), in: Capsule())
            } else if status.isConnecting {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .padding(.vertical, 3)
    }

    private var statusColor: Color {
        switch status {
        case .disconnected:
            return .gray.opacity(0.5)
        case .connecting:
            return .orange
        case .connected:
            return .green
        case .error:
            return .red
        }
    }
}

private struct ConnectionDetailView: View {
    let connection: TunnelConnection
    let status: TunnelStatus
    let logs: [String]
    let gcloudPath: String
    let onToggleConnect: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    @StateObject private var copyFeedback = DetailCopyFeedbackState()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            headerCard
            if let endpoint = status.endpointString(localHost: connection.effectiveLocalHost) {
                activeEndpointCard(endpoint: endpoint)
            }
            if case .error(let message) = status {
                errorCard(message: message)
            }
            detailsCard
            logConsoleCard
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var headerCard: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(connection.displayName)
                        .font(.title2.weight(.semibold))
                    statusBadge
                }
                Text("\(connection.trimmedInstance):\(connection.remotePort) in \(connection.trimmedProject) (\(connection.trimmedZone))")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("Edit") {
                onEdit()
            }

            Button(role: .destructive) {
                onDelete()
            } label: {
                Image(systemName: "trash")
            }
            .help("Delete connection")

            Button(action: onToggleConnect) {
                Label(
                    status.isActive ? "Disconnect" : "Connect",
                    systemImage: status.isActive ? "stop.fill" : "play.fill"
                )
            }
            .buttonStyle(.borderedProminent)
            .tint(status.isActive ? .red : .accentColor)
            .controlSize(.large)
        }
    }

    private var statusBadge: some View {
        Text(status.shortLabel)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(badgeColor.opacity(0.18), in: Capsule())
            .foregroundStyle(badgeColor)
    }

    private var badgeColor: Color {
        switch status {
        case .disconnected:
            return .secondary
        case .connecting:
            return .orange
        case .connected:
            return .green
        case .error:
            return .red
        }
    }

    private func activeEndpointCard(endpoint: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.shield.fill")
                .font(.title3)
                .foregroundStyle(.green)

            VStack(alignment: .leading, spacing: 2) {
                Text("Tunnel Listening Locally")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(endpoint)
                    .font(.system(.body, design: .monospaced).weight(.semibold))
                    .textSelection(.enabled)
            }

            Spacer()

            if let feedback = copyFeedback.message {
                Text(feedback)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Button("Copy Address") {
                Clipboard.copy(endpoint)
                copyFeedback.show("Copied!")
            }
            .controlSize(.small)

            if connection.remotePort == 22, let port = status.activeLocalPort {
                Button("Copy SSH Command") {
                    Clipboard.copy("ssh -p \(port) \(connection.effectiveLocalHost)")
                    copyFeedback.show("Copied SSH!")
                }
                .controlSize(.small)
            }
        }
        .padding(12)
        .background(Color.green.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
    }

    private func errorCard(message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
            Text(message)
                .font(.callout)
                .textSelection(.enabled)
            Spacer()
        }
        .padding(12)
        .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
    }

    private var detailsCard: some View {
        GroupBox("Connection Details") {
            Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 8) {
                GridRow {
                    detailLabel("Project ID")
                    detailValue(connection.trimmedProject)
                    detailLabel("Zone")
                    detailValue(connection.trimmedZone)
                }
                GridRow {
                    detailLabel("Instance")
                    detailValue(connection.trimmedInstance)
                    detailLabel("Remote Port")
                    detailValue("\(connection.remotePort)")
                }
                GridRow {
                    detailLabel("Local Bind")
                    detailValue(
                        connection.localPort == 0
                            ? "\(connection.effectiveLocalHost):0 (Auto)"
                            : "\(connection.effectiveLocalHost):\(connection.localPort)"
                    )
                    Spacer()
                    Spacer()
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var logConsoleCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 6) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        if logs.isEmpty {
                            Text("Click Connect to start `gcloud compute start-iap-tunnel`.")
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(Array(logs.enumerated()), id: \.offset) { _, line in
                                Text(line)
                                    .font(.system(.caption, design: .monospaced))
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                    .padding(8)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
            }
        } label: {
            HStack {
                Text("Tunnel Output")
                Spacer()
                if !logs.isEmpty {
                    Button("Copy Logs") {
                        Clipboard.copy(logs.joined(separator: "\n"))
                        copyFeedback.show("Logs copied!")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                }
            }
        }
    }

    private func detailLabel(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    private func detailValue(_ text: String) -> some View {
        Text(text)
            .font(.system(.callout, design: .monospaced))
            .textSelection(.enabled)
    }
}
