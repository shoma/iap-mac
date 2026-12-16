import Foundation

public struct TunnelConnection: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var project: String
    public var zone: String
    public var instance: String
    public var remotePort: Int
    public var localHost: String
    public var localPort: Int

    public init(
        id: UUID = UUID(),
        name: String = "",
        project: String = "",
        zone: String = "",
        instance: String = "",
        remotePort: Int = 22,
        localHost: String = "localhost",
        localPort: Int = 0
    ) {
        self.id = id
        self.name = name
        self.project = project
        self.zone = zone
        self.instance = instance
        self.remotePort = remotePort
        self.localHost = localHost
        self.localPort = localPort
    }

    public var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return trimmed
        }
        let inst = instance.trimmingCharacters(in: .whitespacesAndNewlines)
        return inst.isEmpty ? "Untitled Connection" : "\(inst):\(remotePort)"
    }

    public var trimmedProject: String {
        project.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var trimmedZone: String {
        zone.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var trimmedInstance: String {
        instance.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var effectiveLocalHost: String {
        let host = localHost.trimmingCharacters(in: .whitespacesAndNewlines)
        return host.isEmpty ? "localhost" : host
    }

    public var validationError: String? {
        if trimmedProject.isEmpty {
            return "Google Cloud Project ID is required."
        }
        if trimmedZone.isEmpty {
            return "Compute Engine Zone is required."
        }
        if trimmedInstance.isEmpty {
            return "Instance name is required."
        }
        if !(1...65535).contains(remotePort) {
            return "Remote port must be between 1 and 65535."
        }
        if !(0...65535).contains(localPort) {
            return "Local port must be 0 (auto) or between 1 and 65535."
        }
        return nil
    }

    public var isValid: Bool {
        validationError == nil
    }

    /// Builds validated CLI arguments for `gcloud compute start-iap-tunnel`.
    public func gcloudArguments() -> [String] {
        [
            "compute",
            "start-iap-tunnel",
            trimmedInstance,
            String(remotePort),
            "--project=\(trimmedProject)",
            "--zone=\(trimmedZone)",
            "--local-host-port=\(effectiveLocalHost):\(localPort)",
            "--quiet"
        ]
    }

    public func commandPreview(gcloudExecutable: String = "gcloud") -> String {
        ([gcloudExecutable] + gcloudArguments()).joined(separator: " ")
    }
}
