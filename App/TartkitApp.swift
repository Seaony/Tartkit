import SwiftUI
import TartCore

@main
struct TartkitApp: App {
    @State private var model = AppModel()
    @AppStorage("tartPath") private var tartPath = ""

    init() {
        #if DEBUG
        if CommandLine.arguments.contains(where: { ["--render-m0", "--render-m1", "--check-m1"].contains($0) }) {
            Task { @MainActor in
                do {
                    if CommandLine.arguments.contains("--check-m1") { try await RunAcceptance.run() }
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
            Image("MenuBarIcon").accessibilityLabel("Tartkit")
        }
        .menuBarExtraStyle(.window)
        Window("虚拟机管理", id: "manager") {
            VStack(alignment: .leading, spacing: Space.md) {
                Text("虚拟机").font(.headline)
                if model.machines.isEmpty { Text("没有虚拟机") }
                ForEach(model.machines) { vm in Text(verbatim: vm.name) }
            }.padding(Space.margin).frame(minWidth: 380, minHeight: 180)
        }
        .defaultLaunchBehavior(.suppressed)
        .keyboardShortcut("o")
        Settings {
            SettingsContent(path: $tartPath)
        }
    }
}
