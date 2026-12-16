import Foundation
import Darwin

public protocol TunnelSessionControlling: AnyObject, Sendable {
    func stop()
}

public protocol TunnelProcessLaunching: Sendable {
    func launch(
        executablePath: String,
        arguments: [String],
        onOutputLine: @escaping @Sendable (String) -> Void,
        onTermination: @escaping @Sendable (Int32) -> Void
    ) throws -> TunnelSessionControlling
}

public final class RealTunnelProcessLauncher: TunnelProcessLaunching {
    public init() {}

    public func launch(
        executablePath: String,
        arguments: [String],
        onOutputLine: @escaping @Sendable (String) -> Void,
        onTermination: @escaping @Sendable (Int32) -> Void
    ) throws -> TunnelSessionControlling {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice

        var env = ProcessInfo.processInfo.environment
        env["PYTHONUNBUFFERED"] = "1"
        env["CLOUDSDK_CORE_DISABLE_PROMPTS"] = "1"
        let execDir = (executablePath as NSString).deletingLastPathComponent
        let existingPath = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        env["PATH"] = "\(execDir):/opt/homebrew/bin:/usr/local/bin:\(existingPath)"
        process.environment = env

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let stdoutBuffer = LineStreamBuffer(onLine: onOutputLine)
        let stderrBuffer = LineStreamBuffer(onLine: onOutputLine)

        stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
            } else {
                stdoutBuffer.append(data)
            }
        }

        stderrPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
            } else {
                stderrBuffer.append(data)
            }
        }

        process.terminationHandler = { proc in
            stdoutPipe.fileHandleForReading.readabilityHandler = nil
            stderrPipe.fileHandleForReading.readabilityHandler = nil

            let remainingOut = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
            if !remainingOut.isEmpty { stdoutBuffer.append(remainingOut) }
            stdoutBuffer.flush()

            let remainingErr = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            if !remainingErr.isEmpty { stderrBuffer.append(remainingErr) }
            stderrBuffer.flush()

            onTermination(proc.terminationStatus)
        }

        try process.run()
        return ProcessSessionController(process: process)
    }
}

private final class LineStreamBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = Data()
    private let onLine: @Sendable (String) -> Void

    init(onLine: @escaping @Sendable (String) -> Void) {
        self.onLine = onLine
    }

    func append(_ data: Data) {
        var linesToEmit: [String] = []
        lock.lock()
        buffer.append(data)
        while let newlineIndex = buffer.firstIndex(of: UInt8(ascii: "\n")) {
            let lineData = buffer.subdata(in: 0..<newlineIndex)
            buffer.removeSubrange(0...newlineIndex)
            if let line = String(data: lineData, encoding: .utf8) {
                let cleaned = line.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
                if !cleaned.isEmpty {
                    linesToEmit.append(cleaned)
                }
            }
        }
        lock.unlock()

        for line in linesToEmit {
            onLine(line)
        }
    }

    func flush() {
        var trailing: String?
        lock.lock()
        if !buffer.isEmpty, let line = String(data: buffer, encoding: .utf8) {
            let cleaned = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleaned.isEmpty {
                trailing = cleaned
            }
        }
        buffer.removeAll()
        lock.unlock()

        if let trailing {
            onLine(trailing)
        }
    }
}

private final class ProcessSessionController: TunnelSessionControlling, @unchecked Sendable {
    private let process: Process
    private let lock = NSLock()
    private var didStop = false

    init(process: Process) {
        self.process = process
    }

    func stop() {
        lock.lock()
        guard !didStop else {
            lock.unlock()
            return
        }
        didStop = true
        lock.unlock()

        guard process.isRunning else { return }
        let pid = process.processIdentifier
        process.interrupt()

        DispatchQueue.global().asyncAfter(deadline: .now() + 1.5) { [weak process] in
            guard let process, process.isRunning else { return }
            process.terminate()
        }

        DispatchQueue.global().asyncAfter(deadline: .now() + 3.0) { [weak process] in
            guard let process, process.isRunning else { return }
            kill(pid, SIGKILL)
        }
    }
}

@MainActor
public final class TunnelManager: ObservableObject {
    @Published public private(set) var connections: [TunnelConnection] = []
    @Published public private(set) var statuses: [UUID: TunnelStatus] = [:]
    @Published public private(set) var logs: [UUID: [String]] = [:]
    @Published public private(set) var settings: AppSettings = AppSettings()
    @Published public private(set) var resolvedGcloudPath: String?
    @Published public var lastPersistenceError: String?

    private let store: ConnectionStore
    private let launcher: TunnelProcessLaunching
    private let gcloudResolver: (String) -> String?
    private var sessions: [UUID: ActiveSession] = [:]
    private var nextSessionToken: UInt64 = 0
    private let maxLogLines = 200

    private struct ActiveSession {
        let token: UInt64
        let controller: TunnelSessionControlling
        var stopRequestedByUser: Bool
    }

    public init(
        store: ConnectionStore = ConnectionStore(),
        launcher: TunnelProcessLaunching = RealTunnelProcessLauncher(),
        gcloudResolver: ((String) -> String?)? = nil
    ) {
        self.store = store
        self.launcher = launcher
        self.gcloudResolver = gcloudResolver ?? { overridePath in
            GcloudLocator.resolve(overridePath: overridePath)
        }
        loadFromStore()
        refreshGcloudPath()
    }

    public var aggregateStatus: AggregateTunnelStatus {
        let activeStatuses = connections.map { status(for: $0.id) }
        return AggregateTunnelStatus.from(statuses: activeStatuses)
    }

