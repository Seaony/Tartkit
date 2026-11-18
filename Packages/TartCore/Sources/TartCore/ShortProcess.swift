import Darwin
import Foundation

public protocol TartClient: Sendable {
    func execute(_ arguments: [String], input: Data?, timeout: Duration) async throws -> TartOutput
}

public extension TartClient {
    func execute(_ arguments: [String]) async throws -> TartOutput {
        try await execute(arguments, input: nil, timeout: .seconds(30))
    }

    func version() async throws -> String {
        try await execute(["--version"]).text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public struct TartOutput: Sendable {
    public let stdout: Data
    public let stderr: Data

    public init(stdout: Data, stderr: Data = Data()) {
        self.stdout = stdout
        self.stderr = stderr
    }

    public var text: String { String(decoding: stdout, as: UTF8.self) }

    public var diagnostic: String {
        let errorText = String(decoding: stderr, as: UTF8.self)
        if stderr.isEmpty { return text }
        if stdout.isEmpty { return errorText }
        return errorText + (errorText.hasSuffix("\n") ? "" : "\n") + text
    }
}

public struct TartCommandError: LocalizedError, Sendable {
    public let arguments: [String]
    public let status: Int32
    public let output: String
    public let timedOut: Bool

    public var errorDescription: String? {
        if timedOut {
            return [errnoText(ETIMEDOUT), output].filter { !$0.isEmpty }.joined(separator: "\n")
        }
        return output.isEmpty ? "tart (\(status))" : output
    }
}

private func errnoText(_ value: Int32) -> String {
    NSError(domain: NSPOSIXErrorDomain, code: Int(value)).localizedDescription
}

public struct TartEnvironment: Sendable {
    public var home: URL?
    public var autoPrune: Bool
    public var pruneLimit: Int?

    public init(home: URL? = nil, autoPrune: Bool = true, pruneLimit: Int? = nil) {
        self.home = home
        self.autoPrune = autoPrune
        self.pruneLimit = pruneLimit
    }

    // Tart 2.41 仅从命令参数读取克隆清理上限。
    public static func applyingClonePruneLimit(to arguments: [String], environment: [String: String]) -> [String] {
        guard arguments.first == "clone",
              !arguments.contains(where: { $0 == "--prune-limit" || $0.hasPrefix("--prune-limit=") })
        else { return arguments }
        return arguments + ["--prune-limit", environment["TART_CLONE_PRUNE_LIMIT"] ?? "100"]
    }

    public func applying(to base: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        var environment = base
        if let home { environment["TART_HOME"] = home.path }
        environment["TART_NO_AUTO_PRUNE"] = autoPrune ? nil : "1"
        environment["TART_CLONE_PRUNE_LIMIT"] = pruneLimit.map(String.init)
        return environment
    }
}

public struct ProcessTartClient: TartClient {
    public let executable: URL
    public let environment: [String: String]

    private let logDirectory: URL

    public init(executable: URL, environment: [String: String] = ProcessInfo.processInfo.environment,
                logDirectory: URL = TartLog.directory) {
        self.executable = executable
        self.environment = environment
        self.logDirectory = logDirectory
    }

    public func execute(_ arguments: [String], input: Data?, timeout: Duration) async throws -> TartOutput {
        let arguments = TartEnvironment.applyingClonePruneLimit(to: arguments, environment: environment)
        let invocation = ShortInvocation()
        let start = ProcessInfo.processInfo.systemUptime
        let category: TartLog.Category = arguments == ["--version"] ? .locator : .client
        func log(_ status: Int32?, _ output: String, failed: Bool = false) {
            let protected: String
            if let input, let secret = String(data: input, encoding: .utf8)?.trimmingCharacters(in: .newlines),
               !secret.isEmpty {
                protected = output.replacingOccurrences(of: secret, with: "••••")
            } else {
                protected = output
            }
            TartLog.command(category, executable: executable, arguments: arguments, status: status,
                            elapsed: ProcessInfo.processInfo.systemUptime - start, output: protected, failed: failed,
                            directory: logDirectory)
        }
        do {
            let (output, status, timedOut) = try await withTaskCancellationHandler {
                try await invocation.run(executable, arguments, environment, input: input, timeout: timeout)
            } onCancel: {
                Task { await invocation.stop(timedOut: false) }
            }
            let failed = timedOut || Task.isCancelled || status != 0
            log(status, failed ? output.diagnostic : "", failed: failed)
            try Task.checkCancellation()
            if failed {
                throw TartCommandError(arguments: arguments, status: status, output: output.diagnostic, timedOut: timedOut)
            }
            return output
        } catch let error as TartCommandError {
            throw error
        } catch {
            if error is CancellationError { throw error }
            log(nil, error.localizedDescription, failed: true)
            throw TartCommandError(arguments: arguments, status: -1, output: error.localizedDescription, timedOut: false)
        }
    }
}

// 短命令的输出先写匿名文件，以免某个输出管道写满后卡住进程。
private func captureFile() throws -> FileHandle {
    guard let file = tmpfile() else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    defer { fclose(file) }
    let descriptor = dup(fileno(file))
    guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
}

private actor ShortInvocation {
    private let process = Process()
    private var waiter: CheckedContinuation<Void, Never>?
    private var timedOut = false
    private var killTask: Task<Void, Never>?

    func run(
        _ executable: URL, _ arguments: [String], _ environment: [String: String], input: Data?, timeout: Duration
    ) async throws -> (TartOutput, Int32, Bool) {
        try Task.checkCancellation()
        let out = try captureFile()
        let err = try captureFile()
        let stdin = input.map { _ in Pipe() }
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
        process.standardOutput = out
        process.standardError = err
        if let stdin { process.standardInput = stdin } else { process.standardInput = FileHandle.nullDevice }
        process.terminationHandler = { [weak self] _ in Task { await self?.didExit() } }
        try process.run()
        let deadline = Task {
            try await Task.sleep(for: timeout)
            stop(timedOut: true)
        }
        defer {
            deadline.cancel()
            killTask?.cancel()
        }

        let writer = input.flatMap { bytes in
            stdin.map { pipe in
                Task.detached {
                    let handle = pipe.fileHandleForWriting
                    defer { try? handle.close() }
                    _ = fcntl(handle.fileDescriptor, F_SETNOSIGPIPE, 1)
                    try handle.write(contentsOf: bytes)
                }
            }
        }
        await withCheckedContinuation { waiter = $0 }
        let status = process.terminationStatus
        if status == 0 && !timedOut { try await writer?.value }
        try out.seek(toOffset: 0)
        try err.seek(toOffset: 0)
        let output = try TartOutput(stdout: out.readToEnd() ?? Data(), stderr: err.readToEnd() ?? Data())
        return (output, status, timedOut)
    }

    func stop(timedOut: Bool) {
        guard process.isRunning else { return }
        self.timedOut = self.timedOut || timedOut
        process.terminate()
        if killTask == nil {
            killTask = Task {
                do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
        }
    }

    private func didExit() {
        waiter?.resume()
        waiter = nil
    }
}
