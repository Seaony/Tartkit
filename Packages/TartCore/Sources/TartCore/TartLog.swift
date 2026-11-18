import Darwin
import Foundation
import OSLog

public enum TartLog {
    public enum Category: String, CaseIterable, Sendable {
        case locator, client, launcher, inventory, jobs, profiles
    }

    public static let directory = FileManager.default.homeDirectoryForCurrentUser
        .appending(path: "Library/Logs/Tartkit", directoryHint: .isDirectory)

    public static func runFile(name: String, directory: URL = directory) -> URL {
        let fileName = name.replacingOccurrences(of: "%", with: "%25")
            .replacingOccurrences(of: "/", with: "%2F")
        // 保留诊断日志自己的文件名。
        return directory.appending(path: (fileName.lowercased() == "tartkit" ? "%74" + fileName.dropFirst() : fileName) + ".log")
    }

    public static func redactedArguments(_ arguments: [String]) -> [String] {
        var result = arguments
        for i in result.indices {
            if result[i].hasPrefix("--provisioning-opts=") {
                let value = String(result[i].dropFirst("--provisioning-opts=".count))
                result[i] = "--provisioning-opts=" + redactOptions(value)
            } else if i > 0 && result[i - 1] == "--provisioning-opts" {
                result[i] = redactOptions(result[i])
            }
        }
        return result
    }

    static func secrets(in arguments: [String]) -> [String] {
        arguments.enumerated().flatMap { index, argument -> [String] in
            let value: Substring
            if argument.hasPrefix("--provisioning-opts=") {
                value = argument.dropFirst("--provisioning-opts=".count)
            } else if index > 0 && arguments[index - 1] == "--provisioning-opts" {
                value = argument[...]
            } else {
                return []
            }
            return value.split(separator: ",").compactMap { option in
                guard option.hasPrefix("password="), option.count > "password=".count else { return nil }
                return String(option.dropFirst("password=".count))
            }
        }
    }

    static func hide(_ text: String, secrets: [String]) -> String {
        secrets.reduce(text) { $0.replacingOccurrences(of: $1, with: "••••") }
    }

    private static func redactOptions(_ value: String) -> String {
        value.components(separatedBy: ",").map { $0.hasPrefix("password=") ? "password=••••" : $0 }
            .joined(separator: ",")
    }

    public static func command(
        _ category: Category, executable: URL, arguments: [String], status: Int32?,
        elapsed: TimeInterval, output: String, failed: Bool = false, directory: URL = directory
    ) {
        let words = ([executable.path] + redactedArguments(arguments)).map { arg in
            if !arg.isEmpty && arg.allSatisfy({ $0.isLetter || $0.isNumber || "/-_.=:".contains($0) }) { return arg }
            return "'" + arg.replacingOccurrences(of: "'", with: "'\\''") + "'"
        }
        let statusText = status.map(String.init) ?? "—"
        let duration = String(format: "%.3f", elapsed)
        let line = "\(words.joined(separator: " ")) [\(statusText), \(duration)s]"
        if failed || status != 0 {
            let sanitized = hide(output, secrets: secrets(in: arguments))
            error(category, message: sanitized.isEmpty ? line : line + "\n" + sanitized, directory: directory)
        } else {
            Logger(subsystem: "com.seaony.Tartkit", category: category.rawValue).info("\(line, privacy: .public)")
        }
    }

    static func info(_ category: Category, message: String, directory: URL = directory) {
        let logger = Logger(subsystem: "com.seaony.Tartkit", category: category.rawValue)
        logger.info("\(message, privacy: .public)")
        append(category, message: message, directory: directory, logger: logger)
    }

    public static func error(_ category: Category, message: String, directory: URL = directory) {
        let logger = Logger(subsystem: "com.seaony.Tartkit", category: category.rawValue)
        logger.error("\(message, privacy: .public)")
        append(category, message: message, directory: directory, logger: logger)
    }

    private static func append(_ category: Category, message: String, directory: URL, logger: Logger) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            // 主应用和独立监督进程共用这个目录，轮换和追加必须按顺序完成。
            let fd = open(directory.path, O_RDONLY | O_DIRECTORY)
            guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            defer { Darwin.close(fd) }
            guard flock(fd, LOCK_EX) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
            let file = directory.appending(path: "tartkit.log")
            let now = Date()
            let stamp = now.ISO8601Format()
            let line = "[\(stamp)] [\(category.rawValue)] \(message)\n"
            let manager = FileManager.default
            if manager.fileExists(atPath: file.path) {
                // 日期变更时一次清掉过期记录，续行随上一条一起删除。
                let modified = try file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
                if modified?.ISO8601Format().prefix(10) != stamp.prefix(10) {
                    let old = try String(contentsOf: file, encoding: .utf8)
                    let cutoff = now.addingTimeInterval(-7 * 86_400).ISO8601Format()
                    var keep = false
                    let retained = old.split(separator: "\n", omittingEmptySubsequences: false).filter { part in
                        if part.first == "[", let end = part.firstIndex(of: "]"), part.distance(from: part.startIndex, to: end) == 21 {
                            keep = part[part.index(after: part.startIndex)..<end] >= cutoff[...]
                        }
                        return keep
                    }.joined(separator: "\n")
                    try Data((retained + line).utf8).write(to: file, options: .atomic)
                    return
                }
                let handle = try FileHandle(forWritingTo: file)
                defer { try? handle.close() }
                try handle.seekToEnd()
                try handle.write(contentsOf: Data(line.utf8))
            } else {
                try Data(line.utf8).write(to: file, options: .atomic)
            }
        } catch {
            logger.error("\(error.localizedDescription, privacy: .public)")
        }
    }

    public static func tail(_ url: URL, lines: Int = 20) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var offset = try handle.seekToEnd()
        var chunks: [Data] = []
        var breaks = 0
        while offset > 0 && breaks <= lines {
            let count = min(offset, 8192)
            offset -= count
            try handle.seek(toOffset: offset)
            let data = try handle.read(upToCount: Int(count)) ?? Data()
            breaks += data.count { $0 == 10 }
            chunks.append(data)
        }
        var output = String(decoding: chunks.reversed().joined(), as: UTF8.self)
        if output.last == "\n" { output.removeLast() }
        return output.components(separatedBy: "\n").suffix(lines).joined(separator: "\n")
    }
}
