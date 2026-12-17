import Foundation
import Testing
@testable import TartCore

@Suite struct VMTests {
    @Test func listAndDetails() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().appending(component: "Fixtures")
        let list = try VM.decodeList(Data(contentsOf: root.appending(component: "spike-list.json")))
        let machine = try #require(list.first(where: { $0.name == "tartkit-test-spike-empty" }))
        #expect(machine.source == "local" && machine.diskGB == 1 && machine.state == .stopped)
        let detail = try VMDetail.decode(Data(contentsOf: root.appending(component: "spike-get.json")))
        #expect(detail.cpu == 4 && detail.memoryMB == 4096 && detail.sizeGB == 0 && detail.os == "linux")
    }

    @Test func unavailableCapacity() throws {
        let raw = #"[{"Name":"cache","Source":"OCI","Disk":null,"Size":15,"State":"running","Running":true,"Accessed":"2026-11-18T14:50:17Z"}]"#
        let machine = try #require(VM.decodeList(Data(raw.utf8)).first)
        #expect(machine.diskGB == nil && machine.source == "oci" && machine.running)
    }

    @Test func configDefaultsAndLimits() throws {
        let bytes = #"{"memorySizeMin":4294967296,"cpuCountMin":2,"ecid":"identity"}"#
        let mac = try JSONDecoder().decode(VMConfig.self, from: Data(bytes.utf8))
        #expect(mac.minimumMemoryMB == 4096 && mac.minimumCPU == 2 && mac.displayRefit && mac.hasMachineIdentifier)
        let linux = #"{"os":"linux","memorySizeMin":2147483648,"cpuCountMin":1}"#
        let guest = try JSONDecoder().decode(VMConfig.self, from: Data(linux.utf8))
        #expect(!guest.displayRefit && !guest.hasMachineIdentifier)
    }

    @Test func configIsReadFromTheMachineDirectory() throws {
        let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: home) }
        let machine = home.appending(path: "vms").appending(component: "dev box")
        try FileManager.default.createDirectory(at: machine, withIntermediateDirectories: true)
        let json = #"{"cpuCountMin":2,"memorySizeMin":4294967296,"displayRefit":false,"machineIdentifier":"id"}"#
        try Data(json.utf8).write(to: machine.appending(component: "config.json"))
        let config = try VMConfig.read(home: home, vm: "dev box")
        #expect(config.minimumCPU == 2 && config.minimumMemoryMB == 4096 && !config.displayRefit && config.hasMachineIdentifier)
        #expect(throws: CocoaError.self) { try VMConfig.read(home: home, vm: "missing") }
    }

    @Test(arguments: ["", "abc", "inf", "nan"])
    func invalidDiskUsageIsRejected(_ size: String) {
        let json = #"{"OS":"darwin","CPU":4,"Memory":8192,"Size":"\#(size)","Disk":50,"DiskFormat":"raw","Display":"1440x900","MACAddress":"aa","State":"stopped"}"#
        #expect(throws: DecodingError.self) { try VMDetail.decode(Data(json.utf8)) }
    }
}
