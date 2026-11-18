import Foundation

/// tart 会用 ANSI 光标指令覆盖上一行百分比，管道一次也可能只送来半行。
public struct JobProgress: Sendable {
    public private(set) var stage = ""
    public private(set) var fraction: Double?
    private var pending = Data()

    public init() {}

    public mutating func append(_ bytes: Data) {
        pending.append(bytes)
        while let end = pending.firstIndex(where: { $0 == 10 || $0 == 13 }) {
            accept(pending[..<end])
            pending.removeSubrange(...end)
        }
    }

    public mutating func finish() {
        accept(pending)
        pending.removeAll()
    }

    private mutating func accept(_ bytes: Data) {
        let line = String(decoding: bytes, as: UTF8.self)
            .replacingOccurrences(of: #"\x1B\[[0-9;]*[A-Za-z]"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        guard !line.isEmpty else { return }
        if line.last == "%", let percent = Double(line.dropLast()), (0...100).contains(percent) {
            fraction = percent / 100
        } else {
            stage = line
            fraction = nil
        }
    }
}
