import Foundation
import IAPMacCore

private struct TestFailure: Error, CustomStringConvertible {
    let description: String
}

private func expect(_ condition: @autoclosure () -> Bool, _ message: String, line: Int = #line) throws {
    if !condition() {
        throw TestFailure(description: "Line \(line): \(message)")
    }
}

private func expectEqual<T: Equatable>(_ actual: T, _ expected: T, _ label: String = "", line: Int = #line) throws {
    if actual != expected {
        throw TestFailure(description: "Line \(line) \(label): expected \(expected), got \(actual)")
    }
}

private final class FakeSessionController: TunnelSessionControlling, @unchecked Sendable {
    var stopped = false
    func stop() {
        stopped = true
    }
}

private final class FakeTunnelProcessLauncher: TunnelProcessLaunching, @unchecked Sendable {
    var lastController: FakeSessionController?
    private var outputHandler: (@Sendable (String) -> Void)?
    private var terminationHandler: (@Sendable (Int32) -> Void)?

    func launch(
        executablePath: String,
        arguments: [String],
        onOutputLine: @escaping @Sendable (String) -> Void,
        onTermination: @escaping @Sendable (Int32) -> Void
    ) throws -> TunnelSessionControlling {
        let controller = FakeSessionController()
        self.lastController = controller
        self.outputHandler = onOutputLine
        self.terminationHandler = onTermination
        return controller
    }

    func emitOutput(_ line: String) {
        outputHandler?(line)
    }

    func emitTermination(_ status: Int32) {
        terminationHandler?(status)
    }
}

