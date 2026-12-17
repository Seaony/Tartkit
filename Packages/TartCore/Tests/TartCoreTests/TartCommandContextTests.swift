import Foundation
import Testing
@testable import TartCore

struct TartCommandContextTests {
    @Test func defaultDisplayIsShortAndCopiesUseTheActualProgram() throws {
        let program = URL(filePath: "/Applications/tart.app/Contents/MacOS/tart")
        let context = TartCommandContext(executable: program, environment: [:])
        #expect(context.preview(["run", "daily"]) == "tart run daily")
        let copied = context.copyCommand(["delete", "daily"])
        #expect(copied.contains(program.path))
        #expect(copied.contains("TART_HOME=" + FileManager.default.homeDirectoryForCurrentUser.appending(path: ".tart").path))
        #expect(copied.contains("-u TART_NO_AUTO_PRUNE"))
    }

    @Test func previewAndCopyUseTheExternalStoreInAnotherShell() async throws {
        let dir = FileManager.default.temporaryDirectory.appending(component: "tartkit context '" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let tool = dir.appending(component: "custom tart")
        let fake = """
        #!/bin/sh
        printf '%s\n' "$0" "$TART_HOME" "${TART_NO_AUTO_PRUNE-unset}" "${TART_CLONE_PRUNE_LIMIT-unset}" "$@"
        """
        try Data(fake.utf8).write(to: tool)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tool.path)
        let store = dir.appending(component: "external store")
        let remoteShell = ProcessTartClient(executable: URL(filePath: "/bin/sh"), environment: [
            "TART_HOME": dir.appending(component: "other store").path,
            "TART_NO_AUTO_PRUNE": "different", "TART_CLONE_PRUNE_LIMIT": "300"
        ], logDirectory: dir.appending(component: "logs"))
        let context = TartCommandContext(executable: tool, environment: [
            "TART_HOME": store.path, "TART_NO_AUTO_PRUNE": "1", "TART_CLONE_PRUNE_LIMIT": "17",
            "TART_REGISTRY_PASSWORD": "not-in-copy"
        ], customExecutable: true)
        let arguments = ["clone", "daily snapshot", "test's clone"]
        #expect(context.preview(arguments) == context.copyCommand(arguments))
        #expect(!context.preview(arguments).contains("not-in-copy"))
        let result = try await remoteShell.execute(["-c", context.copyCommand(arguments)])
        #expect(result.text.split(separator: "\n").map(String.init) ==
                [tool.path, store.path, "1", "17"] + arguments + ["--prune-limit", "17"])
        let custom = TartCommandContext(executable: tool, environment: ["TART_HOME": store.path], customExecutable: true)
        let cleared = try await remoteShell.execute(["-c", custom.copyCommand(["delete", "only here"])])
        #expect(cleared.text.split(separator: "\n").map(String.init) == [tool.path, store.path, "unset", "unset", "delete", "only here"])
    }

    @Test func explicitDefaultsKeepTheShortPreview() {
        let home = FileManager.default.homeDirectoryForCurrentUser.appending(path: ".tart").path
        let context = TartCommandContext(executable: nil, environment: ["TART_HOME": home, "TART_CLONE_PRUNE_LIMIT": "100"])
        #expect(context.preview(["clone", "a", "b"]) == "tart clone a b --prune-limit 100")
        let changed = TartCommandContext(executable: nil, environment: ["TART_CLONE_PRUNE_LIMIT": "50"])
        #expect(changed.preview(["clone", "a", "b"]) == changed.copyCommand(["clone", "a", "b"]))
        #expect(changed.preview(["clone", "a", "b"]).hasSuffix("tart clone a b --prune-limit 50"))
    }

    @Test func explicitPruneLimitAndPasswordRedaction() {
        let context = TartCommandContext(executable: URL(filePath: "/opt/custom/tart"), environment: ["TART_CLONE_PRUNE_LIMIT": "17"], customExecutable: true)
        #expect(context.copyCommand(["clone", "a", "b", "--prune-limit", "9"]).components(separatedBy: "--prune-limit").count == 2)
        for command in [context.copyCommand, context.preview] {
            let text = command(["run", "vm", "--provisioning-opts", "username=a,password=never-copy"])
            #expect(!text.contains("never-copy"))
        }
    }
}
