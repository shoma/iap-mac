import Foundation

public enum GcloudLocator {
    public static func resolve(
        overridePath: String = "",
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        useLoginShellFallback: Bool = true
    ) -> String? {
        let trimmedOverride = overridePath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedOverride.isEmpty {
            let expanded = (trimmedOverride as NSString).expandingTildeInPath
            return isExecutable(at: expanded) ? expanded : nil
        }

        var candidates: [String] = []

        if let pathEnv = environment["PATH"] {
            for dir in pathEnv.split(separator: ":").map(String.init) where !dir.isEmpty {
                candidates.append((dir as NSString).appendingPathComponent("gcloud"))
            }
        }

        let home = homeDirectory.path
        candidates.append(contentsOf: [
            "\(home)/share/google-cloud-sdk/bin/gcloud",
            "\(home)/google-cloud-sdk/bin/gcloud",
            "/opt/homebrew/bin/gcloud",
            "/opt/homebrew/share/google-cloud-sdk/bin/gcloud",
            "/usr/local/bin/gcloud",
            "/usr/local/share/google-cloud-sdk/bin/gcloud",
            "/usr/local/Caskroom/google-cloud-sdk/latest/google-cloud-sdk/bin/gcloud"
        ])

        for candidate in candidates where isExecutable(at: candidate) {
            return candidate
        }

        if useLoginShellFallback, let shellResolved = resolveViaLoginShell() {
            return shellResolved
        }

        return nil
    }

    public static func isExecutable(at path: String) -> Bool {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue else {
            return false
        }
        return FileManager.default.isExecutableFile(atPath: path)
    }

    private static func resolveViaLoginShell() -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lc", "command -v gcloud"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = Pipe()

        do {
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            guard let raw = String(data: data, encoding: .utf8) else { return nil }
            let path = raw
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .last(where: { !$0.isEmpty })
            if let path, isExecutable(at: path) {
                return path
            }
        } catch {
            return nil
        }
        return nil
    }
}
