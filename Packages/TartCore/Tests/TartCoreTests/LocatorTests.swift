import Foundation
import Testing
@testable import TartCore

@Test func explicitPathOverridesSearch() async throws {
    let missing = try await TartLocator.locate(customPath: "/missing/tartkit-test/tart")
    #expect(missing == nil)
    let old = try await TartLocator.locate(customPath: "/usr/bin/true", version: { _ in "2.9.1" })
    #expect(old?.needsUpgrade == true)
    let current = try await TartLocator.locate(customPath: "/usr/bin/true", version: { _ in "2.41.1" })
    #expect(current?.needsUpgrade == false)
}

@Test func searchesPathThenUserBinForAnExecutable() throws {
    let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    defer { try? FileManager.default.removeItem(at: root) }
    func tool(in directory: String, executable: Bool) throws -> URL {
        let folder = root.appending(path: directory, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(component: "tart")
        try Data("#!/bin/sh\n".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: executable ? 0o755 : 0o644], ofItemAtPath: file.path)
        return file
    }
    let plain = try tool(in: "plain", executable: false)
    let found = try tool(in: "found", executable: true)
    let local = try tool(in: "home/.local/bin", executable: true)
    let home = root.appending(path: "home")
    let path = [plain, found].map { $0.deletingLastPathComponent().path }.joined(separator: ":")
    #expect(TartLocator.executable(customPath: "", environment: ["PATH": path], home: home)?.path == found.path)
    #expect(TartLocator.executable(customPath: "", environment: [:], home: home)?.path == local.path)
    #expect(TartLocator.executable(customPath: "~/missing-tartkit-tart", environment: ["PATH": path], home: home) == nil)
}
