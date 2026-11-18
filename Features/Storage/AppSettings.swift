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
        VStack(spacing: 0) {
            WindowHeading(icon: .gear, title: "设置", subtitle: String(localized: "管理启动、存储位置和镜像仓库。"))
            Picker("设置", selection: $page) {
                Text("通用").tag("general")
                Text("存储").tag("storage")
                Text("仓库").tag("registry")
            }.pickerStyle(.segmented).labelsHidden().padding(.horizontal, Space.margin).padding(.top, Space.lg)
            switch page {
            case "storage": StorageView(model: model, embeddedInSettings: true)
            case "registry": RegistryView(model: model, embeddedInSettings: true)
            default:
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.xl) {
                        TartkitFormSection(title: "tart") {
                            TartkitFormRow("tart 可执行文件") {
                                TextField("tart 可执行文件", text: $path, prompt: Text("自动查找"))
                                    .labelsHidden().tartkitField()
                            }
                            if let version = model.installation?.version {
                                TartkitSideRow("版本") { Text(verbatim: version).monospacedDigit() }
                            }
                        }
                        TartkitFormSection(title: "通用") {
                            TartkitSideRow("停止超时") {
                                HStack(spacing: Space.sm) {
                                    Text(Duration.seconds(stopTimeout), format: .units(allowed: [.seconds], width: .abbreviated)).monospacedDigit()
                                    Stepper("停止超时", value: $stopTimeout, in: 0...600).labelsHidden()
                                }
                            }
                            Toggle("登录时启动", isOn: Binding(get: { [.enabled, .requiresApproval].contains(loginStatus) }, set: { on in
                                Task {
                                    do {
                                        if on { try SMAppService.mainApp.register() } else { try await SMAppService.mainApp.unregister() }
                                    } catch { problem = error.localizedDescription }
                                    loginStatus = SMAppService.mainApp.status
                                }
                            })).toggleStyle(TartkitFormSwitchStyle())
                            if loginStatus == .requiresApproval {
                                Button("在系统设置中允许…") { SMAppService.openSystemSettingsLoginItems() }
                            }
                            if let problem { Text(verbatim: problem).foregroundStyle(TartkitTheme.error).textSelection(.enabled) }
                        }
                    }.padding(Space.margin)
                }
            }
        }.frame(width: 560, height: page == "general" ? 438 : 510)
        .foregroundStyle(TartkitTheme.primaryText)
        .background(TartkitTheme.background)
        .buttonStyle(FlatButtonStyle())
        .task(id:path) { if !offline { await model.locate(path) } }
    }
}
