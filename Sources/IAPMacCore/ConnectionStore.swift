import Foundation

public struct AppSettings: Codable, Equatable, Sendable {
    public var gcloudPathOverride: String

    public init(gcloudPathOverride: String = "") {
        self.gcloudPathOverride = gcloudPathOverride
    }
}

public final class ConnectionStore: @unchecked Sendable {
    public let directoryURL: URL
    public var connectionsFileURL: URL {
        directoryURL.appendingPathComponent("connections.json")
    }
    public var settingsFileURL: URL {
        directoryURL.appendingPathComponent("settings.json")
    }

    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(directoryURL: URL? = nil) {
        if let directoryURL {
            self.directoryURL = directoryURL
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
            self.directoryURL = appSupport.appendingPathComponent("IAPMac", isDirectory: true)
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        self.encoder = encoder
        self.decoder = JSONDecoder()
    }

    public func loadConnections() throws -> [TunnelConnection] {
        guard FileManager.default.fileExists(atPath: connectionsFileURL.path) else {
            return []
        }
        let data = try Data(contentsOf: connectionsFileURL)
        return try decoder.decode([TunnelConnection].self, from: data)
    }

    public func saveConnections(_ connections: [TunnelConnection]) throws {
        try ensureDirectoryExists()
        let data = try encoder.encode(connections)
        try data.write(to: connectionsFileURL, options: [.atomic])
    }

    public func loadSettings() throws -> AppSettings {
        guard FileManager.default.fileExists(atPath: settingsFileURL.path) else {
            return AppSettings()
        }
        let data = try Data(contentsOf: settingsFileURL)
        return try decoder.decode(AppSettings.self, from: data)
    }

    public func saveSettings(_ settings: AppSettings) throws {
        try ensureDirectoryExists()
        let data = try encoder.encode(settings)
        try data.write(to: settingsFileURL, options: [.atomic])
    }

    private func ensureDirectoryExists() throws {
        try FileManager.default.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true
        )
    }
}
