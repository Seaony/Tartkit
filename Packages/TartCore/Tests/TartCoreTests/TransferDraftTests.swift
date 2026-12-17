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

    @Test func namesMustBePlainAndUnclaimed() {
        var draft = TransferDraft(kind: .create)
        for invalid in ["a/b", ".", "..", "-v"] {
            draft.name = invalid
            #expect(draft.issue(existingVMs: [], linuxVMs: []) == "虚拟机名称不能是路径或选项")
        }
        draft.name = "queued"
        #expect(draft.issue(existingVMs: [], linuxVMs: [], reservedNames: ["queued"]) == "该名称已被使用")
        // 覆盖只放行已存在的机器，队列里正要生成的同名目标仍然拒绝。
        var clone = TransferDraft(kind: .clone, vm: "mac")
        clone.name = "queued"
        clone.overwrite = true
        #expect(clone.issue(existingVMs: ["queued"], linuxVMs: []) == nil)
        #expect(clone.issue(existingVMs: [], linuxVMs: [], reservedNames: ["queued"]) == "该名称已被使用")
    }

    @Test func createAndCloneFieldsAreChecked() {
        var create = TransferDraft(kind: .create)
        create.name = "mac"
        create.ipsw = .file
        #expect(create.issue(existingVMs: [], linuxVMs: []) == "请选择 IPSW 文件")
        create.ipswLocation = "/tmp/mac.ipsw"
        #expect(create.issue(existingVMs: [], linuxVMs: []) == nil)
        for size in ["0", "-1", "abc", "65536"] {
            create.diskSize = size
            #expect(create.issue(existingVMs: [], linuxVMs: []) == "磁盘大小须为正整数")
        }
        create.diskSize = "20"
        create.linux = true
        create.ipsw = .url
        create.ipswLocation = ""
        #expect(create.issue(existingVMs: [], linuxVMs: []) == nil)

        var clone = TransferDraft(kind: .clone, vm: "mac")
        clone.name = "mac"
        #expect(clone.issue(existingVMs: [], linuxVMs: []) == "来源与新名称不能相同")
        clone.name = "copy"
        clone.pruneLimit = "-1"
        #expect(clone.issue(existingVMs: [], linuxVMs: []) == "清理上限须为非负整数")
        clone.pruneLimit = ""
        clone.concurrency = "0"
        #expect(clone.issue(existingVMs: [], linuxVMs: []) == "并发数须为正整数")
    }

    @Test func registryAndFileTransfersNeedTheirInputs() {
        var pull = TransferDraft(kind: .pull)
        #expect(pull.issue(existingVMs: [], linuxVMs: []) == "请输入远程镜像名")
        pull.source = "--help"
        #expect(pull.issue(existingVMs: [], linuxVMs: []) == "请输入远程镜像名")
        pull.source = "example.test/dev:latest"
        pull.concurrency = "x"
        #expect(pull.issue(existingVMs: [], linuxVMs: []) == "并发数须为正整数")
        pull.concurrency = "8"
        #expect(pull.issue(existingVMs: [], linuxVMs: []) == nil)

        var push = TransferDraft(kind: .push)
        #expect(push.issue(existingVMs: [], linuxVMs: []) == "请选择虚拟机")
        push.source = "mac"
        for targets in [" \n", "repo/a:1\n--insecure"] {
            push.remoteNames = targets
            #expect(push.issue(existingVMs: [], linuxVMs: []) == "请填写推送目标")
        }
        push.remoteNames = "repo/a:1"
        for label in ["=value", "plain"] {
            push.labels = "ok=1\n" + label
            #expect(push.issue(existingVMs: [], linuxVMs: []) == "标签须使用 key=value 格式")
        }
        push.labels = "ok=1"
        push.chunkSize = "-1"
        #expect(push.issue(existingVMs: [], linuxVMs: []) == "分块大小须为非负整数")
        push.chunkSize = "0"
        #expect(push.issue(existingVMs: [], linuxVMs: []) == nil)

        let file = URL(filePath: "/tmp/vm.tvm")
        var incoming = TransferDraft(kind: .import)
        incoming.name = "vm"
        #expect(incoming.issue(existingVMs: [], linuxVMs: []) == "请选择导入文件")
        #expect(TransferDraft(kind: .export, vm: "vm").issue(existingVMs: [], linuxVMs: []) == "请选择导出位置")
        #expect(TransferDraft(kind: .export, file: file).issue(existingVMs: [], linuxVMs: []) == "请选择虚拟机")
        #expect(TransferDraft(kind: .export, vm: "vm", file: file).issue(existingVMs: ["vm"], linuxVMs: []) == nil)
    }

    @Test func filledFormsShowTheCommandsThatWillRun() throws {
        let context = TartCommandContext(executable: nil, environment: [:])
        var create = TransferDraft(kind: .create)
        create.name = "mac"
        let staged = try #require(create.request.temporaryVM)
        let commands = create.formCommands(in: context, environment: [:], namePlaceholder: "<名称>")
        #expect(commands.preview == "tart create \(staged) --from-ipsw latest --disk-size 50 --disk-format raw\ntart rename \(staged) mac")
        #expect(!commands.copy.isEmpty)
        var pull = TransferDraft(kind: .pull)
        pull.source = "example.test/dev:latest"
        #expect(pull.formCommands(in: context, environment: [:], namePlaceholder: "<名称>").preview ==
                "tart pull example.test/dev:latest --concurrency 4")
    }
}
