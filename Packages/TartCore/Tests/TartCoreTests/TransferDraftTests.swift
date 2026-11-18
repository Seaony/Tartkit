import Foundation
import Testing
@testable import TartCore

struct TransferDraftTests {
    @Test func create() {
        var draft = TransferDraft(kind: .create)
        draft.name = "mac"
        #expect(draft.request.arguments == ["create", "mac", "--from-ipsw", "latest", "--disk-size", "50", "--disk-format", "raw"])
        draft.ipsw = .url
        draft.ipswLocation = "not a URL"
        #expect(draft.issue(existingVMs: [], linuxVMs: []) != nil)
        draft.ipswLocation = "https://example.test/mac.ipsw"
        #expect(draft.issue(existingVMs: [], linuxVMs: []) == nil)
        draft.linux = true
        draft.diskFormat = "asif"
        #expect(draft.request.arguments == ["create", "mac", "--linux", "--disk-size", "50", "--disk-format", "asif"])
    }

    @Test func cloneAndPull() {
        var clone = TransferDraft(kind: .clone, vm: "mac")
        clone.name = "copy"
        clone.overwrite = true
        clone.pruneLimit = "0"
        clone.stacked = true
        clone.insecure = true
        #expect(clone.issue(existingVMs: ["copy"], linuxVMs: []) == nil)
        #expect(clone.issue(existingVMs: ["copy"], linuxVMs: ["mac"]) != nil)
        #expect(clone.request.arguments == ["clone", "mac", "copy", "--stacked", "--overwrite", "--prune-limit", "0",
                                            "--insecure", "--concurrency", "4"])
        var pull = TransferDraft(kind: .pull)
        pull.source = "example.test/dev:latest"
        pull.concurrency = "2"
        #expect(pull.request.arguments == ["pull", "example.test/dev:latest", "--concurrency", "2"])
    }

    @Test func clonePruneLimitPrecedence() async throws {
        let environment = ["TART_CLONE_PRUNE_LIMIT": "7"]
        var draft = TransferDraft(kind: .clone, vm: "source")
        draft.name = "target"
        #expect(draft.request(environment: [:]).arguments.suffix(2) == ["--prune-limit", "100"])
        #expect(draft.request(environment: environment).arguments.suffix(2) == ["--prune-limit", "7"])
        #expect(draft.request(environment: ["TART_CLONE_PRUNE_LIMIT": "0"]).arguments.suffix(2) == ["--prune-limit", "0"])
        draft.pruneLimit = "0"
        #expect(draft.request(environment: environment).arguments == ["clone", "source", "target", "--prune-limit", "0", "--concurrency", "4"])
        let client = ProcessTartClient(executable: URL(filePath: "/bin/echo"), environment: environment)
        #expect(try await client.execute(["clone", "snapshot", "vm", "--overwrite"]).text == "clone snapshot vm --overwrite --prune-limit 7\n")
        #expect(try await client.execute(["clone", "vm", "snapshot", "--prune-limit=0"]).text == "clone vm snapshot --prune-limit=0\n")
        #expect(try await client.execute(["pull", "vm"]).text == "pull vm\n")
    }

    @Test func pushMultipleNamesAndLabels() {
        var draft = TransferDraft(kind: .push, vm: "mac")
        draft.remoteNames = "repo/a:latest\nrepo/b:1"
        draft.labels = "author=build\n note=two words"
        draft.populateCache = true
        draft.chunkSize = "2"
        #expect(draft.request.arguments == ["push", "mac", "repo/a:latest", "repo/b:1", "--chunk-size", "2",
                                            "--label", "author=build", "--label", "note=two words", "--populate-cache",
                                            "--concurrency", "4"])
    }

    @Test func importAndExport() {
        let file = URL(filePath: "/tmp/Dev VM.tvm")
        let incoming = TransferDraft(kind: .import, file: file)
        #expect(incoming.name == "Dev VM")
        #expect(incoming.request.arguments == ["import", "/tmp/Dev VM.tvm", "Dev VM"])
        #expect(incoming.issue(existingVMs: ["Dev VM"], linuxVMs: []) != nil)
        let export = TransferDraft(kind: .export, vm: "Dev VM", file: file)
        #expect(export.request.arguments == ["export", "Dev VM", file.path])
    }
}
