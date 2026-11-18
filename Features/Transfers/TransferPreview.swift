#if DEBUG
import SwiftUI
import TartCore

extension DevelopmentPreview {
    static func renderM4() throws {
        let directory = URL(filePath: "/tmp/tartkit-ui-preview/M4")
        let model = AppModel(profileFile: URL(filePath: "/tmp/tartkit-ui-preview/M4/profiles.json"))
        model.installation = TartInstallation(executable: URL(filePath: "/usr/local/bin/tart"), version: "2.41.1")
        model.machines = [VM(name: "codeedge-sequoia")]
        var drafts: [TransferDraft] = []
        for kind in TransferKind.allCases {
            var draft = TransferDraft(kind: kind, vm: "codeedge-sequoia")
            draft.name = "macOS-dev"
            draft.remoteNames = "registry.local/dev/macos:latest"
            if kind == .pull { draft.source = "registry.local/dev/linux:latest" }
            if [.import, .export].contains(kind) { draft.file = URL(filePath: "/Volumes/Backup/macOS-dev.tvm") }
            drafts.append(draft)
        }
        let active = Job(arguments: ["pull", "registry.local/dev/linux:latest"], state: .running,
                         progress: 0.42, stage: "pulling disk (3.1 GB compressed)...")
        let failed = Job(arguments: ["import", "/Volumes/Backup/old.tvm", "macOS-test"], state: .failed,
                         output: "Error: Invalid archive", exitCode: 1)
        for dark in [false, true] {
            let mode = dark ? "dark" : "light"
            for draft in drafts {
                let advanced = draft.kind == .clone || draft.kind == .push
                try saveNative(TransferView(model: model, previewDraft: draft, advanced: advanced)
                    .frame(width: 560).fixedSize(horizontal: false, vertical: true),
                    to: directory.appending(path: "\(draft.kind.rawValue)-\(mode).png"), dark: dark)
            }
            for (tag, jobs) in [("jobs-empty", [Job]()), ("jobs", [failed, active])] {
                try saveNative(JobsView(model: model, previewJobs: jobs).frame(width: 620, height: 360),
                               to: directory.appending(path: "\(tag)-\(mode).png"), dark: dark)
            }
        }
    }
}
#endif

#if DEBUG
@MainActor enum AlignTransferPreview {
    static func render() throws {
        let model = AppModel(profileFile: AlignmentPreview.directory.appending(path: "transfer-fixture.json"))
        model.installation = TartInstallation(executable: URL(filePath: "/usr/local/bin/tart"), version: "2.41.1")
        model.machines = [VM(name: "codeedge-sequoia"), VM(name: "codeedge-test")]
        let archive = URL(filePath: "/Volumes/Backup/macOS-dev.tvm")
        let views = TransferKind.allCases.map { kind in
            var draft = TransferDraft(kind: kind, vm: "codeedge-sequoia")
            draft.name = "macOS-dev"
            if kind == .clone {
                draft.name = "codeedge-test"
                draft.overwrite = true
            }
            if kind == .pull { draft.source = "registry.local/dev/linux:latest" }
            if kind == .push { draft.remoteNames = "registry.local/dev/macos:latest" }
            if kind == .export || kind == .import { draft.file = archive }
            return AnyView(TransferView(model: model, previewDraft: draft, advanced: kind == .clone || kind == .push)
                .frame(width: 576).fixedSize(horizontal: false, vertical: true))
        }
        let active = Job(arguments: ["pull", "registry.local/dev/linux:latest"], state: .running,
                         progress: 0.42, stage: "pulling disk (3.1 GB compressed)...")
        let failed = Job(arguments: ["import", archive.path, "macOS-test"], state: .failed,
                         output: "Error: Invalid archive", exitCode: 1)
        let jobs = [[failed, active], []].map { items in
            AnyView(JobsView(model: model, previewJobs: items).frame(width: 580, height: 340))
        }
        for dark in [false, true] {
            try AlignmentPreview.save(views[0], name: "create", dark: dark)
            try AlignmentPreview.sheet(Array(views.dropFirst()), name: "transfers", dark: dark, columns: 3)
            try AlignmentPreview.sheet(jobs, name: "jobs", dark: dark)
        }
    }
}
#endif
