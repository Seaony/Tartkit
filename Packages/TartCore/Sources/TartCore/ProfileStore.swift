import CryptoKit
import Darwin
import Foundation
import Observation

public struct SnapshotRecord: Codable, Equatable, Identifiable, Sendable {
    public var id: String { name }
    public let name: String
    public var note: String
    public let createdAt: Date
    public let originalMAC: String?

    public init(name: String, note: String = "", createdAt: Date = .now, originalMAC: String?) {
        self.name = name
        self.note = note
        self.createdAt = createdAt
        self.originalMAC = originalMAC
    }
}

public struct VMPreferences: Codable, Equatable, Sendable {
    public fileprivate(set) var sshUser = "admin"
    public fileprivate(set) var profile = Profile()
    public fileprivate(set) var snapshots: [SnapshotRecord] = []
    public fileprivate(set) var macAddress: String?
    public fileprivate(set) var systemIcon: String?

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case sshUser, profile, snapshots, macAddress, systemIcon
    }

    private enum LegacyKeys: String, CodingKey {
        case defaultProfileID, profiles
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        sshUser = try values.decode(String.self, forKey: .sshUser)
        snapshots = try values.decode([SnapshotRecord].self, forKey: .snapshots)
        macAddress = try values.decodeIfPresent(String.self, forKey: .macAddress)
        systemIcon = try values.decodeIfPresent(String.self, forKey: .systemIcon)
        if values.contains(.profile) {
            profile = try values.decode(Profile.self, forKey: .profile)
        } else {
            // 保留旧默认配置的标识，首次启动密码仍能从钥匙串中读出。
            let legacy = try decoder.container(keyedBy: LegacyKeys.self)
            let id = try legacy.decode(UUID.self, forKey: .defaultProfileID)
            let choices = try legacy.decode([Profile].self, forKey: .profiles)
            guard let chosen = choices.first(where: { $0.id == id }) else { throw ProfileStoreError.invalidFile }
            profile = chosen
        }
    }
}

public enum ProfileStoreError: String, LocalizedError {
    case invalidFile = "虚拟机设置文件格式不正确"
    case unknownVM = "找不到这台虚拟机的设置"
    case existingVM = "目标名称已有保存的虚拟机设置"
    case inlinePassword = "首次启动密码请在首次启动设置中填写"

    public var errorDescription: String? {
        Bundle.main.localizedString(forKey: rawValue, value: rawValue, table: nil)
    }
}

@MainActor @Observable
public final class ProfileStore {
    private struct Document: Codable {
        var version = 1
        var vms: [String: VMPreferences] = [:]
    }

    public nonisolated static var defaultURL: URL {
        URL.applicationSupportDirectory.appending(path: "Tartkit/profiles.json")
    }

