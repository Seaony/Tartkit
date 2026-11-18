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
            // 不同存储目录可以有同名机器。Tart 在 config.json 上的写锁由运行进程持有。
            let fd = open(vmDirectory.appending(component: "config.json").path, O_RDONLY)
            guard fd >= 0 else { return nil }
            defer { close(fd) }
            var lock = flock(l_start: 0, l_len: 0, l_pid: 0, l_type: Int16(F_RDLCK), l_whence: Int16(SEEK_SET))
            guard fcntl(fd, F_GETLK, &lock) == 0, lock.l_type != F_UNLCK, lock.l_pid > 0 else { return nil }
            candidates = [lock.l_pid]
        } else {
            let count = proc_listallpids(nil, 0)
            guard count > 0 else { return nil }
            var pids = [pid_t](repeating: 0, count: Int(count) + 64)
            let used = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.stride))
            candidates = Array(pids.prefix(Int(max(0, used))))
        }
        for pid in candidates where pid > 0 {
            var path = [UInt8](repeating: 0, count: Int(4 * MAXPATHLEN))
            let bytes = proc_pidpath(pid, &path, UInt32(path.count))
            guard bytes > 0, String(decoding: path.prefix(Int(bytes)), as: UTF8.self) == expectedPath,
                let argv = argv(pid: pid), argv.dropFirst().first == "run"
            else { continue }
            let arguments = Array(argv.dropFirst())
            guard vmName(arguments) == name else { continue }
            return Self(pid: pid, arguments: TartLog.redactedArguments(arguments))
        }
        return nil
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
