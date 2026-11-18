import Darwin
import Foundation
import Synchronization

public enum RunMonitor {
    public static func execute() -> Int32 {
        let request: RunRequest
        do {
            let input = try FileHandle.standardInput.readToEnd() ?? Data()
            request = try JSONDecoder().decode(RunRequest.self, from: input)
        } catch {
            reply(.failed(error.localizedDescription))
            return 1
        }
        let start = ProcessInfo.processInfo.systemUptime
        let file = TartLog.runFile(name: request.name, directory: request.logDirectory)
        let process = Process()
        var launched = false
        do {
            try rotate(file)
            let log = try FileHandle(forWritingTo: file)
            defer { try? log.close() }
            let secrets = TartLog.secrets(in: request.arguments)
            let scratch = secrets.isEmpty ? nil : try RunScratchFile()
            process.executableURL = request.executable
            process.arguments = request.arguments
            process.environment = ProcessInfo.processInfo.environment.merging(request.environment) { _, new in new }
            process.currentDirectoryURL = request.vmDirectory
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = scratch?.writer ?? log
            process.standardError = scratch?.writer ?? log
            let started = ProcessInfo.processInfo.systemUptime
            let duration = Mutex<TimeInterval>(0)
            let completion = DispatchGroup()
            completion.enter()
            process.terminationHandler = { _ in
                duration.withLock { $0 = ProcessInfo.processInfo.systemUptime - started }
                completion.leave()
            }
            try process.run()
            launched = true
            signal(SIGPIPE, SIG_IGN)
            reply(.started(process.processIdentifier))
            if let scratch {
                var filter = RunOutputFilter(secrets: secrets)
                do {
                    while completion.wait(timeout: .now() + .milliseconds(100)) == .timedOut {
                        try filter.drain(scratch.reader, to: log, final: false)
                    }
                    try filter.drain(scratch.reader, to: log, final: true)
                } catch {
                    TartLog.error(.launcher, message: error.localizedDescription, directory: request.logDirectory)
                }
            }
            completion.wait()
            let elapsed = duration.withLock { $0 }
            let tail: String
            do { tail = try TartLog.tail(file) } catch { tail = error.localizedDescription }
            let event = RunExit(name: request.name, status: process.terminationStatus, startupFailed: elapsed < 5, output: tail)
            TartLog.command(.launcher, executable: request.executable, arguments: request.arguments,
                status: event.status, elapsed: elapsed, output: tail, failed: event.startupFailed, directory: request.logDirectory)
            try FileHandle.standardError.write(contentsOf: JSONEncoder().encode(event))
            return 0
        } catch {
            let reason = TartLog.hide(error.localizedDescription, secrets: TartLog.secrets(in: request.arguments))
            if !launched { reply(.failed(reason)) }
            TartLog.command(.launcher, executable: request.executable, arguments: request.arguments, status: nil,
                elapsed: ProcessInfo.processInfo.systemUptime - start, output: reason, directory: request.logDirectory)
            return 1
        }
    }

    private static func reply(_ result: RunStarted) {
        if let data = try? JSONEncoder().encode(result) { try? FileHandle.standardOutput.write(contentsOf: data) }
        try? FileHandle.standardOutput.close()
    }

    private static func rotate(_ file: URL) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let generation = { (n: Int) in n == 0 ? file : file.appendingPathExtension(String(n)) }
        if manager.fileExists(atPath: generation(4).path) { try manager.removeItem(at: generation(4)) }
        for index in (0...3).reversed() where manager.fileExists(atPath: generation(index).path) {
            try manager.moveItem(at: generation(index), to: generation(index + 1))
        }
        try Data().write(to: file, options: .withoutOverwriting)
    }
}
