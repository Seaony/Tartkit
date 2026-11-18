import Foundation

public struct RunExit: Codable, Sendable {
    public let name: String
    public let status: Int32
    public let startupFailed: Bool
    public let output: String
}

struct RunRequest: Codable {
    let name: String
    let executable: URL
    let arguments: [String]
    let environment: [String: String]
    let vmDirectory: URL
    let logDirectory: URL
}

enum RunStarted: Codable {
    case started(Int32)
    case failed(String)
}

public actor RunLauncher {
    public enum LaunchError: Error { case alreadyRunning }

    private let logDirectory: URL
    private let monitorExecutable: URL
    private var monitors: [String: Process] = [:]

    public init(logDirectory: URL = TartLog.directory, monitorExecutable: URL? = nil) {
        self.logDirectory = logDirectory
        self.monitorExecutable = monitorExecutable
            ?? Bundle.main.bundleURL.appending(path: "Contents/Helpers/TartkitRunMonitor")
    }

    @discardableResult
    public func launch(
        name: String, executable: URL, arguments: [String], environment: [String: String],
        vmDirectory: URL, onExit: @escaping @Sendable (RunExit) -> Void
    ) throws -> Int32 {
        guard monitors[name] == nil else { throw LaunchError.alreadyRunning }
        let request = RunRequest(name: name, executable: executable, arguments: arguments, environment: environment,
            vmDirectory: vmDirectory, logDirectory: logDirectory)
        let input = try RunScratchFile()
        try input.writer.write(contentsOf: JSONEncoder().encode(request))
        let result = try RunScratchFile()
        let started = Pipe()
        let monitor = Process()
        monitor.executableURL = monitorExecutable
        monitor.standardInput = input.reader
        monitor.standardOutput = started
        monitor.standardError = result.writer
        let receipt = result.reader
        monitor.terminationHandler = { completed in
            Task {
                await self.finished(name: name, monitorPID: completed.processIdentifier, status: completed.terminationStatus,
                    receipt: receipt, onExit: onExit)
            }
        }
        do {
            try monitor.run()
        } catch {
            TartLog.command(.launcher, executable: executable, arguments: arguments, status: nil,
                elapsed: 0, output: error.localizedDescription, directory: logDirectory)
            throw error
        }
        // 只等 tart 成功启动这一刻；其后即使界面进程退出，监督进程仍能收尾。
        let acknowledgement = try started.fileHandleForReading.readToEnd() ?? Data()
        guard let response = try? JSONDecoder().decode(RunStarted.self, from: acknowledgement) else {
            throw CocoaError(.executableLoad, userInfo: [NSFilePathErrorKey: monitorExecutable.path])
        }
        switch response {
        case .started(let pid):
            monitors[name] = monitor
            return pid
        case .failed(let reason):
            throw NSError(domain: "com.seaony.Tartkit.RunMonitor", code: 1,
                userInfo: [NSLocalizedDescriptionKey: reason])
        }
    }

    private func finished(name: String, monitorPID: Int32, status: Int32, receipt: FileHandle,
        onExit: @Sendable (RunExit) -> Void) {
        guard monitors[name]?.processIdentifier == monitorPID else { return }
        monitors.removeValue(forKey: name)
        do {
            let data = try receipt.readToEnd() ?? Data()
            onExit(try JSONDecoder().decode(RunExit.self, from: data))
        } catch {
            TartLog.error(.launcher, message: error.localizedDescription, directory: logDirectory)
            onExit(RunExit(name: name, status: status, startupFailed: true, output: error.localizedDescription))
        }
    }
}
