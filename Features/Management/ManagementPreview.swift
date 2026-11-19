#if DEBUG
import SwiftUI
import TartCore

@MainActor enum ManagementPreview {
    static func render() throws {
        if CommandLine.arguments.contains("--check-command-wrap") { try CommandLayoutPreview.verify(); return }
        if CommandLine.arguments.contains("--align-management") { try AlignManagementPreview.render(); return }
        let now = Date.now
        let locale = Locale(identifier: "zh-Hans")
        let recent = ManagerView.lastUsed(now, now: now, locale: locale)
        for offset in [-59.9, 0, 3_600, 86_400] {
            assert(ManagerView.lastUsed(now.addingTimeInterval(offset), now: now, locale: locale) == recent)
        }
        for offset in [-60.0, -3_600, -86_400] {
            assert(ManagerView.lastUsed(now.addingTimeInterval(offset), now: now, locale: locale).contains("前"))
        }
        let directory = URL(filePath:"/tmp/tartkit-ui-preview/M2")
        try OverviewPreview.render(to: directory)
        let model = AppModel(profileFile: directory.appending(path:"profiles.json"))
        model.installation = TartInstallation(executable:URL(filePath:"/usr/bin/true"),version:"2.41.1")
        let vm = VM(name:"codeedge-sequoia",diskGB:50,sizeGB:29)
        model.machines = [vm]; model.selected = vm.name
        model.details[vm.name] = VMDetail(os:"darwin",cpu:4,memoryMB:8192,diskGB:50,sizeGB:29,diskFormat:"raw",display:"1440x900pt",macAddress:"86:44:0f:12:49:26",state:.stopped)
        for dark in [false,true] {
            let names = ["tartkit-test-one", "tartkit-test-two"]
            try DevelopmentPreview.saveNative(VMNameConfirmation(renaming: false, targets: names,
                input: .constant(names.joined(separator: "\n")), context: model.commandContext, cancel: {}, approve: {}),
                to: directory.appending(path: "delete-confirm-\(dark ? "dark" : "light").png"), dark: dark)
            try DevelopmentPreview.saveNative(ManagerView(model:model,offline:true).frame(width:900,height:570),
                to: directory.appending(path:"manager-\(dark ? "dark" : "light").png"), dark:dark)
        }
    }
}

@MainActor enum AlignManagementPreview {
    static func render() throws {
        let scratch = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let model = AppModel(profileFile: scratch.appending(path: "profiles.json"))
        let vm = VM(name: "codeedge-sequoia", diskGB: 50, sizeGB: 29, accessed: .now.addingTimeInterval(-3_600))
        let ubuntu = VM(name: "ubuntu-dev")
        let detail = VMDetail(os: "darwin", cpu: 4, memoryMB: 8192, diskGB: 50, sizeGB: 29.26,
                              diskFormat: "raw", display: "1440x900pt", macAddress: "86:44:0f:12:49:26", state: .stopped)
        let config = try JSONDecoder().decode(VMConfig.self, from: Data(#"{"cpuCountMin":2,"memorySizeMin":4294967296,"displayRefit":true}"#.utf8))
        model.installation = TartInstallation(executable: URL(filePath: "/usr/bin/true"), version: "2.41.1")
        model.machines = [vm, ubuntu]
        model.selected = vm.name
        model.details[vm.name] = detail
        model.details[ubuntu.name] = VMDetail(os: "linux", cpu: 4, memoryMB: 4096, diskGB: 20, sizeGB: 5.23,
            diskFormat: "raw", display: "1280x800px", macAddress: "02:00:00:00:00:01", state: .stopped)
        let logURL = scratch.appending(path: "ubuntu-dev.log")
        let sampleLog = "Waiting for IP address…\n192.168.64.3"
        try Data(sampleLog.utf8).write(to: logURL)
        var directory = Profile.Directory()
        directory.path = "/Volumes/Work/Projects"
        for dark in [false, true] {
            try AlignmentPreview.save(
                ManagerView(model: model, offline: true, previewConfig: config).frame(width: 900, height: 620),
                name: "manager", dark: dark)
            let draft = HardwareDraft(detail: detail, config: config, sshUser: "admin")
            let hardware = HardwareSettingsPage(model: model, vm: vm, draft: .constant(draft), editable: true)
                .padding(28).frame(width: 576).background(TartkitTheme.background)
            let confirmed = HardwareChangeConfirmation(replacesDisk: true, resetsSerial: true) {}
            let rename = VMNameConfirmation(renaming: true, targets: [ubuntu.name], input: .constant("ubuntu-work"),
                                            context: model.commandContext, cancel: {}, approve: {})
            let delete = VMNameConfirmation(renaming: false, targets: [ubuntu.name], input: .constant(ubuntu.name),
                                            context: model.commandContext, cancel: {}, approve: {})
            try AlignmentPreview.sheet([AnyView(hardware), AnyView(VStack(spacing: Space.sm) { rename; delete; confirmed })],
                                       name: "management-forms", dark: dark)
            let resolver = ResolverView(model: model, vm: vm, resolver: .constant("dhcp"), wait: .constant(0), address: .constant(nil))
            try AlignmentPreview.sheet([AnyView(resolver), AnyView(GuestCommandView(model: model, vm: vm))],
                                       name: "management-connections", dark: dark)
            let logs = LogView(url: logURL, initialText: sampleLog)
                .padding(Space.lg).frame(width: 490, height: 220).background(TartkitTheme.background)
            let shares = SharedDirectoryList(directories: [directory])
                .padding(Space.lg).frame(width: 410, height: 220).background(TartkitTheme.background)
            try AlignmentPreview.sheet([AnyView(logs), AnyView(shares)], name: "management-details", dark: dark)
        }
    }
}
#endif
