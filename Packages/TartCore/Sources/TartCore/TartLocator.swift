import Foundation

public struct TartInstallation: Equatable, Sendable {
    public let executable: URL
    public let version: String
    public var needsUpgrade: Bool {
        version.compare("2.41", options: .numeric) == .orderedAscending
    }
    public init(executable: URL, version: String) {
        self.executable = executable
        self.version = version
    }
}

public enum TartLocator {
    public static func locate(
        customPath: String,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        version: @Sendable (URL) async throws -> String = { try await ProcessTartClient(executable: $0).version() }
    ) async throws -> TartInstallation? {
        guard let executable = executable(customPath: customPath, environment: environment, home: home) else { return nil }
        return try await TartInstallation(executable: executable, version: version(executable))
    }

    public static func executable(
        customPath: String,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL? {
        let paths: [String]
        if !customPath.isEmpty {
            paths = [(customPath as NSString).expandingTildeInPath]
        } else {
            let pathDirectories = (environment["PATH"] ?? "").split(separator: ":").map(String.init)
            paths = (pathDirectories + [home.appending(path: ".local/bin").path, "/opt/homebrew/bin", "/usr/local/bin"])
                .map { URL(filePath: $0).appending(path: "tart").path } + ["/Applications/tart.app/Contents/MacOS/tart"]
        }
        guard let path = paths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            return nil
        }
        return URL(filePath: path)
    }
}
