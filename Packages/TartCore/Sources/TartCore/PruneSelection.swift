import Foundation

public enum PruneRule: String, CaseIterable, Sendable {
    case age, budget
    public var flag: String { self == .age ? "--older-than" : "--space-budget" }

    public struct Entry: Decodable, Sendable {
        let name: String
        let accessed: Date
        let bytes: Int
        let running: Bool

        public init(name: String, accessed: Date, bytes: Int, running: Bool) {
            self.name = name
            self.accessed = accessed
            self.bytes = bytes
            self.running = running
        }
    }

    public func select(_ entries: [Entry], value: Int, now: Date = .now) -> [String] {
        let stopped = entries.filter { !$0.running }
        if self == .age {
            let cutoff = now.addingTimeInterval(-TimeInterval(value) * 86400)
            return stopped.filter { $0.accessed <= cutoff }.map(\.name).sorted()
        }
        var remaining = value * 1024 * 1024 * 1024
        return stopped.sorted {
            $0.accessed == $1.accessed ? $0.name < $1.name : $0.accessed > $1.accessed
        }.compactMap {
            if $0.bytes > remaining { return $0.name }
            remaining -= $0.bytes
            return nil
        }
    }
}
