import Foundation
import Testing
@testable import TartCore

@Suite struct CreateSourceTests {
    @Test func preinstalledMacSourcesAndNames() {
        for system in MacTemplate.allCases {
            for flavor in TemplateFlavor.allCases {
                let base = system.slug + "-" + flavor.rawValue
                let draft = CreateSource.macOS(system).draft(flavor: flavor, existing: [base, base + "-2"])
                #expect(draft.name == base + "-3")
                #expect(draft.request.arguments == [
                    "clone", "ghcr.io/cirruslabs/macos-" + base + ":latest", base + "-3", "--concurrency", "4"
                ])
            }
        }
        #expect(CreateSource.macOS(.tahoe).draft().name == "tahoe-base")
    }

    @Test func linuxSourcesAndBlankDisk() {
        for (source, tag) in [(LinuxTemplate.ubuntu2404, "ubuntu:24.04"), (.ubuntu2204, "ubuntu:22.04"),
                              (.debian,"debian:latest"), (.fedora,"fedora:latest")] {
            let draft = CreateSource.linux(source).draft()
            #expect(draft.request.arguments == ["clone", "ghcr.io/cirruslabs/" + tag, draft.name, "--concurrency", "4"])
        }
        #expect(CreateSource.blankLinux.draft().request.arguments == ["create","linux","--linux","--disk-size","50","--disk-format","raw"])
    }

    @Test(arguments: ["", "   ", "--help"]) func customImageRequiresACloneSource(_ input: String) {
        var draft = CreateSource.customImage.draft()
        draft.source = input
        #expect(draft.issue(existingVMs: [], linuxVMs: []) != nil)
    }

    @Test func installerAndCustomSources() throws {
        let url = try #require(URL(string:"https://updates.cdn-apple.com/sample.ipsw"))
        let official = IPSWFirmware(version:"26.6.2", build:"25X42", url:url, size:10, date:.now)
        for (source, location) in [(CreateSource.official(official), url.absoluteString), (.latest, "latest"),
                                   (.customURL, "https://example.com/custom.ipsw"), (.localFile, "/Volumes/Test/Local.ipsw")] {
            var draft = source.draft()
            if source == .customURL || source == .localFile { draft.ipswLocation = location }
            #expect(draft.request.arguments == ["create",draft.name,"--from-ipsw",location,"--disk-size","50","--disk-format","raw"])
        }
        var custom = CreateSource.customImage.draft()
        custom.source = "example.com/debian:12"
        custom.insecure = true
        custom.pruneLimit = "0"
        #expect(custom.request.arguments == ["clone",custom.source,"vm","--prune-limit","0","--insecure","--concurrency","4"])
    }

    @Test(arguments: ["", "   "]) func emptyNamePreviewHasNoStageOrRunnableCommand(_ name: String) {
        let context = TartCommandContext(executable:nil, environment:[:])
        for source in [CreateSource.latest, .macOS(.tahoe), .blankLinux] {
            var draft = source.draft()
            draft.name = name
            let commands = draft.formCommands(in:context, environment:[:], namePlaceholder:"<名称>")
            #expect(commands.preview.contains("<名称>"))
            #expect(!commands.preview.contains(".tartkit-") && !commands.preview.contains("rename"))
            #expect(commands.copy.isEmpty)
            #expect(draft.issue(existingVMs:[], linuxVMs:[]) != nil)
        }
    }
}
