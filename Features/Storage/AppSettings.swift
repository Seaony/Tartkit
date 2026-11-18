import ServiceManagement
import SwiftUI

struct AppSettings: View {
    var model: AppModel
    @Binding var path: String
    var offline = false
    @AppStorage("stopTimeout") private var stopTimeout = 30
    @State private var page = "general"
    @State private var loginStatus = SMAppService.mainApp.status
    @State private var problem: String?

    var body: some View {
        VStack(spacing: Space.md) {
            Picker("设置",selection:$page) {
                Text("通用").tag("general")
                Text("存储").tag("storage")
                Text("仓库").tag("registry")
            }.pickerStyle(.segmented).labelsHidden().padding([.horizontal,.top],Space.margin)
            switch page {
            case "storage": StorageView(model:model)
            case "registry": RegistryView(model:model)
            default:
                Form {
                    TextField("tart 可执行文件",text:$path,prompt:Text("自动查找"))
                    if let version = model.installation?.version { Text(verbatim:"tart " + version).font(.caption) }
                    Stepper("停止超时（秒）  \(stopTimeout)",value:$stopTimeout,in:0...600)
                    Toggle("登录时启动", isOn: Binding(get: { [.enabled,.requiresApproval].contains(loginStatus) },set:{ on in
                        Task {
                            do {
                                if on { try SMAppService.mainApp.register() } else { try await SMAppService.mainApp.unregister() }
                            } catch { problem = error.localizedDescription }
                            loginStatus = SMAppService.mainApp.status
                        }
                    }))
                    if loginStatus == .requiresApproval {
                        Button("在系统设置中允许…") { SMAppService.openSystemSettingsLoginItems() }
                    }
                    if let problem { Text(verbatim:problem).foregroundStyle(TartkitTheme.error).textSelection(.enabled) }
                }.formStyle(.grouped)
            }
        }.frame(width:560,height:460)
        .background(TartkitTheme.background)
        .task(id:path) { if !offline { await model.locate(path) } }
    }
}
