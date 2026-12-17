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

    @Test func legacyStoreKeepsTheSelectedProfileAndOtherPreferences() throws {
        try withStore { store, url in
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            func legacyObject(_ profile: Profile, name: String) throws -> [String: Any] {
                var object = try #require(JSONSerialization.jsonObject(with: encoder.encode(profile)) as? [String: Any])
                object["name"] = name
                return object
            }
            let first = try legacyObject(Profile(), name: "日常")
            var chosen = Profile()
            chosen.suspendable = true
            chosen.network.mode = .bridged
            chosen.network.interface = "en0"
            let second = try legacyObject(chosen, name: "开发")
            var snapshot = SnapshotRecord(name: "one.snap-20261118-130001", createdAt: Date(timeIntervalSince1970: 1), originalMAC: "AA:BB")
            let snapshots = try JSONSerialization.jsonObject(with: encoder.encode([snapshot]))
            let legacy = try JSONSerialization.data(withJSONObject: [
                "version": 1,
                "vms": ["one": ["defaultProfileID": chosen.id.uuidString, "profiles": [first, second],
                               "sshUser": "dev", "snapshots": snapshots, "macAddress": "AA:BB"]],
            ])
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try legacy.write(to: url)
            try store.reload()
            let vm = try #require(store.vms["one"])
            #expect(vm.profile == chosen)
            #expect(vm.sshUser == "dev")
            #expect(vm.snapshots == [snapshot])
            #expect(vm.macAddress == "AA:BB")
            #expect(vm.systemIcon == nil)
            #expect(try Data(contentsOf: url) == legacy)

            snapshot.note = "系统更新前"
            try store.putSnapshot(snapshot, for: "one")
            let saved = try Data(contentsOf: url)
            let document = try #require(JSONSerialization.jsonObject(with: saved) as? [String: Any])
            let machines = try #require(document["vms"] as? [String: [String: Any]])
            let record = try #require(machines["one"])
            #expect(Set(record.keys) == ["profile", "sshUser", "snapshots", "macAddress"])
            let profile = try #require(record["profile"] as? [String: Any])
            #expect(profile["name"] == nil)
            #expect(try ProfileStore(fileURL: url).vms == store.vms)
            #expect(store.vms["one"]?.profile == chosen)
            try store.removeSnapshot(snapshot.name, for: "one")
            #expect(store.vms["one"]?.snapshots.isEmpty == true)
        }
    }

    @Test func snapshotsAppendNewNamesAndReplaceExistingOnes() throws {
        try withStore { store, url in
            try store.reconcile(names: ["one"], macAddresses: [:])
            let first = SnapshotRecord(name: "one.snap-1", createdAt: Date(timeIntervalSince1970: 1), originalMAC: "AA:BB")
            var second = SnapshotRecord(name: "one.snap-2", createdAt: Date(timeIntervalSince1970: 2), originalMAC: "AA:BB")
            try store.putSnapshot(first, for: "one")
            try store.putSnapshot(second, for: "one")
            second.note = "升级前"
            try store.putSnapshot(second, for: "one")
            #expect(store.vms["one"]?.snapshots == [first, second])
            #expect(try ProfileStore(fileURL: url).vms == store.vms)
            #expect(throws: ProfileStoreError.unknownVM) { try store.putSnapshot(first, for: "missing") }
        }
    }

    @Test func unknownMachinesAndUnreadableDocumentsAreRejected() throws {
        try withStore { store, url in
            try store.reconcile(names: ["one"], macAddresses: [:])
            #expect(throws: ProfileStoreError.unknownVM) { try store.setSSHUser("dev", for: "missing") }
            #expect(throws: ProfileStoreError.unknownVM) { try store.renameVM("missing", to: "other") }
            try store.renameVM("one", to: "one")
            try store.removeVM("missing")
            #expect(store.vms.keys.sorted() == ["one"])

            let saved = try Data(contentsOf: url)
            var document = try #require(JSONSerialization.jsonObject(with: saved) as? [String: Any])
            document["version"] = 2
            try JSONSerialization.data(withJSONObject: document).write(to: url)
            #expect(throws: ProfileStoreError.invalidFile) { try store.reload() }

            // 手工改过的文件里出现明文密码时拒绝载入，而不是继续传给 tart。
            document["version"] = 1
            var machines = try #require(document["vms"] as? [String: [String: Any]])
            var profile = try #require(machines["one"]?["profile"] as? [String: Any])
            profile["extraArguments"] = ["--provisioning-opts=password=plain"]
            machines["one"]?["profile"] = profile
            document["vms"] = machines
            try JSONSerialization.data(withJSONObject: document).write(to: url)
            #expect(throws: ProfileStoreError.inlinePassword) { try store.reload() }
            #expect(store.vms["one"]?.profile.extraArguments == [])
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

    @Test func settingsAndSSHUserAreSavedTogether() throws {
        try withStore { store, url in
            try store.reconcile(names: ["one"], macAddresses: [:])
            let original = try #require(store.vms["one"])
            var profile = original.profile
            profile.suspendable = true
            try FileManager.default.removeItem(at: url)
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            #expect(throws: (any Error).self) {
                try store.save(profile, for: "one", password: nil, sshUser: "developer")
            }
            #expect(store.vms["one"] == original)
            try FileManager.default.removeItem(at: url)
            try store.save(profile, for: "one", password: nil, sshUser: "developer")
            let saved = try ProfileStore(fileURL: url)
            #expect(saved.vms["one"]?.profile == profile)
            #expect(saved.vms["one"]?.sshUser == "developer")
        }
    }

    @Test(arguments: [true, false])
    func createdIconAndProfileSurviveReconciliationAndRename(alreadyDiscovered: Bool) throws {
        try withStore { store, url in
            let icon = "SystemIcon-macos26"
            let mac = "AA:BB"
            if alreadyDiscovered {
                try store.reconcile(names: ["source"], macAddresses: ["source": mac])
            }
            var profile = Profile()
            profile.display = .headless
            try store.saveCreatedProfile(profile, for: "source", password: nil, systemIcon: icon)
            try store.reconcile(names: ["source"], macAddresses: ["source": mac])
            try store.renameVM("source", to: "renamed")
            try store.reconcile(names: ["renamed-again"], macAddresses: ["renamed-again": mac])
            try store.reload()
            let preferences = try #require(store.vms["renamed-again"])
            #expect(preferences.profile == profile)
            #expect(preferences.systemIcon == icon)
            #expect(preferences.macAddress == mac)
        }
    }

    @Test func cloneCarriesIconAndOverwritingFromAnUnmarkedSourceClearsIt() throws {
        try withStore { store, _ in
            let icon = "SystemIcon-ubuntu"
            try store.saveCreatedProfile(Profile(), for: "source", password: nil, systemIcon: icon)
            try store.saveClonedIcon(from: "source", to: "clone")
            let profile = try #require(store.vms["clone"]?.profile)
            try store.reconcile(names: ["source", "clone", "other"], macAddresses: [:])
            try store.reload()
            #expect(store.vms["clone"]?.systemIcon == icon)
            try store.saveClonedIcon(from: "other", to: "clone")
            try store.reload()
            #expect(store.vms["clone"]?.systemIcon == nil)
            #expect(store.vms["clone"]?.profile == profile)
            #expect(store.vms["source"]?.systemIcon == icon)
        }
    }

    @Test func passwordsCannotReachDiskThroughExtraArguments() throws {
        try withStore { store, url in
            try store.reconcile(names: ["one"], macAddresses: [:])
            var profile = try #require(store.vms["one"]?.profile)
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

    @Test func createdProfilePersistsAndRollsBackCredentialsOnWriteFailure() throws {
        let directory = URL.temporaryDirectory.appending(path: "tartkit-store-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "profiles.json")
        var passwords: [UUID: String] = [:]
        let store = try ProfileStore(fileURL: url, readPassword: { passwords[$0] }, writePassword: { passwords[$1] = $0 })
        var profile = Profile()
        profile.display = .headless
        profile.provisioning = .init()
        try store.saveCreatedProfile(profile, for: "one", password: "unit-test-password")
        #expect(try ProfileStore(fileURL: url).vms["one"]?.profile == profile)
        #expect(passwords[profile.id] == "unit-test-password")
        let previous = try Data(contentsOf: url)
        #expect(!String(decoding: previous, as: UTF8.self).contains("unit-test-password"))
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        let other = Profile()
        #expect(throws: (any Error).self) {
            try store.saveCreatedProfile(other, for: "two", password: "second-test-password")
        }
        #expect(store.vms["two"] == nil)
        #expect(passwords[other.id] == nil)
        profile.display = .vnc
        #expect(throws: (any Error).self) {
            try store.save(profile, for: "one", password: "new-test-password")
        }
        #expect(store.vms["one"]?.profile.display == .headless)
        #expect(passwords[profile.id] == "unit-test-password")

        try FileManager.default.removeItem(at: url)
        try previous.write(to: url)
        try store.save(profile, for: "one", password: "updated-test-password")
        #expect(passwords[profile.id] == "updated-test-password")
        try store.removeVM("one")
        #expect(passwords.isEmpty)
    }

    @Test(arguments: [true, false])
    func replacedProfileRemovesOnlyTheOldPasswordAfterSaving(setsNewPassword: Bool) throws {
        let directory = URL.temporaryDirectory.appending(path: "tartkit-store-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "profiles.json")
        var previous = Profile()
        previous.provisioning = .init()
        var replacement = Profile()
        replacement.display = .headless
        if setsNewPassword { replacement.provisioning = .init() }
        let replacementPassword = setsNewPassword ? "replacement-test-password" : nil
        let priorReplacementPassword = setsNewPassword ? "prior-test-password" : nil
        var passwords: [UUID: String] = [:]
        passwords[replacement.id] = priorReplacementPassword
        let store = try ProfileStore(fileURL: url, readPassword: { passwords[$0] }, writePassword: { passwords[$1] = $0 })
        try store.saveCreatedProfile(previous, for: "one", password: "previous-test-password")

        let file = try Data(contentsOf: url)
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        #expect(throws: (any Error).self) {
            try store.saveCreatedProfile(replacement, for: "one", password: replacementPassword)
        }
        #expect(store.vms["one"]?.profile.id == previous.id)
        #expect(passwords[previous.id] == "previous-test-password")
        #expect(passwords[replacement.id] == priorReplacementPassword)

        try FileManager.default.removeItem(at: url)
        try file.write(to: url)
        try store.saveCreatedProfile(replacement, for: "one", password: replacementPassword)
        #expect(try ProfileStore(fileURL: url).vms["one"]?.profile == replacement)
        #expect(passwords[previous.id] == nil)
        #expect(passwords[replacement.id] == replacementPassword)
        #expect(throws: ProfileStoreError.unknownVM) {
            try store.save(previous, for: "one", password: "stale-editor-password")
        }
        #expect(passwords[previous.id] == nil)
    }
}
