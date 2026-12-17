import Foundation
import Testing
@testable import TartCore

struct TartLogTests {
    @Test func runLogNamesStayInTheDirectoryAndApartFromDiagnostics() {
        let directory = URL(filePath: "/tmp/tartkit-logs", directoryHint: .isDirectory)
        let files = ["a/b", "a%2Fb", "tartkit", "TartKit", "%74artkit", "tartkit.1"].map {
            TartLog.runFile(name: $0, directory: directory)
        }
        #expect(files.map(\.lastPathComponent) ==
                ["a%2Fb.log", "a%252Fb.log", "%74artkit.log", "%74artKit.log", "%2574artkit.log", "tartkit.1.log"])
        #expect(files.allSatisfy { $0.deletingLastPathComponent().path == directory.path })
    }

    @Test func provisioningPasswordsAreHiddenInEitherOptionForm() {
        let inline = ["run", "vm", "--provisioning-opts=username=dev,password=p1,logsInAutomatically=true"]
        #expect(TartLog.redactedArguments(inline) ==
                ["run", "vm", "--provisioning-opts=username=dev,password=••••,logsInAutomatically=true"])
        #expect(TartLog.secrets(in: inline) == ["p1"])
        let separate = ["run", "vm", "--provisioning-opts", "password=p2"]
        #expect(TartLog.redactedArguments(separate) == ["run", "vm", "--provisioning-opts", "password=••••"])
        #expect(TartLog.secrets(in: separate) == ["p2"])
        // 空密码不会被当成要从输出里替换的文字；其他选项的值即使长得像密码也原样保留。
        let unrelated = ["--provisioning-opts", "password=", "--disk", "password=x"]
        #expect(TartLog.secrets(in: unrelated).isEmpty)
        #expect(TartLog.redactedArguments(unrelated) == ["--provisioning-opts", "password=••••", "--disk", "password=x"])
        #expect(TartLog.hide("a p1 b p2", secrets: ["p1", "p2"]) == "a •••• b ••••")
    }

    @Test func tailReadsShortFilesAndLinesAcrossChunks() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "run.log")
        try Data().write(to: file)
        #expect(try TartLog.tail(file) == "")
        try Data("one\ntwo".utf8).write(to: file)
        #expect(try TartLog.tail(file) == "one\ntwo")
        // 每行都比读取块长，多字节字符也会落在块边界上。
        let lines = (1...30).map { "第\($0)行" + String(repeating: "数", count: 3000) }
        try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: file)
        #expect(try TartLog.tail(file) == lines.suffix(20).joined(separator: "\n"))
        #expect(try TartLog.tail(file, lines: 1) == lines.last)
    }
}
