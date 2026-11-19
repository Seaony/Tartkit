import Darwin
import Foundation
import TartCore
import Virtualization

@MainActor
enum FirstBootEligibility {
    private static let key = "firstBootDiskStamps"

    // 卷、文件编号和创建时间随磁盘走，改名不会丢标记；外部启动改写磁盘后也会失效。
    private static func stamp(vm: String, home: URL) -> (id: String, modified: String)? {
        let disk = home.appending(component: "vms").appending(component: vm).appending(component: "disk.img")
        var info = stat()
        guard stat(disk.path, &info) == 0 else { return nil }
        let id = "\(info.st_dev):\(info.st_ino):\(info.st_birthtimespec.tv_sec):\(info.st_birthtimespec.tv_nsec)"
        return (id, "\(info.st_mtimespec.tv_sec):\(info.st_mtimespec.tv_nsec)")
    }

    static func contains(vm: String, home: URL) -> Bool {
        guard let disk = stamp(vm: vm, home: home) else { return false }
        return UserDefaults.standard.dictionary(forKey: key)?[disk.id] as? String == disk.modified
    }

    static func consume(vm: String, home: URL) {
        guard let disk = stamp(vm: vm, home: home),
              var stamps = UserDefaults.standard.dictionary(forKey: key),
              stamps.removeValue(forKey: disk.id) != nil else { return }
        UserDefaults.standard.set(stamps, forKey: key)
    }

    static func register(_ draft: TransferDraft, home: URL, submitted: Date, catalogMajor: Int? = nil) async throws {
        guard draft.kind == .create, !draft.linux, let disk = stamp(vm: draft.name, home: home) else { return }
        if let catalogMajor {
            if catalogMajor >= 27 { record(disk) }
            return
        }
        let file: URL
        if draft.ipsw == .file {
            file = URL(filePath: draft.ipswLocation)
        } else {
            // tart 从网址安装时先写入 IPSW 缓存，命中缓存也会更新访问时间。
            let folder = home.appending(path: "cache/IPSWs")
            let candidates = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentAccessDateKey])
                .filter { url in
                    guard url.pathExtension.lowercased() == "ipsw" else { return false }
                    return try url.resourceValues(forKeys: [.contentAccessDateKey]).contentAccessDate.map { $0 >= submitted } ?? false
                }
            // 另一个进程也用了缓存时，无法从多个文件断定是哪一版。
            guard candidates.count == 1 else { return }
            file = candidates[0]
        }
        let image = try await VZMacOSRestoreImage.image(from: file.resolvingSymlinksInPath())
        guard image.operatingSystemVersion.majorVersion >= 27 else { return }
        record(disk)
    }

    private static func record(_ disk: (id: String, modified: String)) {
        var entries = UserDefaults.standard.dictionary(forKey: key) ?? [:]
        entries[disk.id] = disk.modified
        UserDefaults.standard.set(entries, forKey: key)
    }
}
