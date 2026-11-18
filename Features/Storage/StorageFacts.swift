import Foundation
import TartCore

struct StorageUsage {
    var vmBytes: Int64 = 0
    var cacheBytes: Int64 = 0

    static func read(home: URL) async throws -> Self {
        try await Task.detached(priority: .utility) {
            func allocated(_ name: String) throws -> Int64 {
                let url = home.appending(component: name)
                guard FileManager.default.fileExists(atPath: url.path) else { return 0 }
                var problem: Error?
                let keys: Set<URLResourceKey> = [.isRegularFileKey, .totalFileAllocatedSizeKey]
                guard let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys), errorHandler: { _, error in
                    problem = error
                    return false
                }) else { throw CocoaError(.fileReadUnknown) }
                var bytes: Int64 = 0
                for case let file as URL in files {
                    let info = try file.resourceValues(forKeys: keys)
                    if info.isRegularFile == true { bytes += Int64(info.totalFileAllocatedSize ?? 0) }
                }
                if let problem { throw problem }
                return bytes
            }
            return try Self(vmBytes: allocated("vms"), cacheBytes: allocated("cache"))
        }.value
    }
}

extension PruneRule {
    func candidates(client: any TartClient, home: URL, value: Int) async throws -> [String] {
        let machines = try await client.list(source: "local").filter { !$0.running }
        return try await Task.detached(priority: .utility) {
            var touched: [Entry] = []
            for vm in machines {
                let directory = home.appending(path: "vms").appending(component: vm.name)
                guard let date = try directory.resourceValues(forKeys: [.contentAccessDateKey]).contentAccessDate else {
                    throw CocoaError(.fileReadUnknown)
                }
                var bytes = 0
                if self == .budget {
                    let disk = FileManager.default.fileExists(atPath: directory.appending(path: "disk.img").path) ? "disk.img" : "overlay.asif"
                    for name in ["config.json", disk, "nvram.bin"] {
                        guard let allocated = try directory.appending(path: name)
                            .resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize else {
                            throw CocoaError(.fileReadUnknown)
                        }
                        bytes += allocated
                    }
                }
                touched.append(Entry(name: vm.name, accessed: date, bytes: bytes, running: vm.running))
            }
            return select(touched, value: value)
        }.value
    }
}
