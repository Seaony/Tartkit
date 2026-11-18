import SwiftUI
import TartCore

struct PanelIconButton: View {
    var icon: PhIconName
    var title: LocalizedStringKey
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            PhIcon(icon, size: 16)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .help(Text(title))
        .accessibilityLabel(Text(title))
    }
}

struct PanelView: View {
    var model: AppModel
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(verbatim: "Tartkit").font(.headline)
                Spacer()
            }
            .padding(.horizontal, Space.lg).frame(height: 44)
            Divider()
            VStack(spacing: Space.md) {
                if model.locating {
                    ProgressView().controlSize(.small)
                } else if model.installation == nil {
                    PhIcon(.terminal, size: 28).foregroundStyle(TartkitTheme.secondaryText)
                    Text("没找到 tart").font(.headline)
                    HStack(spacing: Space.xs) {
                        Text(verbatim: Self.installCommand).font(.caption.monospaced()).textSelection(.enabled)
                        PanelIconButton(icon: .copy, title: "复制安装命令") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(Self.installCommand, forType: .string)
                        }
                    }
                    Button("已装在别处？在设置中指定", action: openSettings.callAsFunction)
                        .buttonStyle(FlatButtonStyle())
                } else {
                    PhIcon(.cube, size: 32).foregroundStyle(TartkitTheme.tertiaryText)
                    Text("没有虚拟机").foregroundStyle(TartkitTheme.secondaryText)
                }
                if let error = model.errorMessage {
                    Text(verbatim: error).font(.caption).textSelection(.enabled)
                }
                if model.installation?.needsUpgrade == true {
                    Text("建议将 tart 升级到 2.41 或更新版本").font(.caption)
                }
            }
            .padding(Space.xl).frame(maxWidth: .infinity)
            Divider()
            HStack(spacing: Space.xs) {
                Text(verbatim: "Tartkit \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0")")
                if let found = model.installation { Text(verbatim: "·  tart \(found.version)") }
                Spacer()
                PanelIconButton(icon: .gear, title: "设置", action: openSettings.callAsFunction)
                PanelIconButton(icon: .power, title: "退出") { NSApp.terminate(nil) }
            }
            .font(.caption).foregroundStyle(TartkitTheme.secondaryText)
            .padding(.horizontal, Space.md).frame(height: 40)
        }
        .frame(width: 380)
        .foregroundStyle(TartkitTheme.primaryText)
        .background(TartkitTheme.background)
    }

    static let installCommand = "brew install cirruslabs/cli/tart"
}

struct SettingsContent: View {
    @Binding var path: String
    var body: some View {
        Form {
            TextField("tart 可执行文件", text: $path, prompt: Text("自动查找"))
                .textFieldStyle(.roundedBorder)
        }
        .padding(Space.margin).frame(width: 460)
        .background(TartkitTheme.background)
    }
}
