import Foundation
import Testing
@testable import TartCore

@Suite @MainActor
struct ProfileStoreTests {
    private func withStore(_ test: (ProfileStore, URL) throws -> Void) throws {
        let directory = URL.temporaryDirectory.appending(path: "tartkit-store-" + UUID().uuidString)
        let url = directory.appending(path: "Tartkit/profiles.json")
        var passwords: [UUID: String] = [:]
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = try ProfileStore(fileURL: url, readPassword: { passwords[$0] }, writePassword: { passwords[$1] = $0 })
        try test(store, url)
    }

    @Test func storageIDDistinguishesReplacementAndRecognizesMovedDirectory() throws {
        let root = URL.temporaryDirectory.appending(path: "tartkit-tart-home-identity-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let original = root.appending(component: "primary")
        let moved = root.appending(component: "backup")
        try FileManager.default.createDirectory(at: original, withIntermediateDirectories: true)
        let saved = try ProfileStore.storageID(for: original)
        try FileManager.default.moveItem(at: original, to: moved)
        try FileManager.default.createDirectory(at: original, withIntermediateDirectories: false)
        #expect(try ProfileStore.storageID(for: moved) == saved)
        #expect(try ProfileStore.storageID(for: original) != saved)
        #expect(try ProfileStore.storageID(for: FileManager.default.homeDirectoryForCurrentUser.appending(component: ".tart")) == "default")
    }

    @Test func restartRestoresDefaultSSHAndSnapshot() throws {
        try withStore { store, url in
            try store.reconcile(names: ["one"], macAddresses: ["one": "AA:BB"])
            let daily = try #require(store.vms["one"]?.defaultProfile)
            #expect(daily.name == "日常")
            var second = try store.duplicate(daily.id, for: "one", name: "开发")
            second.suspendable = true
            try store.save(second, for: "one")
            try store.setDefault(second.id, for: "one")
            try store.setSSHUser("dev", for: "one")
            var snapshot = SnapshotRecord(name: "one.snap-20261118-130001", createdAt: Date(timeIntervalSince1970: 1), originalMAC: "AA:BB")
            try store.putSnapshot(snapshot, for: "one")
            snapshot.note = "系统更新前"
            try store.putSnapshot(snapshot, for: "one")
            let reopened = try ProfileStore(fileURL: url)
            let vm = try #require(reopened.vms["one"])
            #expect(vm.defaultProfile == second)
            #expect(vm.sshUser == "dev")
            #expect(vm.snapshots == [snapshot])
            try store.deleteProfile(second.id, for: "one")
            try store.removeSnapshot(snapshot.name, for: "one")
            #expect(store.vms["one"]?.defaultProfile == daily)
            #expect(store.vms["one"]?.snapshots.isEmpty == true)
            #expect(throws: ProfileStoreError.lastProfile) { try store.deleteProfile(daily.id, for: "one") }
        }
    }

    @Test func renamesFollowUniqueMACOnly() throws {
        try withStore { store, _ in
            try store.reconcile(names: ["one"], macAddresses: ["one": "AA:BB"])
            try store.setSSHUser("dev", for: "one")
            try store.renameVM("one", to: "two")
            try store.reconcile(names: ["three"], macAddresses: ["three": "aa:bb"])
            #expect(store.vms.keys.sorted() == ["three"])
            #expect(store.vms["three"]?.sshUser == "dev")
            try store.reconcile(names: ["alpha", "beta"], macAddresses: ["alpha": "AA:BB", "beta": "aa:bb"])
            #expect(store.vms["three"]?.sshUser == "dev")
            #expect(store.vms["alpha"]?.sshUser == "admin")
            #expect(throws: ProfileStoreError.existingVM) { try store.renameVM("three", to: "alpha") }
            try store.removeVM("three")
            #expect(store.vms["three"] == nil)
        }
    }

    @Test func passwordsCannotReachDiskThroughExtraArguments() throws {
        try withStore { store, url in
            try store.reconcile(names: ["one"], macAddresses: [:])
            var profile = try #require(store.vms["one"]?.defaultProfile)
            for arguments in [["--provisioning-opts", "username=dev,password=secret-example"],
                              ["--provisioning-opts=password=secret-example,username=dev"]] {
                profile.extraArguments = arguments
                #expect(throws: ProfileStoreError.inlinePassword) { try store.save(profile, for: "one") }
            }
            let contents = try String(contentsOf: url, encoding: .utf8)
            #expect(!contents.contains("secret-example"))
            #expect(try ProfileStore(fileURL: url).vms == store.vms)
        }
    }

    @Test func failedWritesDoNotChangeMemoryAndDamagedFileSurfaces() throws {
        try withStore { store, url in
            try store.reconcile(names: ["one"], macAddresses: [:])
            try FileManager.default.removeItem(at: url)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            #expect(throws: (any Error).self) { try store.setSSHUser("new-value", for: "one") }
            #expect(store.vms["one"]?.sshUser == "admin")
            try FileManager.default.removeItem(at: url)
            try Data("{".utf8).write(to: url)
            #expect(throws: DecodingError.self) { try ProfileStore(fileURL: url) }
            #expect(try String(contentsOf: url, encoding: .utf8) == "{")
        }
    }

    @Test func duplicatedCredentialsUseNewIdentityAndAreRemovedOnDelete() throws {
        let directory = URL.temporaryDirectory.appending(path: "tartkit-store-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "profiles.json")
        var passwords: [UUID: String] = [:]
        let store = try ProfileStore(fileURL: url, readPassword: { passwords[$0] }, writePassword: { passwords[$1] = $0 })
        try store.reconcile(names: ["one"], macAddresses: [:])
        var profile = try #require(store.vms["one"]?.defaultProfile)
        profile.provisioning = .init()
        try store.save(profile, for: "one", password: "unit-test-password")
        var invalid = profile
        invalid.name = ""
        #expect(throws: ProfileStoreError.emptyName) {
            try store.save(invalid, for: "one", password: "new-test-password")
        }
        #expect(passwords[profile.id] == "unit-test-password")
        let copy = try store.duplicate(profile.id, for: "one", name: "副本")
        #expect(passwords[copy.id] == passwords[profile.id])
        #expect(try !String(contentsOf: url, encoding: .utf8).contains("unit-test-password"))
        try store.deleteProfile(copy.id, for: "one")
        #expect(passwords[copy.id] == nil)
        #expect(passwords[profile.id] == "unit-test-password")
        try store.removeVM("one")
        #expect(passwords.isEmpty)
    }
}
