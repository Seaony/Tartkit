import Foundation
import Testing
@testable import TartCore

@Suite struct ProfileTests {
    var context: ValidationContext {
        ValidationContext(os: "darwin", hostMajor: 27, supportsNested: true, hasRosetta: true,
                          hasMachineIdentifier: true, canProvision: true,
                          macAddress: "52:54:00:12:ab:cd", runningMACs: [])
    }

    @Test func defaultLaunch() {
        let profile = Profile()
        #expect(profile.runArguments(vm: "test") == ["run", "test"])
        #expect(ProfileValidator.validate(profile, context: context).isEmpty)
    }

    @Test func conflictingVNC() {
        var profile = Profile()
        profile.display = .experimental
        profile.extraArguments = ["--vnc"]
        #expect(ProfileValidator.validate(profile, context: context) == [.conflictingVNC])
    }

    @Test(arguments: ["--net-bridged=en0", "--net-fd=3", "--net-softnet", "--net-softnet-control-fd=4",
                      "--net-softnet-allow=10.0.0.0/8", "--net-softnet-block=127.0.0.0/8", "--net-softnet-expose=22:22"])
    func exclusiveNetwork(_ extra: String) {
        var profile = Profile()
        profile.network.mode = .host
        profile.extraArguments = [extra]
        #expect(ProfileValidator.validate(profile, context: context) == [.conflictingNetwork])
    }

    @Test(arguments: [Profile.Display.vnc, .headless, .experimental])
    func systemKeys(_ display: Profile.Display) {
        var profile = Profile()
        profile.display = display
        profile.captureSystemKeys = true
        #expect(ProfileValidator.validate(profile, context: context) == [.systemKeysNeedWindow])
    }

    @Test func nestedNeedsHostSupport() {
        var profile = Profile()
        var host = context
        profile.nested = true
        host.hostMajor = 14
        #expect(ProfileValidator.validate(profile, context: host) == [.nestedUnsupported])
        host.hostMajor = 27
        host.supportsNested = false
        #expect(ProfileValidator.validate(profile, context: host) == [.nestedUnsupported])
    }

    @Test(arguments: ["--no-pointer", "--no-keyboard", "--no-trackpad"])
    func suspendNeedsInputs(_ flag: String) {
        var profile = Profile()
        profile.suspendable = true
        profile.extraArguments = [flag]
        #expect(ProfileValidator.validate(profile, context: context) == [.suspendNeedsInputs])
        var resume = context
        resume.resuming = true
        #expect(ProfileValidator.validate(profile, context: resume).isEmpty)
        #expect(!profile.runArguments(vm: "test", resuming: true).contains(flag))
    }

    @Test func linuxSuspensionAndTrackpad() {
        var profile = Profile()
        var linux = context
        linux.os = "linux"
        linux.hasMachineIdentifier = false
        profile.suspendable = true
        #expect(ProfileValidator.validate(profile, context: linux) == [.missingMachineIdentifier])
        profile.suspendable = false
        profile.devices.trackpad = false
        #expect(ProfileValidator.validate(profile, context: linux) == [.trackpadNeedsMac])
    }

    @Test func firstBootSetup() {
        var profile = Profile()
        profile.provisioning = .init()
        for key in ["host", "guest", "firstBoot"] {
            var input = context
            if key == "host" { input.hostMajor = 26 }
            if key == "guest" { input.os = "linux" }
            if key == "firstBoot" { input.canProvision = false }
            #expect(ProfileValidator.validate(profile, context: input) == [.provisioningUnsupported])
        }
        #expect(ProfileValidator.validate(profile, context: context, password: "two,parts") == [.provisioningSeparator])
    }

    @Test func rosettaNeedsLinuxAndRuntime() {
        var profile = Profile()
        profile.rosettaTag = "rosetta"
        #expect(ProfileValidator.validate(profile, context: context) == [.rosettaNeedsLinux])
        var linux = context
        linux.os = "linux"
        linux.hasRosetta = false
        #expect(ProfileValidator.validate(profile, context: linux) == [.rosettaMissing])
    }

    @Test func armInstaller() {
        var profile = Profile()
        var disk = Profile.Disk()
        disk.path = "/tmp/debian-amd64.iso"
        disk.readOnly = true
        profile.disks = [disk]
        #expect(ProfileValidator.validate(profile, context: context) == [.diskArchitecture])
        profile.disks = []
        profile.extraArguments = ["--disk=/tmp/debian-amd64.iso"]
        #expect(ProfileValidator.validate(profile, context: context) == [.diskArchitecture])
    }

    @Test func armInstallerInOtherDiskForms() {
        var profile = Profile()
        var disk = Profile.Disk()
        disk.path = "/tmp/debian-amd64.iso"
        disk.noSync = true
        profile.disks = [disk]
        #expect(ProfileValidator.validate(profile, context: context) == [.diskArchitecture])
        profile.disks = []
        profile.extraArguments = ["--disk", "/tmp/debian-amd64.iso:ro"]
        #expect(ProfileValidator.validate(profile, context: context) == [.diskArchitecture])
        profile.extraArguments = ["--disk", "/tmp/debian-arm64.iso"]
        #expect(ProfileValidator.validate(profile, context: context).isEmpty)
    }

    @Test func missingValuesAreReported() {
        var bridged = Profile()
        bridged.network.mode = .bridged
        #expect(ProfileValidator.validate(bridged, context: context) == [.bridgeInterface])
        var share = Profile()
        share.dirs = [Profile.Directory()]
        #expect(ProfileValidator.validate(share, context: context) == [.sharePath])
        var disk = Profile()
        disk.disks = [Profile.Disk()]
        #expect(ProfileValidator.validate(disk, context: context) == [.missingDisk])
        var serial = Profile()
        serial.serial.mode = .path
        #expect(ProfileValidator.validate(serial, context: context) == [.serialPath])
        var rosetta = Profile()
        rosetta.rosettaTag = ""
        var linux = context
        linux.os = "linux"
        #expect(ProfileValidator.validate(rosetta, context: linux) == [.rosettaTag])
    }

