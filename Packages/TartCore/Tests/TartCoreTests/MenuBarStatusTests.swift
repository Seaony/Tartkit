import Testing
@testable import TartCore

struct MenuBarStatusTests {
    @Test func sleepingWhenNoLocalVMIsRunning() {
        #expect(MenuBarStatus(machines: []).assetName == "MenuBarIconSleeping")
        let stopped = [VM(name: "off"), VM(name: "asleep", state: .suspended)]
        #expect(MenuBarStatus(machines: stopped) == MenuBarStatus(runningCount: 0))
        #expect(MenuBarStatus(machines: [VM(name: "asleep", state: .suspended)]).assetName == "MenuBarIconSleeping")
    }

    @Test func awakeCountsOnlyRunningLocalVMs() {
        let one = VM(name: "active", state: .running)
        #expect(MenuBarStatus(machines: [one]).assetName == "MenuBarIcon")
        let rows = [one, VM(name: "second", state: .running), VM(name: "cache", source: "oci", state: .running)]
        #expect(MenuBarStatus(machines: rows).runningCount == 2)
    }
}