    // 卷和目录一起标识存储位置。同一外置盘改名后仍可找到原来的配置。
    public nonisolated static func storageID(for root: URL) throws -> String {
        let directory = root.standardizedFileURL.resolvingSymlinksInPath()
        let defaultHome = FileManager.default.homeDirectoryForCurrentUser.appending(component: ".tart")
        if directory.path == defaultHome.standardizedFileURL.resolvingSymlinksInPath().path {
            return "default"
        }
        var info = stat()
        guard stat(directory.path, &info) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: root.path])
        }
        let volume = try directory.resourceValues(forKeys: [.volumeUUIDStringKey]).volumeUUIDString
        let identity = "\(volume ?? directory.path):\(info.st_ino):\(info.st_birthtimespec.tv_sec):\(info.st_birthtimespec.tv_nsec)"
        return SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    public private(set) var vms: [String: VMPreferences]
    private let fileURL: URL
    private let readPassword: (UUID) throws -> String?
    private let writePassword: (String?, UUID) throws -> Void

    public convenience init(fileURL: URL = ProfileStore.defaultURL) throws {
        try self.init(fileURL: fileURL, readPassword: ProvisioningKeychain.password(for:),
                      writePassword: ProvisioningKeychain.setPassword(_:for:))
    }

    init(fileURL: URL, readPassword: @escaping (UUID) throws -> String?,
         writePassword: @escaping (String?, UUID) throws -> Void) throws {
        self.fileURL = fileURL
        self.readPassword = readPassword
        self.writePassword = writePassword
        vms = try Self.load(fileURL)
    }

    public func reload() throws {
        vms = try Self.load(fileURL)
    }

    private static func load(_ fileURL: URL) throws -> [String: VMPreferences] {
        do {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let document = try decoder.decode(Document.self, from: Data(contentsOf: fileURL))
            guard document.version == 1 else { throw ProfileStoreError.invalidFile }
            guard !document.vms.values.contains(where: { $0.profile.containsInlineProvisioningPassword })
            else { throw ProfileStoreError.inlinePassword }
            return document.vms
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return [:]
        }
    }

    public func reconcile(names: Set<String>, macAddresses: [String: String], previousNames: Set<String>? = nil) throws {
        var updated = vms
        let known = Set(vms.keys)
        let missing = Dictionary(grouping: (previousNames ?? known).intersection(known).subtracting(names)) { vms[$0]?.macAddress?.lowercased() }
        let present = Dictionary(grouping: names) { macAddresses[$0]?.lowercased() }
        for name in names.subtracting(known) {
            // MAC 唯一且旧名称已消失时才可确认是同一台机器。
            if let mac = macAddresses[name]?.lowercased(), present[mac]?.count == 1,
               let oldNames = missing[mac], oldNames.count == 1 {
                updated[name] = updated.removeValue(forKey: oldNames[0])
            } else {
                updated[name] = VMPreferences()
            }
        }
        for (name, mac) in macAddresses where names.contains(name) {
            updated[name]?.macAddress = mac
        }
        try persist(updated)
    }

    public func save(_ profile: Profile, for vm: String) throws {
        try persist(updatedProfile(profile, for: vm))
    }

    public func save(_ profile: Profile, for vm: String, password: String?, sshUser: String? = nil) throws {
        var updated = try updatedProfile(profile, for: vm)
        if let sshUser { updated[vm]?.sshUser = sshUser }
        try withUpdatedPassword(password, for: profile.id) { try persist(updated) }
    }

    public func saveCreatedProfile(_ profile: Profile, for vm: String, password: String?, systemIcon: String? = nil) throws {
        var updated = try updatedProfile(profile, for: vm, creating: true)
        updated[vm]?.systemIcon = systemIcon
        func saveRemovingOldPassword() throws {
            if let previous = vms[vm]?.profile, previous.id != profile.id, previous.provisioning != nil {
                try withUpdatedPassword(nil, for: previous.id) { try persist(updated) }
            } else {
                try persist(updated)
            }
        }
        if let password {
            try withUpdatedPassword(password, for: profile.id, then: saveRemovingOldPassword)
        } else {
            try saveRemovingOldPassword()
        }
    }

    public func saveClonedIcon(from source: String, to vm: String) throws {
        let icon = vms[source]?.systemIcon
        guard icon != vms[vm]?.systemIcon else { return }
        var updated = vms
        updated[vm, default: VMPreferences()].systemIcon = icon
        try persist(updated)
    }

    private func updatedProfile(_ profile: Profile, for vm: String, creating: Bool = false) throws -> [String: VMPreferences] {
        guard creating || vms[vm]?.profile.id == profile.id else { throw ProfileStoreError.unknownVM }
        guard !profile.containsInlineProvisioningPassword else { throw ProfileStoreError.inlinePassword }
        var updated = vms
        updated[vm, default: VMPreferences()].profile = profile
        return updated
    }

    private func withUpdatedPassword(_ password: String?, for id: UUID, then operation: () throws -> Void) throws {
        let old = try readPassword(id)
        if old == password {
            try operation()
            return
        }
        try writePassword(password, id)
        do {
            try operation()
        } catch {
            try writePassword(old, id)
            throw error
        }
    }

    public func renameVM(_ old: String, to new: String) throws {
        if old == new { return }
        var updated = vms
        guard updated[new] == nil else { throw ProfileStoreError.existingVM }
        guard let preferences = updated.removeValue(forKey: old) else { throw ProfileStoreError.unknownVM }
        updated[new] = preferences
        try persist(updated)
    }

    public func removeVM(_ vm: String) throws {
        var updated = vms
        guard let removed = updated.removeValue(forKey: vm) else { return }
        try persist(updated)
        try writePassword(nil, removed.profile.id)
    }

    public func setSSHUser(_ user: String, for vm: String) throws {
        try edit(vm) { $0.sshUser = user }
    }

    public func putSnapshot(_ record: SnapshotRecord, for vm: String) throws {
        try edit(vm) { preferences in
            if let index = preferences.snapshots.firstIndex(where: { $0.name == record.name }) {
                preferences.snapshots[index] = record
            } else {
                preferences.snapshots.append(record)
            }
        }
    }

    public func removeSnapshot(_ name: String, for vm: String) throws {
        try edit(vm) { $0.snapshots.removeAll { $0.name == name } }
    }

    private func edit(_ vm: String, _ change: (inout VMPreferences) throws -> Void) throws {
        var updated = vms
        guard var preferences = updated[vm] else { throw ProfileStoreError.unknownVM }
        try change(&preferences)
        updated[vm] = preferences
        try persist(updated)
    }

    private func persist(_ updated: [String: VMPreferences]) throws {
        guard updated != vms else { return }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(Document(vms: updated))
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
        vms = updated
    }
}

extension Profile {
    public var containsInlineProvisioningPassword: Bool {
        let flag = "--provisioning-opts"
        for (index, argument) in extraArguments.enumerated() {
            let value: Substring
            if argument.hasPrefix(flag + "=") {
                value = argument.dropFirst(flag.count + 1)
            } else if argument == flag, index + 1 < extraArguments.count {
                value = extraArguments[index + 1][...]
            } else { continue }
            if value.split(separator: ",").contains(where: {
                $0.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("password=")
            }) { return true }
        }
        return false
    }
}
