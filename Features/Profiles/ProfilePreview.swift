#if DEBUG
import SwiftUI
import TartCore

@MainActor
enum ProfilePreview {
    static func render() throws {
        let directory = URL(filePath: "/tmp/tartkit-ui-preview/M3")
        let scratch = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let model = AppModel(profileFile: scratch.appending(path: "profiles.json"))
        let vm = VM(name: "codeedge-sequoia")
        let context = ValidationContext(os: "darwin", hostMajor: 27, supportsNested: true, hasRosetta: true,
                                       hasMachineIdentifier: true, canProvision: true, macAddress: "86:44:0f:12:49:26",
                                       runningMACs: [])
        model.machines = [vm]
        try model.store?.reconcile(names: [vm.name], macAddresses: [vm.name: context.macAddress])
        var recovery = Profile()
        recovery.name = "恢复模式"
        recovery.recovery = true
        try model.store?.save(recovery, for: vm.name)
        let profile = model.profile(for: vm.name)
        model.editProfile(vm.name, profile: profile, temporary: false)

        func save(_ name: String, _ view: some View) throws {
            for dark in [false, true] {
                try DevelopmentPreview.saveNative(view.foregroundStyle(TartkitTheme.primaryText)
                    .background(TartkitTheme.background),
                    to: directory.appending(path: "\(name)-\(dark ? "dark" : "light").png"), dark: dark)
            }
        }

        try save("editor", ProfileEditor(model: model, previewProfile: profile, previewContext: context)
            .frame(width: 640, height: 500))
        var conflict = profile
        conflict.display = .vnc
        conflict.extraArguments = ["--vnc-experimental"]
        try save("conflict", ProfileEditor(model: model, previewProfile: conflict, previewContext: context)
            .frame(width: 640, height: 500))
        try save("profiles", ProfilesView(model: model, vm: vm).padding(Space.margin).frame(width: 560))
        for tab in ["display", "boot", "network", "sharing", "disks", "devices", "advanced"] {
            var fixture = profile
            var host = context
            switch tab {
            case "display": fixture.display = .vnc
            case "boot": fixture.suspendable = true
            case "network":
                fixture.network.mode = .softnet
                fixture.network.allow = ["192.168.1.0/24"]
                fixture.network.block = ["192.168.1.128/25"]
                fixture.network.expose = ["2222:22"]
            case "sharing":
                host.os = "linux"
                host.hasRosetta = false
                var dir = Profile.Directory()
                dir.name = "Sources"
                dir.path = "/Projects/Sources"
                dir.tag = "workspace"
                dir.readOnly = true
                fixture.dirs = [dir]
            case "disks":
                var disk = Profile.Disk()
                disk.kind = .device
                disk.path = "/dev/diskX"
                disk.readOnly = true
                fixture.disks = [disk]
                fixture.rootDisk.sync = "none"
            case "devices":
                fixture.devices.clipboard = false
            case "advanced":
                var setup = Profile.Provisioning()
                setup.fullName = "测试用户"
                setup.username = "test"
                setup.enablesRemoteLogin = true
                fixture.provisioning = setup
                fixture.serial.mode = .automatic
            default: break
            }

            if ["display", "boot", "network"].contains(tab) {
                try save(tab, BasicProfileTab(tab: tab, profile: .constant(fixture), interfaces: ["en0"],
                                              hasSoftnet: false, resuming: tab == "boot")
                    .padding(Space.margin).frame(width: 600).fixedSize(horizontal: false, vertical: true))
            } else {
                try save(tab, AdvancedProfileTab(tab: tab, profile: .constant(fixture),
                                                 password: .constant(""), context: host)
                    .frame(width: 600).fixedSize(horizontal: false, vertical: true))
            }
        }
    }
}
#endif
