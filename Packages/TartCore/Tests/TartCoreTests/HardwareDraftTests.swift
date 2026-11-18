import Foundation
import Testing
@testable import TartCore

@Suite struct HardwareDraftTests {
    private func draft(os: String = "darwin", display: String = "1440x900pt") throws -> HardwareDraft {
        let detail = VMDetail(os: os, cpu: 4, memoryMB: 8192, diskGB: 50, sizeGB: 29, diskFormat: "raw",
                              display: display, macAddress: "86:44:0f:12:49:26", state: .stopped)
        let json = #"{"cpuCountMin":2,"memorySizeMin":4294967296,"displayRefit":true}"#
        let config = try JSONDecoder().decode(VMConfig.self, from: Data(json.utf8))
        return HardwareDraft(detail: detail, config: config, sshUser: "admin")
    }

    @Test func unchangedHardwareDoesNotSendAnOption() throws {
        for (os, display, expectedUnit) in [("linux", "1024x768", "px"), ("darwin", "1440×900", "pt"),
                                           ("darwin", "1280x800px", "px")] {
            var form = try draft(os: os, display: display)
            #expect(form.unit == expectedUnit)
            #expect(form.validation == nil)
            form.sshUser = "another user"
            #expect(form.arguments(name: "two words") == ["set", "two words"])
        }
    }

    @Test func changedValuesMakeASingleArgumentList() throws {
        var form = try draft()
        form.cpu = 5
        form.memoryGB = (5.5).formatted(.number)
        form.display = "1280x800"
        form.unit = "px"
        form.refit = false
        form.mac = "02:12:34:56:78:ab"
        form.randomSerial = true
        form.replacement = URL(filePath: "/tmp/disk image.img")
        form.diskGB = "52"
        #expect(form.validation == nil)
        let expected = ["set", "two words", "--cpu", "5", "--memory", "5632", "--display", "1280x800px",
                        "--no-display-refit", "--mac", "02:12:34:56:78:ab", "--random-serial", "--disk",
                        "/tmp/disk image.img", "--disk-size", "52"]
        #expect(form.arguments(name: "two words") == expected)
    }

    @Test func memorySizeMustBeFullyParsedAndMeetMinimum() throws {
        var form = try draft()
        for invalid in ["3", "5 GB", "5foo", "10.2.3", "nan", "-4", ""] {
            form.memoryGB = invalid
            #expect(form.validationIssue?.field == .memory && form.validation == form.validationIssue?.message)
        }
        form.memoryGB = "4"
        #expect(form.validation == nil)
        #expect(form.memoryMB == 4096)
    }

    @Test func invalidDiskResolutionMACAndUserAreBlocked() throws {
        let initial = try draft()
        var form = initial
        form.diskGB = "49"
        #expect(form.validationIssue?.field == .disk && form.validation == form.validationIssue?.message)
        form = initial
        form.display = "0x800"
        #expect(form.validationIssue?.field == .resolution && form.validation == form.validationIssue?.message)
        form = initial
        form.sshUser = " "
        #expect(form.validationIssue?.field == .sshUser && form.validation == form.validationIssue?.message)
        form = initial
        form.mac = "abc"
        #expect(form.validationIssue?.field == .mac && form.validation == form.validationIssue?.message)
        form.randomMAC = true
        #expect(form.validation == nil)
        #expect(form.arguments(name: "vm") == ["set", "vm", "--random-mac"])
    }
}
