import Darwin
import Foundation
import Testing
@testable import TartCore

private final class RunTestsBundle: NSObject {}

struct RunLauncherTests {
    private var monitor: URL {
        Bundle(for: RunTestsBundle.self).bundleURL.deletingLastPathComponent().appending(path: "TartkitRunMonitor")
    }
    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func earlyExitLogsBothStreamsAndReportsIndependently() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let launcher = RunLauncher(logDirectory: directory, monitorExecutable: monitor)
        let (events, sender) = AsyncStream<RunExit>.makeStream()
        for index in 0..<6 {
            _ = try await launcher.launch(name: "sample", executable: URL(filePath: "/bin/sh"),
                arguments: ["-c", "pwd; echo \"$VM_TEST\"; echo failure >&2; exit 7"],
                environment: ["VM_TEST": String(index)], vmDirectory: directory) { sender.yield($0) }
            var iterator = events.makeAsyncIterator()
            let exit = try #require(await iterator.next())
            #expect(exit.name == "sample")
            #expect(exit.status == 7)
            #expect(exit.startupFailed)
            #expect(exit.output.components(separatedBy: "\n").suffix(2) == [String(index), "failure"])
            #expect(exit.output.contains(directory.lastPathComponent))
        }
        let logs = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        #expect(logs.sorted() == ["sample.log", "sample.log.1", "sample.log.2", "sample.log.3", "sample.log.4", "tartkit.log"])
        let diagnostic = try String(contentsOf: directory.appending(path: "tartkit.log"), encoding: .utf8)
        #expect(diagnostic.contains("[7, "))
        #expect(diagnostic.contains("failure"))
    }

    @Test func reportsOriginalLaunchError() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let launcher = RunLauncher(logDirectory: directory, monitorExecutable: monitor)
        let missing = directory.appending(path: "missing-tart")
        do {
            _ = try await launcher.launch(name: "vm", executable: missing, arguments: ["run", "vm"],
                environment: [:], vmDirectory: directory) { _ in }
            Issue.record("应报告缺失的可执行文件")
        } catch {
            #expect(error.localizedDescription.contains("missing-tart"))
        }
    }

    @Test func rejectsDuplicateWhileProcessLives() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let launcher = RunLauncher(logDirectory: directory, monitorExecutable: monitor)
        let (events, sender) = AsyncStream<RunExit>.makeStream()
        let executable = URL(filePath: "/bin/sleep")
        let pid = try await launcher.launch(name: "duplicate", executable: executable, arguments: ["30"],
            environment: [:], vmDirectory: directory) { sender.yield($0) }
        await #expect(throws: RunLauncher.LaunchError.alreadyRunning) {
            try await launcher.launch(name: "duplicate", executable: executable,
                arguments: ["0"], environment: [:], vmDirectory: directory) { _ in }
        }
        kill(pid, SIGTERM)
        var iterator = events.makeAsyncIterator()
        #expect(await iterator.next()?.startupFailed == true)
    }

    @Test func findsExactTerminalProcessWithoutSplittingNames() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let executable = URL(filePath: "/bin/cat")
        let fifo = directory.appending(path: "run")
        #expect(mkfifo(fifo.path, 0o600) == 0)
        let name = "tartkit fixture \(UUID())"
        let process = Process()
        process.executableURL = executable
        process.arguments = ["run", name, "--no-graphics", "--suspendable"]
        process.currentDirectoryURL = directory
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        defer { process.terminate(); process.waitUntilExit() }
        let match = try #require(TartRunProcess.find(name: name, executable: executable))
        #expect(match.pid == process.processIdentifier)
        #expect(!match.hasWindow)
        #expect(match.suspendable)
        #expect(TartRunProcess.find(name: name + "x", executable: executable) == nil)
        #expect(TartRunProcess.vmName(["run", "--disk", "test.iso", "--net-bridged=en0", name]) == name)
    }

    @Test func lastTwentyLinesAndSecretRedaction() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let raw = directory.appending(path: "input")
        let sanitized = directory.appending(path: "output")
        let secret = "unique-测试"
        let prefix = String(repeating: "x", count: 65_532)
        let lines = (1...24).map(String.init)
        try Data((prefix + secret + "\n" + lines.joined(separator: "\n") + "\n").utf8).write(to: raw)
        try Data().write(to: sanitized)
        let input = try FileHandle(forReadingFrom: raw)
        let output = try FileHandle(forWritingTo: sanitized)
        defer { try? input.close(); try? output.close() }
        var filter = RunOutputFilter(secrets: [secret])
        try filter.drain(input, to: output, final: true)
        let result = try String(contentsOf: sanitized, encoding: .utf8)
        #expect(!result.contains(secret))
        #expect(result.contains(prefix + "••••"))
        #expect(try TartLog.tail(sanitized) == lines.suffix(20).joined(separator: "\n"))
        let args = ["run", "test", "--provisioning-opts", "username=admin,password=\(secret),enablesRemoteLogin=true"]
        TartLog.command(.launcher, executable: URL(filePath: "/bin/tart"), arguments: args, status: 2,
            elapsed: 0.2, output: "error \(secret)", directory: directory)
        let messages = try String(contentsOf: directory.appending(path: "tartkit.log"), encoding: .utf8)
        #expect(!messages.contains(secret))
        #expect(messages.contains("password=••••"))
        #expect(messages.contains("error ••••"))
    }

    @Test func secretsSplitAcrossReadsOrOnTheLastLineStayHidden() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let scratch = try RunScratchFile()
        let sanitized = directory.appending(path: "output")
        try Data().write(to: sanitized)
        let output = try FileHandle(forWritingTo: sanitized)
        defer { try? output.close() }
        var filter = RunOutputFilter(secrets: ["hunter2"])
        func written() throws -> String { try String(contentsOf: sanitized, encoding: .utf8) }
        try scratch.writer.write(contentsOf: Data("login hun".utf8))
        try filter.drain(scratch.reader, to: output, final: false)
        #expect(try written() == "")
        try scratch.writer.write(contentsOf: Data("ter2\nbye hunter2".utf8))
        try filter.drain(scratch.reader, to: output, final: false)
        #expect(try written() == "login ••••\n")
        try filter.drain(scratch.reader, to: output, final: true)
        #expect(try written() == "login ••••\nbye ••••")
    }

    @Test func provisioningPasswordNeverReachesRunLogs() async throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let launcher = RunLauncher(logDirectory: directory, monitorExecutable: monitor)
        let (events, sender) = AsyncStream<RunExit>.makeStream()
        let secret = "secret-" + UUID().uuidString
        try await launcher.launch(name: "provisioned", executable: URL(filePath: "/bin/sh"),
            arguments: ["-c", "printf '%s\\n' \"$2\"; printf 'last %s' \"$2\" >&2; exit 3",
                        "sh", "--provisioning-opts", "username=dev,password=" + secret],
            environment: [:], vmDirectory: directory) { sender.yield($0) }
        var iterator = events.makeAsyncIterator()
        let exit = try #require(await iterator.next())
        let redacted = "username=dev,password=••••"
        #expect(exit.status == 3)
        #expect(exit.output == redacted + "\nlast " + redacted)
        let run = try String(contentsOf: directory.appending(path: "provisioned.log"), encoding: .utf8)
        #expect(run == redacted + "\nlast " + redacted)
        let diagnostic = try String(contentsOf: directory.appending(path: "tartkit.log"), encoding: .utf8)
        #expect(!diagnostic.contains(secret))
        #expect(diagnostic.contains(redacted))
    }

    @Test func runningStateFollowsTheConfigLockOwner() throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let name = "locked \(UUID())"
        func machine(in home: URL) throws -> URL {
            let directory = home.appending(path: "vms").appending(component: name)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try Data("{}".utf8).write(to: directory.appending(component: "config.json"))
            return directory
        }
        // 用 perl 扮演 tart run：参数同为 run <名称>，并像 tart 一样给 config.json 加写锁。
        let script = """
            use Fcntl qw(F_SETLK F_WRLCK SEEK_SET);
            open(my $config, '+<', $ENV{TARTKIT_CONFIG}) or die $!;
            my $lock = pack('q q l s s', 0, 0, 0, F_WRLCK, SEEK_SET);
            fcntl($config, F_SETLK, $lock) or die $!;
            $| = 1;
            print "locked\\n";
            <STDIN>;
            """
        try Data(script.utf8).write(to: root.appending(component: "run"))
        let executable = URL(filePath: "/usr/bin/perl")
        var holders: [(process: Process, input: Pipe)] = []
        defer {
            for holder in holders {
                try? holder.input.fileHandleForWriting.close()
                holder.process.waitUntilExit()
            }
        }
        func hold(_ vm: URL) throws -> Int32 {
            let process = Process()
            let input = Pipe()
            let output = Pipe()
            process.executableURL = executable
            process.arguments = ["run", name, "--no-graphics"]
            process.currentDirectoryURL = root
            process.environment = ["TARTKIT_CONFIG": vm.appending(component: "config.json").path]
            process.standardInput = input
            process.standardOutput = output
            try process.run()
            holders.append((process, input))
            try #require(output.fileHandleForReading.availableData == Data("locked\n".utf8))
            return process.processIdentifier
        }
        // 两个存储目录里的同名机器同时运行，查找和计数都只认本目录配置锁的持有者。
        let first = root.appending(component: "first")
        let second = root.appending(component: "second")
        let idle = root.appending(component: "idle")
        let firstVM = try machine(in: first)
        let secondVM = try machine(in: second)
        let idleVM = try machine(in: idle)
        let firstPID = try hold(firstVM)
        let secondPID = try hold(secondVM)

        let match = try #require(TartRunProcess.find(name: name, executable: executable, vmDirectory: firstVM))
        #expect(match.pid == firstPID)
        #expect(!match.hasWindow)
        #expect(TartRunProcess.find(name: name, executable: executable, vmDirectory: secondVM)?.pid == secondPID)
        #expect(TartRunProcess.find(name: name, executable: executable, vmDirectory: idleVM) == nil)
        #expect(TartRunProcess.find(name: name + "x", executable: executable, vmDirectory: firstVM) == nil)
        #expect(TartRunProcess.runningCount(executable: executable, home: first) == 1)
        #expect(TartRunProcess.runningCount(executable: executable, home: second) == 1)
        #expect(TartRunProcess.runningCount(executable: executable, home: idle) == 0)
    }

    @Test func prunesExpiredDiagnosticRecords() throws {
        let directory = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "tartkit.log")
        let old = Calendar.current.date(byAdding: .day, value: -8, to: Date())!
        let recent = Calendar.current.date(byAdding: .day, value: -1, to: Date())!
        let lines = "[\(old.ISO8601Format())] [jobs] expired\nold detail\n[\(recent.ISO8601Format())] [profiles] retained\nrecent detail\n"
        try Data(lines.utf8).write(to: file)
        try FileManager.default.setAttributes([.modificationDate: recent], ofItemAtPath: file.path)
        TartLog.error(.inventory, message: "current", directory: directory)
        let result = try String(contentsOf: file, encoding: .utf8)
        #expect(!result.contains("expired"))
        #expect(!result.contains("old detail"))
        #expect(result.contains("retained\nrecent detail"))
        #expect(result.contains("current"))
    }
}
