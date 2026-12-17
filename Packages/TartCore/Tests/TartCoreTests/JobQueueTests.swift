import Foundation
import Testing
@testable import TartCore

@MainActor
struct JobQueueTests {
    @MainActor private struct Sandbox {
        let directory: URL
        let tool: URL
        let queue: JobQueue

        init(script: String) throws {
            directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
            tool = directory.appending(path: "tart")
            try Data(("#!/bin/sh\n" + script).utf8).write(to: tool)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tool.path)
            queue = JobQueue(logDirectory: directory)
        }

        func remove() throws { try FileManager.default.removeItem(at: directory) }
    }

    private func until(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while !condition() {
            try #require(ContinuousClock.now < deadline)
            try await Task.sleep(for: .milliseconds(15))
        }
    }

    @Test func streamsProgressAndRetainsErrors() async throws {
        let box = try Sandbox(script: """
            printf 'pulling disk...\n45%%\n'
            while [ -d "$TART_HOME" ] && [ ! -e "$TART_HOME/go" ]; do sleep 0.02; done
            echo "$TART_HOME" >&2
            exit 19
            """)
        defer { try? box.remove() }
        box.queue.enqueue(JobRequest(arguments: ["pull", "example/test"]),
                          executable: box.tool, environment: ["TART_HOME": box.directory.path])
        try await until { box.queue.jobs[0].progress == 0.45 }
        #expect(box.queue.jobs[0].stage == "pulling disk...")
        // 看到进度后才让脚本输出下一行；固定 sleep 的窗口在繁忙的 Runner 上会被错过，进度随即被下一行清空
        try Data().write(to: box.directory.appending(path: "go"))
        try await until { box.queue.jobs[0].state == .failed }
        #expect(box.queue.jobs[0].exitCode == 19)
        #expect(box.queue.jobs[0].output == "pulling disk...\n45%\n\(box.directory.path)\n")
        let log = try String(contentsOf: box.directory.appending(path: "tartkit.log"), encoding: .utf8)
        #expect(log.contains("pull example/test"))
        #expect(log.contains(box.queue.jobs[0].output))
    }

    @Test(arguments: [false, true])
    func interruptedDirectExportAndNextJob(existing: Bool) async throws {
        let box = try Sandbox(script: """
            if [ "$1" = export ]; then
                trap 'exit 130' INT
                printf half > "$3"
                echo 'exporting...'
                while :; do sleep 0.05; done
            fi
            echo "$2"
            """)
        defer { try? box.remove() }
        let destination = box.directory.appending(path: "vm.tvm")
        if existing { try Data("previous export".utf8).write(to: destination) }
        let export = JobRequest(arguments: ["export", "vm", destination.path])
        let first = box.queue.enqueue(export, executable: box.tool)
        let second = box.queue.enqueue(JobRequest(arguments: ["pull", "skipped"]), executable: box.tool)
        box.queue.enqueue(JobRequest(arguments: ["pull", "next"]), executable: box.tool)
        box.queue.cancel(second)
        try await until { box.queue.jobs[0].stage == "exporting..." }
        box.queue.cancel(first)
        try await until { box.queue.jobs[2].state == .succeeded }
        #expect(box.queue.jobs.map(\.state) == [.cancelled, .cancelled, .succeeded])
        #expect(box.queue.jobs[0].exitCode != 0)
        #expect(box.queue.jobs[1].exitCode == nil)
        #expect(box.queue.jobs[2].output == "next\n")
        #expect(box.queue.jobs[0].incompleteExport == existing)
        if existing {
            #expect(try String(contentsOf: destination, encoding: .utf8) == "half")
        } else {
            #expect(!FileManager.default.fileExists(atPath: destination.path))
        }
    }

    @Test func successfulExportReplacesDestination() async throws {
        let box = try Sandbox(script: "printf success > \"$3\"")
        defer { try? box.remove() }
        let destination = box.directory.appending(path: "vm.tvm")
        try Data("old".utf8).write(to: destination)
        let request = JobRequest(arguments: ["export", "vm", destination.path])
        box.queue.enqueue(request, executable: box.tool)
        try await until { !box.queue.jobs[0].state.isActive }
        #expect(box.queue.jobs[0].state == .succeeded)
        #expect(try String(contentsOf: destination, encoding: .utf8) == "success")
    }

    @Test func directExportPreviewAndCopyMatchItsDestination() throws {
        let box = try Sandbox(script: "printf finished > \"$3\"")
        defer { try? box.remove() }
        let file = box.directory.appending(path: "test's archive.tvm")
        let request = JobRequest(arguments: ["export", "vm", file.path])
        let context = TartCommandContext(executable: box.tool, environment: [:])
        let commands = request.commands(in: context)
        #expect(commands.preview == context.preview(request.arguments))
        #expect(commands.copy == context.copyCommand(request.arguments))
        let shell = Process()
        shell.executableURL = URL(filePath: "/bin/zsh")
        shell.arguments = ["-c", commands.copy]
        try shell.run()
        shell.waitUntilExit()
        #expect(shell.terminationStatus == 0)
        #expect(try String(contentsOf: file, encoding: .utf8) == "finished")
    }

    @Test(arguments: ["create", "import"])
    func stagedCommandsShowOnlyTheTwoTartCalls(_ command: String) throws {
        let request = JobRequest(arguments: command == "create" ? ["create", "vm", "--linux"] : ["import", "archive.tvm", "vm"])
        let context = TartCommandContext(executable: URL(filePath: "/bin/echo"), environment: [:])
        let stage = try #require(request.temporaryVM)
        let shortID = stage.split(separator: "-").last!
        #expect(shortID.count == 6 && shortID.allSatisfy(\.isHexDigit))
        let rename = ["rename", stage, "vm"]
        let result = request.commands(in: context)
        #expect(result.preview.split(separator: "\n").map(String.init) == [context.preview(request.executionArguments), context.preview(rename)])
        #expect(result.copy == [context.copyCommand(request.executionArguments), context.copyCommand(rename)].joined(separator: " && "))
    }

    private static let stagedCommands = """
        case "$1" in
          create|import)
            if [ "$1" = create ]; then stage="$2"; else stage="$3"; fi
            mkdir -p "$TART_HOME/vms/$stage"
            echo preparing
            trap 'exit 130' INT
            while [ ! -f "$TART_HOME/go" ]; do sleep 0.03; done
            ;;
          rename)
            if [ -e "$TART_HOME/vms/$3" ]; then echo "target already exists" >&2; exit 64; fi
            mv "$TART_HOME/vms/$2" "$TART_HOME/vms/$3"
            ;;
          delete) rmdir "$TART_HOME/vms/$2" ;;
        esac
        """

    @Test(arguments: ["create", "import"])
    func publicationPreservesACompetingVM(_ operation: String) async throws {
        let box = try Sandbox(script: Self.stagedCommands)
        defer { try? box.remove() }
        let name = "existing.snap-20261118-120000"
        let request = JobRequest(arguments: operation == "create" ? ["create", name, "--linux"] : ["import", "disk.tvm", name])
        let env = ["TART_HOME": box.directory.path]
        let destination = box.directory.appending(path: "vms/" + name)
        box.queue.enqueue(request, executable: box.tool, environment: env)
        try await until { box.queue.jobs[0].stage == "preparing" }
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
        try Data("existing".utf8).write(to: destination.appending(path: "original"))
        try Data().write(to: box.directory.appending(path: "go"))
        try await until { !box.queue.hasActiveJobs }
        #expect(box.queue.jobs[0].state == .failed)
        #expect(box.queue.jobs[0].exitCode == 64)
        #expect(box.queue.jobs[0].output.contains("target already exists"))
        #expect(try String(contentsOf: destination.appending(path: "original"), encoding: .utf8) == "existing")
        #expect(try FileManager.default.contentsOfDirectory(atPath: box.directory.appending(path: "vms").path) == [name])
        box.queue.enqueue(request, executable: box.tool, environment: env)
        #expect(box.queue.jobs[1].state == .failed)
        #expect(box.queue.jobs[1].exitCode == nil)
    }

    @Test func reservedDestinationsAndCancellation() async throws {
        let box = try Sandbox(script: Self.stagedCommands)
        defer { try? box.remove() }
        let env = ["TART_HOME": box.directory.path]
        let active = box.queue.enqueue(JobRequest(arguments: ["create", "active", "--linux"]), executable: box.tool, environment: env)
        let pending = box.queue.enqueue(JobRequest(arguments: ["import", "disk.tvm", "pending"]), executable: box.tool, environment: env)
        box.queue.enqueue(JobRequest(arguments: ["clone", "source", "pending", "--overwrite"]), executable: box.tool, environment: env)
        #expect(box.queue.jobs.map(\.state) == [.running, .queued, .failed])
        #expect(box.queue.reservedNames(in: box.directory) == ["active", "pending"])
        try await until { box.queue.jobs[0].stage == "preparing" }
        box.queue.cancel(pending)
        box.queue.cancel(active)
        try await until { !box.queue.hasActiveJobs }
        #expect(box.queue.jobs.map(\.state) == [.cancelled, .cancelled, .failed])
        #expect(try FileManager.default.contentsOfDirectory(atPath: box.directory.appending(path: "vms").path).isEmpty)
    }

    @Test func spawnFailureDoesNotStopQueue() async throws {
        let box = try Sandbox(script: "exit 0")
        defer { try? box.remove() }
        let request = JobRequest(arguments: ["clone", "a", "b"])
        box.queue.enqueue(request, executable: box.directory.appending(path: "missing"))
        box.queue.enqueue(request, executable: box.tool)
        try await until { box.queue.jobs[1].state == .succeeded }
        #expect(box.queue.jobs[0].state == .failed)
        #expect(!box.queue.jobs[0].output.isEmpty)
    }

    @Test func cancellationEscalatesWhenTheToolIgnoresSignals() async throws {
        // 收到中断和 SIGTERM 只记一行继续运行；沙盒删除后自行退出，测试失败时也不留下进程。
        let box = try Sandbox(script: """
            trap 'echo INT' INT
            trap 'echo TERM' TERM
            echo started
            while [ -e "$0" ]; do sleep 0.05; done
            """)
        defer { try? box.remove() }
        let id = box.queue.enqueue(JobRequest(arguments: ["pull", "stubborn"]), executable: box.tool)
        try await until { box.queue.jobs[0].stage == "started" }
        let requested = ContinuousClock.now
        box.queue.cancel(id)
        #expect(box.queue.jobs[0].state == .cancelling)
        try await until { box.queue.jobs[0].state == .cancelled }
        // 信号也会发给脚本里的 sleep，shell 可能另外打印子进程被终止的提示，只核对脚本自己记下的行。
        let records = box.queue.jobs[0].output.split(separator: "\n").filter { ["started", "INT", "TERM"].contains($0) }
        #expect(records == ["started", "INT", "TERM"])
        #expect(box.queue.jobs[0].exitCode == SIGKILL)
        #expect(requested.duration(to: .now) >= .seconds(2))
    }
}
