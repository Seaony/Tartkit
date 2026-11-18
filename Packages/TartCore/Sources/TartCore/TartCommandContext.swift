import Foundation

/// 只把决定存储位置和清理策略的环境变量复制到终端。
public struct TartCommandContext: Equatable, Sendable {
    public let executable: String
    private let home: String
    private let noAutoPrune: String?
    private let pruneLimit: String?
    private let defaultSettings: Bool

    public init(executable: URL?, environment: [String: String], customExecutable: Bool = false) {
        self.executable = executable?.path ?? "tart"
        let defaultHome = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".tart").path
        home = environment["TART_HOME"] ?? defaultHome
        noAutoPrune = environment["TART_NO_AUTO_PRUNE"]
        pruneLimit = environment["TART_CLONE_PRUNE_LIMIT"]
        let standardHome = URL(filePath: home).standardizedFileURL == URL(filePath: defaultHome).standardizedFileURL
        defaultSettings = !customExecutable && standardHome && noAutoPrune == nil && (pruneLimit == nil || pruneLimit == "100")
    }

    public func preview(_ arguments: [String]) -> String {
        if defaultSettings { return CommandPreview.render(effective(arguments)) }
        return copyCommand(arguments)
    }

    public func copyCommand(_ arguments: [String]) -> String {
        var words = ["/usr/bin/env"]
        if noAutoPrune == nil { words += ["-u", "TART_NO_AUTO_PRUNE"] }
        if pruneLimit == nil { words += ["-u", "TART_CLONE_PRUNE_LIMIT"] }
        words.append("TART_HOME=" + home)
        if let noAutoPrune { words.append("TART_NO_AUTO_PRUNE=" + noAutoPrune) }
        if let pruneLimit { words.append("TART_CLONE_PRUNE_LIMIT=" + pruneLimit) }
        words.append(executable)
        return (words + TartLog.redactedArguments(effective(arguments))).map(CommandPreview.quote).joined(separator: " ")
    }

    private func effective(_ arguments: [String]) -> [String] {
        TartEnvironment.applyingClonePruneLimit(to: arguments, environment: pruneLimit.map { ["TART_CLONE_PRUNE_LIMIT": $0] } ?? [:])
    }
}
