import SwiftUI
import TartCore

@main
enum TartkitEntry {
    @MainActor static func main() {
        #if DEBUG
        // 长时间安装验收只运行命令，不注册菜单栏或响应界面的退出事件。
        if CommandLine.arguments.contains("--check-final") {
            Task { @MainActor in
                do {
                    try await FinalAcceptance.run()
                    exit(0)
                } catch {
                    FileHandle.standardError.write(Data(error.localizedDescription.utf8))
                    exit(1)
                }
            }
            dispatchMain()
        }
        #endif
        TartkitApp.main()
    }
}

struct TartkitApp: App {
    @NSApplicationDelegateAdaptor(Lifecycle.self) private var lifecycle
    @State private var model: AppModel
    @AppStorage("tartPath") private var tartPath = ""

    init() {
        let appModel = AppModel()
        _model = State(initialValue: appModel)
        #if DEBUG
        let commands = ["--render-m0", "--render-m1", "--render-m2", "--render-m3", "--render-m4",
                        "--render-m5", "--render-m6", "--render-align", "--render-menu-status", "--check-window", "--check-focus-settings", "--check-create-window", "--check-panel-open", "--check-m1"]
        if let command = CommandLine.arguments.first(where: commands.contains) {
            Task { @MainActor in
                do {
                    switch command {
                    case "--render-align":
                        try AlignPanelPreview.render()
                        try AlignManagementPreview.render()
                        try AlignProfilePreview.render()
                        try AlignTransferPreview.render()
                        try AlignStoragePreview.render()
                    case "--render-menu-status": try MenuBarStatusPreview.write()
                    case "--check-panel-open": try await PanelOpenWindowCheck.run()
                    case "--check-create-window": try await CreateWindowCheck.run()
                    case "--check-focus-settings": try await FocusSettingsCheck.run()
                    case "--check-window":
                        let fixture = URL(filePath: "/tmp/tartkit-ui-preview/M7/fixture-profiles.json")
                        try await WindowCheck.run(model: AppModel(profileFile: fixture))
                    case "--check-m1": try await RunAcceptance.run()
                    case "--render-m6":
                        try SnapshotsView.renderPreview(to: URL(filePath: "/tmp/tartkit-ui-preview/M6"))
                    case "--render-m5":
                        let fixture = URL(filePath: "/tmp/tartkit-ui-preview/M5/profiles.json")
                        try StoragePreviews.render(model: AppModel(profileFile: fixture))
                    case "--render-m4": try DevelopmentPreview.renderM4()
                    case "--render-m3": try ProfilePreview.render()
                    case "--render-m2": try ManagementPreview.render()
                    case "--render-m1": try DevelopmentPreview.renderM1()
                    default: try await DevelopmentPreview.renderM0()
                    }
                    exit(0)
                } catch {
                    FileHandle.standardError.write(Data(error.localizedDescription.utf8))
                    exit(1)
                }
            }
            return
        }
        #endif
        Task { @MainActor in await appModel.monitorMenuStatus() }
    }

    var body: some Scene {
        MenuBarExtra {
            PanelView(model: model, closesOnOpen: true)
                .task(id: tartPath) { await model.locate(tartPath); await model.refresh() }
        } label: {
            LiveMenuBarStatusIcon(model: model).onAppear { lifecycle.model = model }
        }
        .menuBarExtraStyle(.window)
        Window("虚拟机管理", id: "manager") {
            ManagerView(model: model)
        }
        .defaultLaunchBehavior(.suppressed)
        .commands { VMCommands(model:model) }
        Window("编辑启动配置", id:"profile") {
            ProfileEditor(model:model)
        }.defaultLaunchBehavior(.suppressed)
        Window("虚拟机操作",id:"transfer") {
            TransferView(model:model)
                .id(model.runLogDirectory)
                .onAppear { lifecycle.model = model }
                .task { if model.installation == nil { await model.locate(tartPath); await model.refresh() } }
        }.defaultLaunchBehavior(.suppressed)
        .windowResizability(.contentSize)
        Settings {
            #if DEBUG
            if CommandLine.arguments.contains("--check-focus-settings") {
                AppSettings(model: FocusSettingsCheck.model, path: .constant(""), offline: true)
                    .defaultAppStorage(FocusSettingsCheck.defaults)
                    .environment(\.locale, Locale(identifier: "zh-Hans"))
            } else { AppSettings(model: model, path: $tartPath) }
            #else
            AppSettings(model: model, path: $tartPath)
            #endif
        }
    }
}