    @Test func sharesOnOneTagNeedDistinctNames() {
        var first = Profile.Directory()
        first.path = "/a"
        var second = Profile.Directory()
        second.path = "/b"
        var profile = Profile()
        profile.dirs = [first, second]
        #expect(ProfileValidator.validate(profile, context: context) == [.shareName])
        second.tag = "other"
        profile.dirs = [first, second]
        #expect(ProfileValidator.validate(profile, context: context).isEmpty)
        first.name = "same"
        second.name = "same"
        second.tag = ""
        profile.dirs = [first, second]
        #expect(ProfileValidator.validate(profile, context: context) == [.shareName])
        second.name = "other"
        profile.dirs = [first, second]
        #expect(ProfileValidator.validate(profile, context: context).isEmpty)
    }

    @Test func inlinePasswordBelongsInTheKeychain() {
        var profile = Profile()
        for extra in [["--provisioning-opts", "username=dev, password=plain"], ["--provisioning-opts=password=plain"]] {
            profile.extraArguments = extra
            #expect(ProfileValidator.validate(profile, context: context) == [.inlinePassword])
        }
        profile.extraArguments = ["--provisioning-opts", "username=dev"]
        #expect(ProfileValidator.validate(profile, context: context).isEmpty)
    }

    @Test func macInUse() {
        var collision = context
        collision.runningMACs = ["52:54:00:12:AB:CD"]
        #expect(ProfileValidator.validate(Profile(), context: collision) == [.duplicateMAC])
    }

    @Test func shareSyntax() {
        var profile = Profile()
        var dir = Profile.Directory()
        dir.path = "/src:copy"
        profile.dirs = [dir]
        #expect(ProfileValidator.validate(profile, context: context) == [.shareSeparator])
        dir.path = "/src"
        profile.dirs = [dir, dir]
        #expect(ProfileValidator.validate(profile, context: context) == [.shareName])
    }

    @Test func allGroupsBuildArguments() {
        var profile = Profile()
        profile.display = .vnc
        profile.recovery = true
        profile.suspendable = true
        profile.network.mode = .softnet
        profile.network.allow = ["192.168.0.0/16", "10.0.0.0/8"]
        profile.network.block = ["10.12.0.0/16"]
        profile.network.expose = ["3022:22"]
        var share = Profile.Directory()
        share.name = "Source"
        share.path = "/Users/test/My Files"
        share.readOnly = true
        share.tag = "workspace"
        profile.dirs = [share]
        profile.rosettaTag = "translation"
        var disk = Profile.Disk()
        disk.path = "nbd://localhost:10809/disk"
        disk.readOnly = true
        disk.noSync = true
        profile.disks = [disk]
        profile.rootDisk.sync = "fsync"
        profile.rootDisk.caching = "uncached"
        profile.devices.audio = false
        profile.devices.clipboard = false
        profile.devices.usbAccessories = false
        profile.devices.trackpad = false
        profile.devices.pointer = false
        profile.devices.keyboard = false
        profile.nested = true
        profile.serial.mode = .path
        profile.serial.path = "/dev/ttys005"
        var provisioning = Profile.Provisioning()
        provisioning.fullName = "Test User"
        provisioning.username = "test"
        provisioning.enablesRemoteLogin = true
        profile.provisioning = provisioning
        profile.extraArguments = ["--net-fd=3"]
        let expected = [
            "run", "my VM", "--vnc", "--recovery", "--suspendable", "--net-softnet",
            "--net-softnet-allow", "192.168.0.0/16,10.0.0.0/8", "--net-softnet-block", "10.12.0.0/16",
            "--net-softnet-expose", "3022:22", "--dir", "Source:/Users/test/My Files:ro,tag=workspace",
            "--rosetta", "translation", "--disk", "nbd://localhost:10809/disk:ro,sync=none",
            "--root-disk-opts", "sync=fsync,caching=uncached", "--no-audio", "--no-clipboard",
            "--no-usb-accessories", "--no-trackpad", "--no-pointer", "--no-keyboard", "--nested",
            "--serial-path", "/dev/ttys005", "--provisioning-opts",
            "fullName=Test User,username=test,password=sample,logsInAutomatically=false,enablesRemoteLogin=true", "--net-fd=3"
        ]
        #expect(profile.runArguments(vm: "my VM", password: "sample") == expected)
        #expect(!CommandPreview.render(expected).contains("password=sample"))
    }

    @Test func otherModes() {
        var profile = Profile()
        profile.serial.mode = .automatic
        profile.captureSystemKeys = true
        profile.network.mode = .bridged
        profile.network.interface = "Wi-Fi"
        #expect(profile.runArguments(vm: "test") == ["run", "test", "--capture-system-keys", "--net-bridged", "Wi-Fi", "--serial"])
    }

    @Test func quotedWordsRoundTrip() throws {
        let words = ["", "a b", "one'two", "$HOME", "line\nbreak", "file;false", "a=b", "--disk", "目录"]
        let shell = Process()
        let output = Pipe()
        shell.executableURL = URL(filePath: "/bin/sh")
        shell.arguments = ["-c", "printf '%s\\0' " + words.map(CommandPreview.quote).joined(separator: " ")]
        shell.standardOutput = output
        try shell.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        shell.waitUntilExit()
        #expect(shell.terminationStatus == 0)
        #expect(data == Data((words.joined(separator: "\0") + "\0").utf8))
    }
}
