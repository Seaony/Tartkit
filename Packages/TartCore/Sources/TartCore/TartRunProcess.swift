import Darwin
import Foundation

public struct TartRunProcess: Sendable {
    public let pid: Int32
    public let arguments: [String]

    public var hasWindow: Bool {
        !arguments.contains { ["--no-graphics", "--vnc", "--vnc-experimental"].contains($0) }
    }
    public var suspendable: Bool { arguments.contains("--suspendable") }

    public static func find(name: String, executable: URL, vmDirectory: URL? = nil) -> Self? {
        let expectedPath = executable.resolvingSymlinksInPath().path
        let candidates: [pid_t]
        if let vmDirectory {
            guard let pid = configOwner(in: vmDirectory) else { return nil }
            candidates = [pid]
        } else {
            candidates = allPIDs()
        }
        var path = [UInt8](repeating: 0, count: Int(4 * MAXPATHLEN))
        for pid in candidates {
            if let args = runArguments(pid: pid, executable: expectedPath, buffer: &path), vmName(args) == name {
                return Self(pid: pid, arguments: TartLog.redactedArguments(args))
            }
        }
        return nil
    }

    public static func runningCount(executable: URL, home: URL) -> Int {
        let expectedPath = executable.resolvingSymlinksInPath().path
        let vms = home.appending(component: "vms")
        var path = [UInt8](repeating: 0, count: Int(4 * MAXPATHLEN))
        var count = 0
        for pid in allPIDs() {
            guard let args = runArguments(pid: pid, executable: expectedPath, buffer: &path),
                  let name = vmName(args), configOwner(in: vms.appending(component: name)) == pid
            else { continue }
            count += 1
        }
        return count
    }

    private static func allPIDs() -> [pid_t] {
        let count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(count) + 64)
        let used = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride))
        return Array(pids.prefix(Int(max(0, used))))
    }

    private static func runArguments(pid: pid_t, executable: String, buffer: inout [UInt8]) -> [String]? {
        guard pid > 0 else { return nil }
        let bytes = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard bytes > 0, String(decoding: buffer.prefix(Int(bytes)), as: UTF8.self) == executable,
              let args = argv(pid: pid), args.dropFirst().first == "run" else { return nil }
        return Array(args.dropFirst())
    }

    private static func configOwner(in directory: URL) -> pid_t? {
        // 同名的机器可能来自别的存储目录；只有持有本目录配置写锁的进程算运行中。
        let fd = open(directory.appending(component: "config.json").path, O_RDONLY)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var lock = flock(l_start: 0, l_len: 0, l_pid: 0, l_type: Int16(F_RDLCK), l_whence: Int16(SEEK_SET))
        guard fcntl(fd, F_GETLK, &lock) == 0, lock.l_type != F_UNLCK, lock.l_pid > 0 else { return nil }
        return lock.l_pid
    }

    static func vmName(_ arguments: [String]) -> String? {
        let valueOptions: Set<String> = [
            "--serial-path", "--disk", "--rosetta", "--dir", "--net-bridged", "--net-fd",
            "--net-softnet-allow", "--net-softnet-block", "--net-softnet-control-fd",
            "--net-softnet-expose", "--root-disk-opts", "--provisioning-opts",
        ]
        var remaining = arguments.dropFirst().makeIterator()
        while let next = remaining.next() {
            if next == "--" { return remaining.next() }
            if valueOptions.contains(next) { _ = remaining.next() }
            else if !next.hasPrefix("-") { return next }
        }
        return nil
    }

    private static func argv(pid: pid_t) -> [String]? {
        var mib = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return nil }
        var bytes = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &bytes, &size, nil, 0) == 0,
            let executableEnd = bytes[MemoryLayout<Int32>.size..<size].firstIndex(of: 0)
        else { return nil }
        let count = bytes.withUnsafeBytes { $0.loadUnaligned(as: Int32.self) }
        var cursor = executableEnd
        while cursor < size && bytes[cursor] == 0 { cursor += 1 }
        var arguments: [String] = []
        while arguments.count < count, cursor < size, let end = bytes[cursor..<size].firstIndex(of: 0) {
            arguments.append(String(decoding: bytes[cursor..<end], as: UTF8.self))
            cursor = end + 1
        }
        return arguments
    }
}
