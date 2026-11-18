import SwiftUI
import TartCore

@main
struct TartkitApp: App {
    @NSApplicationDelegateAdaptor(Lifecycle.self) private var lifecycle
    @State private var model = AppModel()
    @AppStorage("tartPath") private var tartPath = ""

    init() {
        #if DEBUG
        if CommandLine.arguments.contains(where: { ["--render-m0", "--render-m1", "--render-m2", "--render-m3", "--render-m4", "--render-m5", "--render-m6", "--check-m1"].contains($0) }) {
            Task { @MainActor in
                do {
                    if CommandLine.arguments.contains("--check-m1") { try await RunAcceptance.run() }
                    else if CommandLine.arguments.contains("--render-m6") { try SnapshotsView.renderPreview(to:URL(filePath:"/tmp/tartkit-ui-preview/M6")) }
                    else if CommandLine.arguments.contains("--render-m5") { try StoragePreviews.render(model:AppModel(profileFile:URL(filePath:"/tmp/tartkit-ui-preview/M5/profiles.json"))) }
                    else if CommandLine.arguments.contains("--render-m4") { try DevelopmentPreview.renderM4() }
                    else if CommandLine.arguments.contains("--render-m3") { try ProfilePreview.render() }
                    else if CommandLine.arguments.contains("--render-m2") { try ManagementPreview.render() }
                    else if CommandLine.arguments.contains("--render-m1") { try DevelopmentPreview.renderM1() }
                    else { try await DevelopmentPreview.renderM0() }
                    exit(0)
                }
                catch { FileHandle.standardError.write(Data(error.localizedDescription.utf8)); exit(1) }
            }
        }
        #endif
    }

    var body: some Scene {
        MenuBarExtra {
            PanelView(model: model)
                .task(id: tartPath) { await model.locate(tartPath); await model.refresh() }
        } label: {
            Image("MenuBarIcon").accessibilityLabel("Tartkit").onAppear { lifecycle.model = model }
        }
        .menuBarExtraStyle(.window)
        Window("虚拟机管理", id: "manager") {
            ManagerView(model: model)
        }
        .defaultLaunchBehavior(.suppressed)
        .keyboardShortcut("o")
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
            AppSettings(model:model,path:$tartPath)
        }
    }
}
