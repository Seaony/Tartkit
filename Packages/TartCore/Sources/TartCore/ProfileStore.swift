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
    public fileprivate(set) var defaultProfileID: UUID
    public fileprivate(set) var sshUser = "admin"
    public fileprivate(set) var profiles: [Profile]
    public fileprivate(set) var snapshots: [SnapshotRecord] = []
    public fileprivate(set) var macAddress: String?

    public var defaultProfile: Profile {
        // 读取文件时和每次修改后都保证默认配置存在。
        profiles.first { $0.id == defaultProfileID }!
    }

    public init() {
        let daily = Profile()
        defaultProfileID = daily.id
        profiles = [daily]
    }
}

public enum ProfileStoreError: String, LocalizedError {
    case invalidFile = "启动配置文件格式不正确"
    case unknownVM = "找不到这台虚拟机的配置"
    case existingVM = "目标名称已有虚拟机配置"
    case unknownProfile = "找不到这套启动配置"
    case lastProfile = "每台虚拟机至少需要一套启动配置"
    case inlinePassword = "首次启动密码请在首次启动设置中填写"
    case emptyName = "请输入配置名称"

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
            guard document.version == 1, document.vms.values.allSatisfy({ preferences in
                preferences.profiles.contains { $0.id == preferences.defaultProfileID }
            }) else { throw ProfileStoreError.invalidFile }
            guard !document.vms.values.contains(where: { $0.profiles.contains(where: \.containsInlineProvisioningPassword) })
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
        guard !profile.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ProfileStoreError.emptyName
        }
        guard !profile.containsInlineProvisioningPassword else { throw ProfileStoreError.inlinePassword }
        try edit(vm) { preferences in
            if let index = preferences.profiles.firstIndex(where: { $0.id == profile.id }) {
                preferences.profiles[index] = profile
            } else {
                preferences.profiles.append(profile)
            }
        }
    }

    public func save(_ profile: Profile, for vm: String, password: String?) throws {
        let old = try readPassword(profile.id)
        if old == password {
            try save(profile, for: vm)
            return
        }
        try writePassword(password, profile.id)
        do {
            try save(profile, for: vm)
        } catch {
            try writePassword(old, profile.id)
            throw error
        }
    }

    @discardableResult
    public func duplicate(_ id: UUID, for vm: String, name: String) throws -> Profile {
        guard var copy = vms[vm]?.profiles.first(where: { $0.id == id }) else {
            throw ProfileStoreError.unknownProfile
        }
        copy.id = UUID()
        copy.name = name
        let password = copy.provisioning == nil ? nil : try readPassword(id)
        if let password { try writePassword(password, copy.id) }
        do {
            try save(copy, for: vm)
        } catch {
            if password != nil { try writePassword(nil, copy.id) }
            throw error
        }
        return copy
    }

    public func setDefault(_ id: UUID, for vm: String) throws {
        try edit(vm) { preferences in
            guard preferences.profiles.contains(where: { $0.id == id }) else { throw ProfileStoreError.unknownProfile }
            preferences.defaultProfileID = id
        }
    }

    public func deleteProfile(_ id: UUID, for vm: String) throws {
        try edit(vm) { preferences in
            guard let index = preferences.profiles.firstIndex(where: { $0.id == id }) else {
                throw ProfileStoreError.unknownProfile
            }
            guard preferences.profiles.count > 1 else { throw ProfileStoreError.lastProfile }
            preferences.profiles.remove(at: index)
            if preferences.defaultProfileID == id { preferences.defaultProfileID = preferences.profiles[0].id }
        }
        try writePassword(nil, id)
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
        for profile in removed.profiles { try writePassword(nil, profile.id) }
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
