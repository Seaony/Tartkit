import SwiftUI
import TartCore

@main
struct TartkitApp: App {
    @State private var model = AppModel()
    @AppStorage("tartPath") private var tartPath = ""

    init() {
        #if DEBUG
        if CommandLine.arguments.contains("--render-m0") {
            Task { @MainActor in
                do { try await DevelopmentPreview.renderM0(); exit(0) }
                catch { FileHandle.standardError.write(Data(error.localizedDescription.utf8)); exit(1) }
            }
        }
        #endif
    }

    var body: some Scene {
        MenuBarExtra {
            PanelView(model: model)
                .task(id: tartPath) { await model.locate(tartPath) }
        } label: {
            Image("MenuBarIcon").accessibilityLabel("Tartkit")
        }
        .menuBarExtraStyle(.window)
        Settings {
            SettingsContent(path: $tartPath)
        }
    }
}
