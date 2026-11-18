import Darwin
import Foundation
import Observation

@MainActor @Observable
public final class JobQueue {
    public private(set) var jobs: [Job] = []
    public var hasActiveJobs: Bool { jobs.contains { $0.state.isActive } }
    private let logDirectory: URL
    @ObservationIgnored private var pending: [Work] = []
    @ObservationIgnored private var active: Work?
    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var stopTask: Task<Void, Never>?
    @ObservationIgnored private var progress = JobProgress()
    @ObservationIgnored private var output = Data()

    private struct Work {
        let index: Int
        let request: JobRequest
        let executable: URL
        let environment: [String: String]
        let completion: @MainActor (Job) -> Void

        var home: URL {
            URL(filePath: environment["TART_HOME"] ?? NSHomeDirectory() + "/.tart").standardizedFileURL
        }

        func path(for name: String) -> URL {
            home.appending(component: "vms").appending(component: name)
        }
    }

    public init(logDirectory: URL = TartLog.directory) {
        self.logDirectory = logDirectory
    }

    public func reservedNames(in home: URL) -> Set<String> {
        let storage = home.standardizedFileURL.path
        let work = pending + [active].compactMap { $0 }
        return Set(work.compactMap { $0.home.path == storage && jobs[$0.index].state.isActive ? $0.request.destinationVM : nil })
    }