    public var hasActiveTunnels: Bool {
        statuses.values.contains(where: \.isActive)
    }

    public func status(for id: UUID) -> TunnelStatus {
        statuses[id] ?? .disconnected
    }

    public func logs(for id: UUID) -> [String] {
        logs[id] ?? []
    }

    public func refreshGcloudPath() {
        resolvedGcloudPath = gcloudResolver(settings.gcloudPathOverride)
    }

    public func updateSettings(_ newSettings: AppSettings) {
        settings = newSettings
        do {
            try store.saveSettings(newSettings)
            lastPersistenceError = nil
        } catch {
            lastPersistenceError = "Failed to save settings: \(error.localizedDescription)"
        }
        refreshGcloudPath()
    }

    // MARK: - Connection CRUD

    public func addConnection(_ connection: TunnelConnection) {
        connections.append(connection)
        persistConnections()
    }

    public func updateConnection(_ connection: TunnelConnection) {
        guard let index = connections.firstIndex(where: { $0.id == connection.id }) else {
            return
        }
        let wasActive = status(for: connection.id).isActive
        if wasActive {
            disconnect(id: connection.id)
        }
        connections[index] = connection
        persistConnections()
    }

    public func deleteConnection(id: UUID) {
        disconnect(id: id)
        connections.removeAll { $0.id == id }
        statuses.removeValue(forKey: id)
        logs.removeValue(forKey: id)
        persistConnections()
    }

    // MARK: - Tunnel Lifecycle

    public func toggle(_ connection: TunnelConnection) {
        if status(for: connection.id).isActive {
            disconnect(id: connection.id)
        } else {
            connect(connection)
        }
    }

    public func connect(_ connection: TunnelConnection) {
        if let validationError = connection.validationError {
            statuses[connection.id] = .error(validationError)
            appendLog(for: connection.id, line: "[ERROR] \(validationError)")
            return
        }

        if sessions[connection.id] != nil {
            disconnect(id: connection.id)
        }

        refreshGcloudPath()
        guard let executablePath = resolvedGcloudPath else {
            let message = "gcloud CLI not found. Install Google Cloud SDK or configure its path in Settings."
            statuses[connection.id] = .error(message)
            appendLog(for: connection.id, line: "[ERROR] \(message)")
            return
        }

        nextSessionToken &+= 1
        let token = nextSessionToken
        let connectionID = connection.id
        let arguments = connection.gcloudArguments()

        logs[connectionID] = []
        appendLog(for: connectionID, line: "$ \(connection.commandPreview(gcloudExecutable: executablePath))")
        statuses[connectionID] = .connecting

        do {
            let controller = try launcher.launch(
                executablePath: executablePath,
                arguments: arguments,
                onOutputLine: { [weak self] line in
                    Task { @MainActor [weak self] in
                        self?.handleOutput(line: line, for: connectionID, token: token)
                    }
                },
                onTermination: { [weak self] exitCode in
                    Task { @MainActor [weak self] in
                        self?.handleTermination(exitCode: exitCode, for: connectionID, token: token)
                    }
                }
            )
            sessions[connectionID] = ActiveSession(
                token: token,
                controller: controller,
                stopRequestedByUser: false
            )
        } catch {
            let message = "Failed to start gcloud: \(error.localizedDescription)"
            statuses[connectionID] = .error(message)
            appendLog(for: connectionID, line: "[ERROR] \(message)")
        }
    }

    public func disconnect(id: UUID) {
        guard var session = sessions[id] else {
            statuses[id] = .disconnected
            return
        }
        session.stopRequestedByUser = true
        sessions[id] = session
        session.controller.stop()
        statuses[id] = .disconnected
        appendLog(for: id, line: "[INFO] Disconnected tunnel.")
    }

    public func disconnectAll() {
        let activeIDs = Array(sessions.keys)
        for id in activeIDs {
            disconnect(id: id)
        }
    }

    // MARK: - Private Helpers

    private func handleOutput(line: String, for id: UUID, token: UInt64) {
        guard let session = sessions[id], session.token == token else { return }
        appendLog(for: id, line: line)

        if let port = TunnelOutputParser.parseListeningPort(from: line) {
            statuses[id] = .connected(localPort: port)
        }
    }

    private func handleTermination(exitCode: Int32, for id: UUID, token: UInt64) {
        guard let session = sessions[id], session.token == token else { return }
        sessions.removeValue(forKey: id)

        if session.stopRequestedByUser {
            statuses[id] = .disconnected
            return
        }

        if exitCode == 0 {
            statuses[id] = .disconnected
            appendLog(for: id, line: "[INFO] Tunnel process exited cleanly.")
        } else {
            let recentError = logs[id]?.last(where: { !$0.hasPrefix("$ ") })
                ?? "gcloud exited with code \(exitCode)."
            statuses[id] = .error(recentError)
            appendLog(for: id, line: "[ERROR] Process exited with status \(exitCode).")
        }
    }

    private func appendLog(for id: UUID, line: String) {
        var current = logs[id] ?? []
        current.append(line)
        if current.count > maxLogLines {
            current.removeFirst(current.count - maxLogLines)
        }
        logs[id] = current
    }

    private func loadFromStore() {
        do {
            connections = try store.loadConnections()
            settings = try store.loadSettings()
            lastPersistenceError = nil
        } catch {
            lastPersistenceError = "Failed to load saved data: \(error.localizedDescription)"
        }
    }

    private func persistConnections() {
        do {
            try store.saveConnections(connections)
            lastPersistenceError = nil
        } catch {
            lastPersistenceError = "Failed to save connections: \(error.localizedDescription)"
        }
    }
}
