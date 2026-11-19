import AppKit
import ServiceManagement
import SwiftUI
import TartCore

struct AppSettings: View {
    var model: AppModel
    @Binding var path: String
    var offline = false
    @AppStorage("settings.selectedTab") private var selectedTab = "general"
    @AppStorage("stopTimeout") private var stopTimeout = 30
    @AppStorage("tartHome") private var location = ""
    @AppStorage(AppAppearance.storageKey) private var appearance = AppAppearance.system
    @State private var loginStatus = SMAppService.mainApp.status
    @State private var loginError: String?
    @State private var language: AppLanguage
    @State private var reopening = false
    @State private var reopenError: String?
    @State private var logError: String?

    init(model: AppModel, path: Binding<String>, offline: Bool = false, previewLanguage: AppLanguage? = nil) {
        self.model = model
        self._path = path
        self.offline = offline
        _language = State(initialValue: previewLanguage ?? AppLanguage.saved)
    }

    var body: some View {
        TabView(selection: $selectedTab) {
            generalPage.tabItem { Label("通用", image: SolarIconName.gear.rawValue) }.tag("general")
            storagePage.tabItem { Label("存储", image: SolarIconName.storage.rawValue) }.tag("storage")
            aboutPage.tabItem { Label("关于", image: SolarIconName.infoCircle.rawValue) }.tag("about")
        }
        .frame(width: 560)
        .background(SettingsWindowSetup())
        .fixedSize(horizontal: false, vertical: true)
        .background(TartkitTheme.background)
        .buttonStyle(FlatButtonStyle())
        .toggleStyle(.switch)
        .controlSize(.small)
        .task(id: selectedTab) {
            if selectedTab == "general", !offline { loginStatus = SMAppService.mainApp.status }
        }
        .task(id: path) { if !offline { await model.locate(path) } }
        .alert("无法显示日志", isPresented: Binding(
            get: { logError != nil }, set: { if !$0 { logError = nil } }
        )) {
            Button("重试", action: showLogs)
            Button("取消", role: .cancel) {}
        } message: {
            Text(verbatim: logError ?? "")
        }
    }

    private var generalPage: some View {
        SettingsForm {
            TartkitFormSection {
                Toggle("开机自动启动", isOn: Binding(
                    get: { [.enabled, .requiresApproval].contains(loginStatus) },
                    set: setStartsAtLogin
                ))
                if let loginError {
                    Label {
                        Text(verbatim: loginError)
                    } icon: {
                        SolarIcon(.warning, size: 12)
                    }
                    .font(.caption).foregroundStyle(TartkitTheme.error)
                }
                if loginError != nil || loginStatus == .requiresApproval {
                    Button("打开登录项设置") {
                        if !offline { SMAppService.openSystemSettingsLoginItems() }
                    }
                    .help("在系统设置中允许 Tartkit 开机自动启动")
                }
                LabeledContent("停止超时") {
                    HStack(spacing: Space.sm) {
                        Text(Duration.seconds(stopTimeout), format: .units(allowed: [.seconds], width: .abbreviated))
                            .monospacedDigit()
                        Stepper("停止超时", value: $stopTimeout, in: 0...600).labelsHidden()
                    }
                }
            }
            appearanceSection
            UpdateSettingsSection(updater: model.updates)
            TartkitFormSection(title: "tart") {
                LabeledContent("tart 可执行文件") {
                    TextField("tart 可执行文件", text: $path, prompt: Text("自动查找"))
                        .labelsHidden().tartkitField()
                }
                if let version = model.installation?.version {
                    LabeledContent("版本") { Text(verbatim: version).monospacedDigit() }
                }
            }
        }
    }

