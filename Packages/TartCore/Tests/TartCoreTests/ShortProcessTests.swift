import Foundation
import Testing
@testable import TartCore

@Suite final class ShortProcessTests {
    private let logs = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    deinit { try? FileManager.default.removeItem(at: logs) }

    @Test func separatesStreamsAndKeepsWhitespace() async throws {
        let client = ProcessTartClient(executable: URL(filePath: "/bin/sh"), logDirectory: logs)
        let result = try await client.execute(["-c", "printf ' hi\\n\\n'; printf ' warning ' >&2"])
        #expect(result.text == " hi\n\n")
        #expect(result.stderr == Data(" warning ".utf8))
    }

    @Test func writesInputVerbatimAndClosesPipe() async throws {
        let client = ProcessTartClient(executable: URL(filePath: "/bin/cat"), logDirectory: logs)
        let bytes = Data(repeating: 42, count: 524_288)
        let result = try await client.execute([], input: bytes, timeout: .seconds(3))
        #expect(result.stdout == bytes)
    }

    @Test func reportsOriginalErrorAndStatus() async throws {
        let client = ProcessTartClient(executable: URL(filePath: "/bin/sh"), logDirectory: logs)
        do {
            _ = try await client.execute(["-c", "printf 'tart message\\n' >&2; exit 7"])
            Issue.record("Expected non-zero exit")
        } catch let error as TartCommandError {
            #expect(error.status == 7)
            #expect(error.output == "tart message\n")
            #expect(!error.timedOut)
        }
    }

    @Test func hidesStdinInPersistentDiagnostics() async throws {
        let client = ProcessTartClient(executable: URL(filePath: "/bin/sh"), logDirectory: logs)
        let secret = UUID().uuidString
        await #expect(throws: TartCommandError.self) {
            try await client.execute(["-c", "cat >&2; exit 1"], input: Data((secret + "\n").utf8), timeout: .seconds(2))
        }
        let record = try String(contentsOf: logs.appending(path: "tartkit.log"), encoding: .utf8)
        #expect(!record.contains(secret))
        #expect(record.contains("••••"))
    }

    @Test func timesOutWhenProcessIgnoresTermination() async throws {
        let client = ProcessTartClient(executable: URL(filePath: "/bin/sh"), logDirectory: logs)
        let start = ContinuousClock.now
        do {
            _ = try await client.execute(["-c", "trap '' TERM; echo waiting; exec /bin/sleep 6"],
                                         input: nil, timeout: .milliseconds(120))
            Issue.record("Expected timeout")
        } catch let error as TartCommandError {
            #expect(error.timedOut)
            #expect(error.output == "waiting\n")
            #expect(start.duration(to: .now) < .seconds(3))
        }
    }

    @Test func missingExecutableBecomesACommandError() async throws {
        let client = ProcessTartClient(executable: URL(filePath: "/missing/tartkit-tart"), logDirectory: logs)
        do {
            _ = try await client.execute(["list"])
            Issue.record("Expected launch failure")
        } catch let error as TartCommandError {
            #expect(error.status == -1)
            #expect(!error.timedOut)
            #expect(!error.output.isEmpty)
        }
        let record = try String(contentsOf: logs.appending(path: "tartkit.log"), encoding: .utf8)
        #expect(record.contains("/missing/tartkit-tart list [—, "))
    }

    @Test func errorTextsCombineWhatTheUserNeeds() {
        #expect(TartOutput(stdout: Data("list\n".utf8), stderr: Data("warning".utf8)).diagnostic == "warning\nlist\n")
        #expect(TartOutput(stdout: Data("list".utf8), stderr: Data("warning\n".utf8)).diagnostic == "warning\nlist")
        let timeout = NSError(domain: NSPOSIXErrorDomain, code: Int(ETIMEDOUT)).localizedDescription
        #expect(TartCommandError(arguments: ["pull"], status: 15, output: "partial", timedOut: true).errorDescription ==
                timeout + "\npartial")
        #expect(TartCommandError(arguments: ["pull"], status: 15, output: "", timedOut: true).errorDescription == timeout)
        #expect(TartCommandError(arguments: ["list"], status: 7, output: "", timedOut: false).errorDescription == "tart (7)")
    }

    @Test func cancellationTerminatesProcess() async throws {
        let client = ProcessTartClient(executable: URL(filePath: "/bin/sleep"), logDirectory: logs)
        let work = Task { try await client.execute(["10"]) }
        try await Task.sleep(for: .milliseconds(80))
        work.cancel()
        await #expect(throws: CancellationError.self) { try await work.value }
    }

    @Test func forwardsConfiguredEnvironment() async throws {
        let settings = TartEnvironment(home: URL(filePath: "/tmp/tartkit-client-tests"), autoPrune: false, pruneLimit: 9)
        let environment = settings.applying(to: ["OTHER": "keep"])
        let client = ProcessTartClient(executable: URL(filePath: "/usr/bin/env"), environment: environment, logDirectory: logs)
        let lines = Set(try await client.execute([]).text.split(separator: "\n").map(String.init))
        #expect(lines.isSuperset(of: ["OTHER=keep", "TART_HOME=/tmp/tartkit-client-tests", "TART_NO_AUTO_PRUNE=1",
                                       "TART_CLONE_PRUNE_LIMIT=9"]))
        #expect(TartEnvironment().applying(to: environment)["TART_NO_AUTO_PRUNE"] == nil)
    }

    @Test func versionUsesInjectedClient() async throws {
        struct Fixture: TartClient {
            func execute(_ arguments: [String], input: Data?, timeout: Duration) async throws -> TartOutput {
                #expect(arguments == ["--version"])
                #expect(input == nil)
                return TartOutput(stdout: Data("2.41.1\n".utf8))
            }
        }
        #expect(try await Fixture().version() == "2.41.1")
    }
}