    @discardableResult
    public func enqueue(
        _ request: JobRequest, executable: URL,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        context: TartCommandContext? = nil, completion: @escaping @MainActor (Job) -> Void = { _ in }
    ) -> UUID {
        let request = request.applying(environment: environment)
        let commands = request.commands(in: context ?? TartCommandContext(executable: executable, environment: environment))
        let job = Job(arguments: request.arguments, previewCommand: commands.preview, replayCommand: commands.copy)
        let work = Work(index: jobs.count, request: request, executable: executable, environment: environment, completion: completion)
        if let name = request.destinationVM, reservedNames(in: work.home).contains(name) {
            var refused = job
            refused.state = .failed
            refused.output = CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: work.path(for: name).path]).localizedDescription
            jobs.append(refused)
            TartLog.error(.jobs, message: refused.output, directory: logDirectory)
            completion(refused)
            return job.id
        }
        jobs.append(job)
        pending.append(work)
        startNext()
        return job.id
    }

    public func cancel(_ id: UUID) {
        if let index = pending.firstIndex(where: { jobs[$0.index].id == id }) {
            let work = pending.remove(at: index)
            jobs[work.index].state = .cancelled
            work.completion(jobs[work.index])
            return
        }
        guard let active, jobs[active.index].id == id, jobs[active.index].state == .running,
              let process, process.isRunning else { return }
        jobs[active.index].state = .cancelling
        // 先让 tart 自己清理临时镜像；导入导出库有时不会响应中断。
        process.interrupt()
        stopTask = Task {
            do {
                try await Task.sleep(for: .seconds(1))
                if process.isRunning { process.terminate() }
                try await Task.sleep(for: .seconds(1))
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            } catch {}
        }
    }

    private func startNext() {
        guard active == nil, !pending.isEmpty else { return }
        let work = pending.removeFirst()
        active = work
        let clock = ContinuousClock.now
        let child = Process()
        let pipe = Pipe()
        child.executableURL = work.executable
        child.arguments = work.request.executionArguments
        child.environment = work.environment
        child.standardInput = FileHandle.nullDevice
        child.standardOutput = pipe
        child.standardError = pipe
        var newExport: NewExport?
        do {
            if let target = work.request.destinationVM {
                guard !target.isEmpty, !target.hasPrefix("-"), !target.contains("/"), target != ".", target != ".." else {
                    throw CocoaError(.fileWriteInvalidFileName)
                }
                let canOverwrite = work.request.arguments.first == "clone" && work.request.arguments.contains("--overwrite")
                let names = (canOverwrite ? [] : [target]) + [work.request.temporaryVM].compactMap { $0 }
                for name in names where FileManager.default.fileExists(atPath: work.path(for: name).path) {
                    throw CocoaError(.fileWriteFileExists, userInfo: [NSFilePathErrorKey: work.path(for: name).path])
                }
            }
            if let url = work.request.exportURL { newExport = try NewExport(at: url) }
            try child.run()
        } catch {
            finish(work, status: nil, error: error, started: clock, newExport: newExport)
            return
        }
        self.process = child
        jobs[work.index].state = .running
        let input = pipe.fileHandleForReading
        // 从同一个管道按顺序接收 stdout 和 stderr，保留 tart 原始报错的上下文。
        Task.detached { [self] in
            while true {
                let data = input.availableData
                if data.isEmpty { break }
                await receive(data, index: work.index)
            }
            child.waitUntilExit()
            await completeProcess(work, status: child.terminationStatus, started: clock, newExport: newExport)
        }
    }

    private func receive(_ data: Data, index: Int) {
        output.append(data)
        progress.append(data)
        jobs[index].progress = progress.fraction
        jobs[index].stage = progress.stage
    }

    private func completeProcess(_ work: Work, status: Int32, started: ContinuousClock.Instant, newExport: NewExport?) async {
        guard let stage = work.request.temporaryVM, let name = work.request.destinationVM else {
            finish(work, status: status, error: nil, started: started, newExport: newExport)
            return
        }

        // create/import 自身会替换目标，只有 rename 会在 Tart 的全局锁内拒绝同名机器。
        let client = ProcessTartClient(executable: work.executable, environment: work.environment)
        var errors: [String] = []
        var finalStatus = status
        let cancelled = jobs[work.index].state == .cancelling
        if status == 0 && !cancelled {
            do { try await client.rename(stage, to: name) }
            catch {
                finalStatus = (error as? TartCommandError)?.status ?? 1
                errors.append(error.localizedDescription)
            }
        }
        if (status != 0 || cancelled || !errors.isEmpty), FileManager.default.fileExists(atPath: work.path(for: stage).path) {
            do { try await client.delete([stage]) }
            catch { errors.append(error.localizedDescription) }
        }
        let error = errors.isEmpty ? nil : NSError(domain: "Tartkit", code: 1, userInfo: [NSLocalizedDescriptionKey: errors.joined(separator: "\n")])
        finish(work, status: finalStatus, error: error, started: started, newExport: newExport, primaryStatus: status)
    }

    private func finish(_ work: Work, status: Int32?, error: Error?, started: ContinuousClock.Instant, newExport: NewExport?, primaryStatus: Int32? = nil) {
        stopTask?.cancel()
        stopTask = nil
        progress.finish()
        let index = work.index
        let cancelled = jobs[index].state == .cancelling && (status != 0 || work.request.temporaryVM != nil)
        var errors = error.map { [$0.localizedDescription] } ?? []
        if status != 0, let newExport {
            do { try newExport.discard() }
            catch { errors.append(error.localizedDescription) }
        } else if let status, status != 0, work.request.exportURL != nil {
            jobs[index].incompleteExport = true
        }
        let rawText = String(decoding: output, as: UTF8.self)
        jobs[index].output = ([rawText] + errors).filter { !$0.isEmpty }.joined(separator: "\n")
        jobs[index].exitCode = status
        jobs[index].stage = progress.stage
        if errors.isEmpty, status == 0, !cancelled {
            jobs[index].state = .succeeded
            jobs[index].progress = 1
        } else {
            jobs[index].state = cancelled && errors.isEmpty ? .cancelled : .failed
        }
        let elapsed = started.duration(to: .now).components
        TartLog.command(.jobs, executable: work.executable, arguments: work.request.executionArguments, status: primaryStatus ?? status,
                        elapsed: Double(elapsed.seconds) + Double(elapsed.attoseconds) / 1e18,
                        output: jobs[index].output, failed: !errors.isEmpty, directory: logDirectory)
        process = nil
        active = nil
        progress = JobProgress()
        output.removeAll()
        work.completion(jobs[index])
        startNext()
    }
}

/// 取消时只清理本次新建的归档，保留用户选择覆盖的路径。
private struct NewExport {
    let url: URL
    let identity: stat

    init?(at url: URL) throws {
        let descriptor = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else {
            if errno == EEXIST { return nil }
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        defer { close(descriptor) }
        var file = stat()
        guard fstat(descriptor, &file) == 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
        self.url = url
        self.identity = file
    }

    func discard() throws {
        var current = stat()
        guard lstat(url.path, &current) == 0 else {
            if errno == ENOENT { return }
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        guard current.st_dev == identity.st_dev, current.st_ino == identity.st_ino else { return }
        try FileManager.default.removeItem(at: url)
    }
}