@main
struct IAPMacTestsRunner {
    static func main() async {
        var passed = 0
        var failed = 0

        func run(_ name: String, _ body: () async throws -> Void) async {
            do {
                try await body()
                print("PASS: \(name)")
                passed += 1
            } catch {
                print("FAIL: \(name) -> \(error)")
                failed += 1
            }
        }

        await run("TunnelConnection validation and gcloud CLI arguments") {
            let conn = TunnelConnection(
                name: "  Prod Bastion ",
                project: " my-project ",
                zone: " asia-northeast1-a ",
                instance: " bastion-01 ",
                remotePort: 22,
                localHost: "localhost",
                localPort: 2222
            )
            try expect(conn.isValid, "Expected valid connection")
            try expectEqual(conn.displayName, "Prod Bastion")
            try expectEqual(
                conn.gcloudArguments(),
                [
                    "compute",
                    "start-iap-tunnel",
                    "bastion-01",
                    "22",
                    "--project=my-project",
                    "--zone=asia-northeast1-a",
                    "--local-host-port=localhost:2222",
                    "--quiet"
                ]
            )
        }

        await run("TunnelConnection fallback displayName and invalid fields") {
            var conn = TunnelConnection(
                name: "   ",
                project: "",
                zone: "us-central1-a",
                instance: "db-proxy",
                remotePort: 5432,
                localHost: "",
                localPort: 0
            )
            try expectEqual(conn.displayName, "db-proxy:5432")
            try expect(!conn.isValid, "Missing project should be invalid")
            try expectEqual(conn.validationError, "Google Cloud Project ID is required.")

            conn.project = "demo-proj"
            conn.remotePort = 70000
            try expect(!conn.isValid, "Port > 65535 should be invalid")
        }

        await run("TunnelOutputParser extracts listening port") {
            try expectEqual(TunnelOutputParser.parseListeningPort(from: "Testing if tunnel connection works."), nil)
            try expectEqual(TunnelOutputParser.parseListeningPort(from: "Listening on port [10422]."), 10422)
            try expectEqual(TunnelOutputParser.parseListeningPort(from: "Listening on port 3389."), 3389)
        }

        await run("AggregateTunnelStatus menu bar state") {
            try expectEqual(AggregateTunnelStatus.from(statuses: [.disconnected, .disconnected]), .idle)
            try expectEqual(AggregateTunnelStatus.from(statuses: [.disconnected, .connecting]), .connecting(count: 1))
            try expectEqual(
                AggregateTunnelStatus.from(statuses: [.connected(localPort: 2200), .disconnected]),
                .connected(activeCount: 1)
            )
            try expectEqual(
                AggregateTunnelStatus.from(statuses: [.connected(localPort: 2200), .error("Auth failed")]),
                .error(activeCount: 1, errorCount: 1)
            )
        }

        await run("ConnectionStore saves and loads connections and settings") {
            let tempDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("IAPMacTests-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: tempDir) }

            let store = ConnectionStore(directoryURL: tempDir)
            try expectEqual(try store.loadConnections(), [])
            try expectEqual(try store.loadSettings(), AppSettings())

            let saved = [
                TunnelConnection(
                    name: "SSH VM",
                    project: "proj-a",
                    zone: "us-west1-b",
                    instance: "vm-1",
                    remotePort: 22,
                    localHost: "localhost",
                    localPort: 0
                )
            ]
            try store.saveConnections(saved)
            try store.saveSettings(AppSettings(gcloudPathOverride: "/custom/gcloud"))

            try expectEqual(try store.loadConnections(), saved)
            try expectEqual(try store.loadSettings(), AppSettings(gcloudPathOverride: "/custom/gcloud"))
        }

        await run("GcloudLocator resolves gcloud on macOS") {
            let resolved = GcloudLocator.resolve()
            try expect(resolved != nil, "Expected GcloudLocator to find gcloud on this system")
        }

        await run("TunnelManager connect, output port detection, and disconnect lifecycle") { @MainActor in
            let tempDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("IAPMacManagerTests-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: tempDir) }

            let store = ConnectionStore(directoryURL: tempDir)
            let fakeLauncher = FakeTunnelProcessLauncher()
            let manager = TunnelManager(
                store: store,
                launcher: fakeLauncher,
                gcloudResolver: { _ in "/usr/local/bin/gcloud" }
            )

            let conn = TunnelConnection(
                name: "Web VM",
                project: "my-gcp-proj",
                zone: "asia-northeast1-a",
                instance: "web-1",
                remotePort: 22,
                localHost: "localhost",
                localPort: 0
            )
            manager.addConnection(conn)
            try expectEqual(manager.connections.count, 1)

            manager.connect(conn)
            try expectEqual(manager.status(for: conn.id), .connecting)
            try expectEqual(manager.aggregateStatus, .connecting(count: 1))

            fakeLauncher.emitOutput("Testing if tunnel connection works.")
            fakeLauncher.emitOutput("Listening on port [54321].")

            for _ in 0..<50 {
                if manager.status(for: conn.id) == .connected(localPort: 54321) { break }
                try? await Task.sleep(for: .milliseconds(10))
            }

            try expectEqual(manager.status(for: conn.id), .connected(localPort: 54321))
            try expectEqual(manager.aggregateStatus, .connected(activeCount: 1))

            manager.disconnect(id: conn.id)
            try expect(fakeLauncher.lastController?.stopped == true, "Expected session controller stop() to be called")
            try expectEqual(manager.status(for: conn.id), .disconnected)
            try expectEqual(manager.aggregateStatus, .idle)
        }

        await run("RealTunnelProcessLauncher streams process output and stops cleanly") { @MainActor in
            let tempDir = FileManager.default.temporaryDirectory
                .appendingPathComponent("IAPMacRealProcTests-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: tempDir) }
            try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

            let mockGcloudURL = tempDir.appendingPathComponent("mock-gcloud.sh")
            let script = """
            #!/bin/sh
            echo "Testing if tunnel connection works."
            echo "Listening on port [42222]."
            sleep 30
            """
            try script.write(to: mockGcloudURL, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: mockGcloudURL.path)

            let store = ConnectionStore(directoryURL: tempDir)
            let manager = TunnelManager(
                store: store,
                launcher: RealTunnelProcessLauncher(),
                gcloudResolver: { _ in mockGcloudURL.path }
            )

            let conn = TunnelConnection(
                name: "Mock Tunnel",
                project: "test-proj",
                zone: "us-central1-a",
                instance: "mock-vm",
                remotePort: 22
            )
            manager.addConnection(conn)
            manager.connect(conn)

            for _ in 0..<100 {
                if manager.status(for: conn.id) == .connected(localPort: 42222) { break }
                try? await Task.sleep(for: .milliseconds(20))
            }

            try expectEqual(manager.status(for: conn.id), .connected(localPort: 42222))
            manager.disconnect(id: conn.id)
            try expectEqual(manager.status(for: conn.id), .disconnected)
        }

        print("\nSummary: \(passed) passed, \(failed) failed")
        if failed > 0 {
            Foundation.exit(1)
        }
    }
}
