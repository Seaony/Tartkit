import Darwin
import Foundation

// 两个描述符各自维护读写位置。先解除文件链接，再写入参数和未脱敏输出。
struct RunScratchFile {
    let writer: FileHandle
    let reader: FileHandle

    init() throws {
        var template = Array(FileManager.default.temporaryDirectory.appending(path: "tartkit-run-XXXXXX").path.utf8CString)
        let fd = mkstemp(&template)
        guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        writer = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        let input = open(template, O_RDONLY)
        guard unlink(template) == 0 else {
            if input >= 0 { Darwin.close(input) }
            throw POSIXError(.EIO)
        }
        guard input >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        reader = FileHandle(fileDescriptor: input, closeOnDealloc: true)
    }
}

// 按完整行去掉密码，避免密码恰好跨过读取块的边界。
struct RunOutputFilter {
    private var pending = Data()
    let secrets: [String]

    init(secrets: [String]) { self.secrets = secrets }

    mutating func drain(_ input: FileHandle, to output: FileHandle, final: Bool) throws {
        while let chunk = try input.read(upToCount: 65536), !chunk.isEmpty {
            pending.append(chunk)
            while let newline = pending.firstIndex(of: 10) {
                let line = TartLog.hide(String(decoding: pending[...newline], as: UTF8.self), secrets: secrets)
                try output.write(contentsOf: Data(line.utf8))
                pending.removeSubrange(...newline)
            }
        }
        if final, !pending.isEmpty {
            let last = TartLog.hide(String(decoding: pending, as: UTF8.self), secrets: secrets)
            try output.write(contentsOf: Data(last.utf8))
            pending.removeAll()
        }
    }
}
