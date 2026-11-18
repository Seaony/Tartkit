public struct MenuBarStatus: Equatable, Sendable {
    public let runningCount: Int
    public var assetName: String { runningCount > 0 ? "MenuBarIcon" : "MenuBarIconSleeping" }

    public init(runningCount: Int) { self.runningCount = runningCount }

    public init(machines: [VM]) {
        runningCount = machines.count { $0.source == "local" && $0.running }
    }
}