    private var appearanceSection: some View {
        TartkitFormSection(title: "外观与语言") {
            TartkitSideRow {
                ChoiceButtons(options: AppAppearance.allCases, selection: $appearance,
                              title: { $0.title }, icon: { $0.icon }, iconOnly: true)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("外观")
            } label: {
                Text("外观").accessibilityHidden(true)
            }
            .onChange(of: appearance) { _, value in value.apply() }

            TartkitSideRow {
                Picker("语言", selection: $language) {
                    ForEach(AppLanguage.allCases) { Text(verbatim: $0.title).tag($0) }
                }
                .menuPicker()
            } label: {
                Text("语言").accessibilityHidden(true)
            }
            .onChange(of: language) { _, value in
                reopenError = nil
                if !offline { value.save() }
            }
        } footer: {
            if language != AppLanguage.atLaunch {
                VStack(alignment: .leading, spacing: Space.xs) {
                    HStack(spacing: Space.sm) {
                        Text("重新打开 Tartkit 后生效")
                        Button("立即重新打开", action: reopen)
                            .disabled(offline || reopening)
                    }
                    if let reopenError {
                        Text(verbatim: reopenError).foregroundStyle(TartkitTheme.error)
                    }
                }
            }
        }
    }

    private func reopen() {
        do {
            reopening = true
            reopenError = nil
            try AppLanguage.relaunch()
        } catch {
            reopening = false
            reopenError = error.localizedDescription
        }
    }

    private var storagePage: some View {
        SettingsForm {
            StorageSettingsSections(model: model)
        }
        .onChange(of: location) { _, _ in
            guard !offline else { return }
            model.synchronizeHome()
            Task { await model.refresh() }
        }
    }

    private var aboutPage: some View {
        VStack(spacing: Space.lg) {
            TartkitAppIcon(size: 96)
            VStack(spacing: Space.xs) {
                Text(verbatim: "Tartkit").font(.system(size: 20, weight: .semibold)).foregroundStyle(TartkitTheme.primaryText)
                let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
                let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
                Text("版本 \(version) · 构建 \(build)")
                    .font(.callout).monospacedDigit().foregroundStyle(TartkitTheme.secondaryText)
            }
            UpdateCheckView(updater: model.updates, showLogs: showLogs)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.section)
        .settingsPageTop()
        .background(TartkitTheme.background)
    }

    private func showLogs() {
        guard !offline else { return }
        logError = nil
        do {
            let directory = TartLog.directory
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if !NSWorkspace.shared.open(directory) {
                logError = String(localized: "Finder 未能打开日志目录。")
            }
        } catch {
            logError = error.localizedDescription
        }
    }

    private func setStartsAtLogin(_ enabled: Bool) {
        guard !offline else { return }
        loginError = nil
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
        } catch { loginError = error.localizedDescription }
        loginStatus = SMAppService.mainApp.status
    }
}

private struct SettingsForm<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) { content }
            .padding(.horizontal, Space.xl).padding(.vertical, Space.lg)
            .labeledContentStyle(TartkitFormRowStyle()).toggleStyle(TartkitFormSwitchStyle())
            .controlSize(.regular)
            .settingsPageTop()
            .fixedSize(horizontal: false, vertical: true)
            .background(TartkitTheme.background)
    }
}

private extension View {
    func settingsPageTop() -> some View {
        scrollEdgeEffectHidden(true, for: .top)
            .toolbarBackgroundVisibility(.visible, for: .windowToolbar)
            .overlay(alignment: .top) { TartkitSeparator() }
    }
}

private struct SettingsWindowSetup: NSViewRepresentable {
    func makeNSView(context: Context) -> Accessor { Accessor() }
    func updateNSView(_ nsView: Accessor, context: Context) {}

    final class Accessor: NSView {
        override var acceptsFirstResponder: Bool { true }
        override var canBecomeKeyView: Bool { false }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self, name: NSWindow.willCloseNotification, object: nil)
            guard let window else { return }
            // 各页已有固定分隔线，避免鼠标移入窗口后又出现系统分隔线。
            window.titlebarSeparatorStyle = .none
            // 显示之前先停在无输入动作的视图，Tab 仍按系统的控件顺序前进。
            window.initialFirstResponder = self
            if !window.isVisible { window.makeFirstResponder(self) }
            NotificationCenter.default.addObserver(self, selector: #selector(resetOnClose),
                                                   name: NSWindow.willCloseNotification, object: window)
        }

        @objc private func resetOnClose(_ notification: Notification) {
            // 下次打开从空白处开始，窗口打开期间保留用户主动选择的输入焦点。
            (notification.object as? NSWindow)?.makeFirstResponder(self)
        }
    }
}
