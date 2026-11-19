import SwiftUI
import TartCore

private enum DevelopmentCommand: String {
    case m0 = "--render-m0", m1 = "--render-m1", m2 = "--render-m2", m3 = "--render-m3"
    case m4 = "--render-m4", m5 = "--render-m5", m6 = "--render-m6"
    case align = "--render-align", menuStatus = "--render-menu-status", productShot = "--render-product-shot"
    case window = "--check-window", settings = "--check-focus-settings", createWindow = "--check-create-window"
    case panelOpen = "--check-panel-open", runVM = "--check-m1", final = "--check-final"

    static let current: Self? = {
        let arguments = CommandLine.arguments.dropFirst()
        if let command = arguments.lazy.compactMap(Self.init(rawValue:)).first { return command }
        let standaloneModifiers: Set<String> = [
            "--launch-and-exit", "--mac-profile-check", "--external-stop", "--revised-screens",
            "--confirmations-only", "--create-test-disk", "--provision-test-disk", "--forget-test-disk", "--install-recovered-ipsw"
        ]
        if let option = arguments.first(where: {
            $0.hasPrefix("--check-") || $0.hasPrefix("--render-") || $0.hasPrefix("--align-") || standaloneModifiers.contains($0)
        }) {
            invalid("Missing a supported check or render command for \(option).")
        }
        return nil
    }()

    static func invalid(_ message: String) -> Never {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(64)
    }
}

@main
enum TartkitEntry {
    @MainActor static func main() {
        #if DEBUG
        // 长时间安装验收只运行命令，不注册菜单栏或响应界面的退出事件。
        if DevelopmentCommand.current == .final {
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
        #else
        if DevelopmentCommand.current != nil { DevelopmentCommand.invalid("Check and render commands require a Debug build.") }
        #endif
        TartkitApp.main()
    }
}

struct TartkitApp: App {
    @NSApplicationDelegateAdaptor(Lifecycle.self) private var lifecycle
    @State private var model: AppModel
    @AppStorage("tartPath") private var tartPath = ""

    init() {
        let appModel = AppModel(offlineUpdates: DevelopmentCommand.current != nil)
        _model = State(initialValue: appModel)
        #if DEBUG
        if let command = DevelopmentCommand.current {
            Task { @MainActor in
                do {
                    switch command {
                    case .align:
                        try AlignPanelPreview.render()
                        try AlignManagementPreview.render()
                        try AlignProfilePreview.render()
                        try AlignTransferPreview.render()
                        try AlignStoragePreview.render()
                    case .menuStatus: try MenuBarStatusPreview.write()
                    case .productShot: try ProductShot.render()
                    case .panelOpen: try await PanelOpenWindowCheck.run()
                    case .createWindow: try await CreateWindowCheck.run()
                    case .settings: try await FocusSettingsCheck.run()
                    case .window:
                        let destination = ProcessInfo.processInfo.environment["TARTKIT_CHECK_OUTPUT"] ?? "/tmp/tartkit-ui-preview/M7"
                        let fixture = URL(filePath: destination).appending(path: "fixture-profiles.json")
                        try await WindowCheck.run(model: AppModel(profileFile: fixture))
                    case .runVM: try await RunAcceptance.run()
                    case .m6:
                        try SnapshotsView.renderPreview(to: URL(filePath: "/tmp/tartkit-ui-preview/M6"))
                    case .m5:
                        let fixture = URL(filePath: "/tmp/tartkit-ui-preview/M5/profiles.json")
                        try StoragePreviews.render(model: AppModel(profileFile: fixture))
                    case .m4: try DevelopmentPreview.renderM4()
                    case .m3: try ProfilePreview.render()
                    case .m2: try ManagementPreview.render()
                    case .m1: try DevelopmentPreview.renderM1()
                    case .m0: try await DevelopmentPreview.renderM0()
                    case .final: try await FinalAcceptance.run()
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
        MenuBarExtra(isInserted: .constant(DevelopmentCommand.current == nil)) {
            PanelView(model: model, closesOnOpen: true)
                .task(id: tartPath) { await model.locate(tartPath); await model.refresh() }
        } label: {
            LiveMenuBarStatusIcon(model: model).onAppear {
                lifecycle.model = model
                // 等 App 启动完成再应用外观；在入口里提前访问 NSApplication 会让菜单栏面板打不开
                AppAppearance.applySaved()
                _ = AppLanguage.atLaunch
                model.updates.start()
            }
        }
        .menuBarExtraStyle(.window)
        Window("虚拟机管理", id: "manager") {
            ManagerView(model: model)
        }
        .defaultLaunchBehavior(.suppressed)
        .commands { VMCommands(model:model) }
        Window("虚拟机设置", id:"profile") {
            ProfileEditor(model:model)
                .containerBackground(TartkitTheme.background, for: .window)
                .toolbar(removing: .title)
        }.defaultLaunchBehavior(.suppressed)
        .windowResizability(.contentSize)
        Window("虚拟机操作",id:"transfer") {
            Group {
                #if DEBUG
                if DevelopmentCommand.current == .createWindow {
                    CreateWindowCheck.Content()
                } else { transferContent }
                #else
                transferContent
                #endif
            }
            .containerBackground(TartkitTheme.background, for: .window)
            .toolbar(removing: .title)
        }.defaultLaunchBehavior(.suppressed)
        .defaultSize(width: 576, height: 600)
        .windowResizability(.contentSize)
        Settings {
            #if DEBUG
            if DevelopmentCommand.current == .settings {
                AppSettings(model: FocusSettingsCheck.model, path: .constant(""), offline: true,
                            previewLanguage: FocusSettingsCheck.onlyGeneral ? (AppLanguage.atLaunch == .english ? .chinese : .english) : nil)
                    .defaultAppStorage(FocusSettingsCheck.defaults)
                    .environment(\.locale, Locale(identifier: "zh-Hans"))
            } else { AppSettings(model: model, path: $tartPath) }
            #else
            AppSettings(model: model, path: $tartPath)
            #endif
        }
    }

    private var transferContent: some View {
        TransferView(model: model)
            .navigationTitle((TransferKind(rawValue: model.transfer) ?? .create).title)
            .id(model.runLogDirectory)
            .onAppear { lifecycle.model = model }
            .task {
                if model.installation == nil { await model.locate(tartPath); await model.refresh() }
            }
    }
}
