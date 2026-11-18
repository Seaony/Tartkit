#if DEBUG
import SwiftUI
import TartCore

@MainActor enum ManagementPreview {
    static func render() throws {
        let directory = URL(filePath:"/tmp/tartkit-ui-preview/M2")
        try OverviewPreview.render(to: directory)
        let model = AppModel(profileFile: directory.appending(path:"profiles.json"))
        model.installation = TartInstallation(executable:URL(filePath:"/usr/bin/true"),version:"2.41.1")
        let vm = VM(name:"codeedge-sequoia",diskGB:50,sizeGB:29)
        model.machines = [vm]; model.selected = vm.name
        model.details[vm.name] = VMDetail(os:"darwin",cpu:4,memoryMB:8192,diskGB:50,sizeGB:29,diskFormat:"raw",display:"1440x900pt",macAddress:"86:44:0f:12:49:26",state:.stopped)
        for dark in [false,true] {
            try DevelopmentPreview.saveNative(ManagerView(model:model,offline:true).frame(width:900,height:570),
                to: directory.appending(path:"manager-\(dark ? "dark" : "light").png"), dark:dark)
        }
    }
}
#endif
