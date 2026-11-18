#if DEBUG
import SwiftUI
import TartCore

@MainActor enum ManagementPreview {
    static func render() throws {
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
#endif
