import AppKit
import ServiceManagement
import SwiftUI

struct AppSettings: View {
    var model: AppModel
    @Binding var path: String
    var offline = false
    @AppStorage("settings.selectedTab") private var selectedTab = "general"
    @AppStorage("stopTimeout") private var stopTimeout = 30
    @AppStorage("tartHome") private var location = ""
    @State private var loginStatus = SMAppService.mainApp.status
    @State private var loginError: String?

    var body: some View {
        TabView(selection: $selectedTab) {
            generalPage.tabItem { Label("通用", systemImage: "gearshape") }.tag("general")
            storagePage.tabItem { Label("存储", systemImage: "internaldrive") }.tag("storage")
            aboutPage.tabItem { Label("关于", systemImage: "info.circle") }.tag("about")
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
    }

    private var generalPage: some View {
        SettingsForm {
            TartkitFormSection {
                Toggle("开机自动启动", isOn: Binding(
                    get: { [.enabled, .requiresApproval].contains(loginStatus) },
                    set: setStartsAtLogin
                ))
                if let loginError {
                    Label(loginError, systemImage: "exclamationmark.circle.fill")
                        .font(.caption).foregroundStyle(TartkitTheme.error)
                }
                if loginError != nil || loginStatus == .requiresApproval {
                    Button("打开登录项设置") {
                        if !offline { SMAppService.openSystemSettingsLoginItems() }
                    }
                    .help("在系统设置中允许 Tartkit 开机自动启动")
                }
            }
            TartkitFormSection {
                TartkitSideRow("停止超时") {
                    HStack(spacing: Space.sm) {
                        Text(Duration.seconds(stopTimeout), format: .units(allowed: [.seconds], width: .abbreviated))
                            .monospacedDigit()
                        Stepper("停止超时", value: $stopTimeout, in: 0...600).labelsHidden()
                    }
                }
            }
            TartkitFormSection(title: "tart") {
                TartkitSideRow("tart 可执行文件") {
                    TextField("tart 可执行文件", text: $path, prompt: Text("自动查找"))
                        .labelsHidden().tartkitField().frame(maxWidth: 340)
                }
                if let version = model.installation?.version {
                    TartkitSideRow("版本") { Text(verbatim: version).monospacedDigit() }
                }
            }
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
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Space.section)
        .settingsPageTop()
        .background(TartkitTheme.background)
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
            // 各页已有固定分隔线，避免鼠标移入窗口后又出现系统分隔线。
            guard let window else { return }
            window.titlebarSeparatorStyle = .none
            // 显示之前先停在无输入动作的视图，Tab 仍按系统的控件顺序前进。
            if !window.isVisible {
                window.initialFirstResponder = self
                window.makeFirstResponder(self)
            }
        }
    }
}
