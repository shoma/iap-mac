import Foundation

public enum TunnelStatus: Equatable, Sendable {
    case disconnected
    case connecting
    case connected(localPort: Int)
    case error(String)

    public var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }

    public var isConnecting: Bool {
        if case .connecting = self { return true }
        return false
    }

    public var isActive: Bool {
        isConnected || isConnecting
    }

    public var activeLocalPort: Int? {
        if case .connected(let port) = self {
            return port
        }
        return nil
    }

    public var shortLabel: String {
        switch self {
        case .disconnected:
            return "Disconnected"
        case .connecting:
            return "Connecting…"
        case .connected(let port):
            return "Connected (:\(port))"
        case .error:
            return "Error"
        }
    }

    public func endpointString(localHost: String) -> String? {
        guard let port = activeLocalPort else { return nil }
        let host = localHost.trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(host.isEmpty ? "localhost" : host):\(port)"
    }
}

public enum AggregateTunnelStatus: Equatable, Sendable {
    case idle
    case connecting(count: Int)
    case connected(activeCount: Int)
    case error(activeCount: Int, errorCount: Int)

    public static func from(statuses: [TunnelStatus]) -> AggregateTunnelStatus {
        var connectedCount = 0
        var connectingCount = 0
        var errorCount = 0

        for status in statuses {
            switch status {
            case .disconnected:
                break
            case .connecting:
                connectingCount += 1
            case .connected:
                connectedCount += 1
            case .error:
                errorCount += 1
            }
        }

        if errorCount > 0 {
            return .error(activeCount: connectedCount, errorCount: errorCount)
        }
        if connectingCount > 0 && connectedCount == 0 {
            return .connecting(count: connectingCount)
        }
        if connectedCount > 0 {
            return .connected(activeCount: connectedCount)
        }
        return .idle
    }

    public var menuBarSystemImage: String {
        switch self {
        case .idle:
            return "point.3.connected.trianglepath.dotted"
        case .connecting:
            return "arrow.triangle.2.circlepath.circle"
        case .connected:
            return "checkmark.shield.fill"
        case .error:
            return "exclamationmark.triangle.fill"
        }
    }

    public var menuBarBadgeText: String? {
        switch self {
        case .idle:
            return nil
        case .connecting:
            return "…"
        case .connected(let count):
            return "\(count)"
        case .error(let activeCount, _):
            return activeCount > 0 ? "\(activeCount)!" : "!"
        }
    }

    public var summaryText: String {
        switch self {
        case .idle:
            return "No active tunnels"
        case .connecting(let count):
            return count == 1 ? "Connecting 1 tunnel…" : "Connecting \(count) tunnels…"
        case .connected(let count):
            return count == 1 ? "1 active IAP tunnel" : "\(count) active IAP tunnels"
        case .error(let activeCount, let errorCount):
            if activeCount > 0 {
                return "\(activeCount) active, \(errorCount) failed"
            }
            return errorCount == 1 ? "1 tunnel failed" : "\(errorCount) tunnels failed"
        }
    }
}

public enum TunnelOutputParser {
    /// Extracts the listening local TCP port from `gcloud compute start-iap-tunnel` output,
    /// e.g. `Listening on port [10222].`
    public static func parseListeningPort(from text: String) -> Int? {
        let patterns = [
            #"Listening on port \[(\d+)\]"#,
            #"Listening on port (\d+)"#
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
                continue
            }
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            if let match = regex.firstMatch(in: text, options: [], range: range),
               match.numberOfRanges > 1,
               let portRange = Range(match.range(at: 1), in: text),
               let port = Int(text[portRange]),
               (1...65535).contains(port) {
                return port
            }
        }
        return nil
    }
}
