public struct CreatePickerSelection {
    public enum Direction { case left, right, up, down }
    public enum Input {
        case click(CreateSource), doubleClick(CreateSource), move(Direction), confirm
    }

    public struct Result: Equatable {
        public let selected: CreateSource?
        public let advance: Bool
    }

    // nil 代表画面中仍占一格、但宿主机不能安装的来源。
    private let rows: [[CreateSource?]]

    public init(rows: [[CreateSource?]]) { self.rows = rows }

    public func canAdvance(_ selection: CreateSource?) -> Bool {
        guard let selection else { return false }
        return rows.contains { $0.contains(selection) }
    }

    public func apply(_ input: Input, to selection: CreateSource?) -> Result {
        let current = canAdvance(selection) ? selection : nil
        switch input {
        case .click(let source):
            return Result(selected: canAdvance(source) ? source : current, advance: false)
        case .doubleClick(let source):
            let valid = canAdvance(source)
            return Result(selected: valid ? source : current, advance: valid)
        case .confirm:
            return Result(selected: current, advance: current != nil)
        case .move(let direction):
            return Result(selected: move(from: current, direction: direction), advance: false)
        }
    }

    private func move(from current: CreateSource?, direction: Direction) -> CreateSource? {
        guard let current, let row = rows.firstIndex(where: { $0.contains(current) }),
              let column = rows[row].firstIndex(of: current) else {
            return rows.lazy.flatMap { $0 }.compactMap { $0 }.first
        }
        if direction == .left || direction == .right {
            let offset = direction == .left ? -1 : 1
            var next = column + offset
            while rows[row].indices.contains(next) {
                if let source = rows[row][next] { return source }
                next += offset
            }
        } else {
            let offset = direction == .up ? -1 : 1
            var next = row + offset
            while rows.indices.contains(next) {
                let candidates = rows[next].indices.filter { rows[next][$0] != nil }
                if let nearest = candidates.min(by: { abs($0 - column) < abs($1 - column) }) {
                    return rows[next][nearest]
                }
                next += offset
            }
        }
        return current
    }
}
