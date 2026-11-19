import SwiftUI
import TartCore

struct HardwareSettingsPage: View {
    let model: AppModel
    let vm: VM
    @Binding var draft: HardwareDraft
    let editable: Bool
    private static let presets = ["1024x768", "1280x800", "1440x900", "1920x1080", "2560x1440"]
    @State private var usesCustomResolution = false
    @State private var choosingDisk = false
    @State private var error: String?

    init(model: AppModel, vm: VM, draft: Binding<HardwareDraft>, editable: Bool) {
        self.model = model
        self.vm = vm
        self._draft = draft
        self.editable = editable
    }

    private var resolutionPreset: String {
        usesCustomResolution || !Self.presets.contains(draft.display) ? "" : draft.display
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            if !editable {
                Text("虚拟机停止后才能修改硬件")
                    .font(.caption).foregroundStyle(TartkitTheme.secondaryText)
            }
            fields.disabled(!editable)
            if let error {
                Text(verbatim: error).font(.caption).foregroundStyle(TartkitTheme.error).textSelection(.enabled)
            }
            let arguments = draft.arguments(name: vm.name)
            if arguments.count > 2 {
                OverviewCommandLine(context: model.commandContext, arguments: arguments)
            }
        }
        .buttonStyle(FlatButtonStyle())
        .fileImporter(isPresented: $choosingDisk, allowedContentTypes: [.data]) { result in
            do {
                let replacement = try result.get()
                guard editable else { return }
                draft.replacement = replacement
                error = nil
            } catch let failure as CocoaError where failure.code == .userCancelled { }
            catch { self.error = error.localizedDescription }
        }
    }

    @ViewBuilder private var fields: some View {
        TartkitFormSection(title: "计算与存储") {
            TartkitFormRow("CPU") {
                HStack(spacing: Space.sm) {
                    Text("\(draft.cpu) 核").monospacedDigit()
                    Stepper("CPU", value: $draft.cpu, in: draft.config.minimumCPU...max(draft.config.minimumCPU, ProcessInfo.processInfo.processorCount))
                        .labelsHidden().accessibilityValue(Text("\(draft.cpu) 核"))
                }
            }
            inputRow("内存", field: .memory) {
                HStack {
                    TextField("内存", text: $draft.memoryGB).tartkitField().frame(width: 88)
                    Text(verbatim: "GB").foregroundStyle(TartkitTheme.secondaryText)
                }
            }
            if draft.detail.diskGB != nil {
                ProfileSettingExplanation("磁盘容量只能调大，以免丢失数据。") {
                    inputRow("磁盘容量", field: .disk) {
                        HStack {
                            TextField("磁盘容量", text: $draft.diskGB).tartkitField().frame(width: 88)
                            Text(verbatim: "GB").foregroundStyle(TartkitTheme.secondaryText)
                        }
                    }
                }
            }
            ProfileSettingExplanation("用所选文件的内容替换虚拟机磁盘，原磁盘内容会被覆盖。") {
                TartkitFormRow("磁盘镜像") {
                    HStack {
                        if let replacement = draft.replacement {
                            Text(verbatim: replacement.lastPathComponent).lineLimit(1).truncationMode(.middle)
                            Button("移除") { draft.replacement = nil }
                        }
                        Button("替换磁盘…") { choosingDisk = true }
                    }
                }
            }
        } footer: {
            if draft.detail.diskGB != nil && Int(draft.diskGB) != draft.detail.diskGB {
                Text("扩容后，还需要在虚拟机内扩大分区。")
            }
        }
        TartkitFormSection(title: "显示与网络") {
            inputRow("分辨率", field: .resolution) {
                HStack(spacing: Space.md) {
                    Picker("常用分辨率", selection: Binding(get: { resolutionPreset }, set: { preset in
                        usesCustomResolution = preset.isEmpty
                        if !preset.isEmpty { draft.display = preset }
                    })) {
                        ForEach(Self.presets, id: \.self) { Text(verbatim: $0.replacingOccurrences(of: "x", with: "×")).tag($0) }
                        Text("自定义").tag("")
                    }.menuPicker()
                    if resolutionPreset.isEmpty {
                        TextField("宽x高", text: $draft.display).tartkitField().frame(width: 92)
                    }
                    Picker("单位", selection: $draft.unit) {
                        Text(verbatim: "pt").tag("pt")
                        Text(verbatim: "px").tag("px")
                    }.menuPicker()
                }
            }
            ProfileSettingExplanation("虚拟机窗口大小变化时，自动调整系统分辨率。") {
                Toggle("跟随窗口自动调整分辨率", isOn: $draft.refit).toggleStyle(TartkitFormSwitchStyle())
            }
            ProfileSettingExplanation("保存时为这台虚拟机生成新的随机 MAC 地址。") {
                inputRow("MAC", field: .mac) {
                    HStack(spacing: Space.md) {
                        TextField("MAC", text: $draft.mac)
                            .tartkitField().foregroundStyle(draft.randomMAC ? TartkitTheme.disabledText : TartkitTheme.primaryText)
                            .disabled(draft.randomMAC)
                        Toggle("随机生成", isOn: $draft.randomMAC).toggleStyle(TartkitFormSwitchStyle()).fixedSize()
                    }
                }
            }
            inputRow("SSH 用户名", field: .sshUser) {
                TextField("SSH 用户名", text: $draft.sshUser).tartkitField()
            }
        }
        if draft.detail.os.lowercased() != "linux" {
            TartkitFormSection(title: "设备标识") {
                ProfileSettingExplanation("为 macOS 虚拟机生成新的随机序列号。") {
                    Toggle("重新生成序列号", isOn: $draft.randomSerial).toggleStyle(TartkitFormSwitchStyle())
                }
            }
        }
    }

    private func inputRow(_ title: LocalizedStringKey, field: HardwareDraft.Field, @ViewBuilder control: () -> some View) -> some View {
        TartkitFormRow(title) {
            VStack(alignment: .leading, spacing: Space.xs) {
                control()
                    .frame(maxWidth: .infinity, alignment: .trailing)
                if let issue = draft.validationIssue, issue.field == field {
                    Text(verbatim: issue.message).font(.caption).foregroundStyle(TartkitTheme.error)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

struct HardwareChangeConfirmation: View {
    let replacesDisk: Bool
    let resetsSerial: Bool
    let approve: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            EditorHeading(icon: .gear, title: "应用不可撤销的更改？", color: TartkitTheme.error)
            EditorFormBody {
                TartkitFormSection {
                    if replacesDisk { Text("原磁盘内容会被覆盖，无法恢复。") }
                    if resetsSerial { Text("更改序列号后，Apple ID 和 iCloud 可能需要重新登录。") }
                }
            }
            EditorActionBar(onCancel: { dismiss() }) {
                Spacer()
                Button(role: .destructive, action: approve) { Label { Text("应用更改") } icon: { SolarIcon(.warning, size: 14) } }
                    .buttonStyle(FlatButtonStyle(prominent: true)).keyboardShortcut(.defaultAction)
            }
        }.frame(width: 460).frame(maxHeight: 680).fixedSize(horizontal: false, vertical: true)
            .background(TartkitTheme.background)
    }
}

struct OverviewCommandLine: View {
    let context: TartCommandContext
    let arguments: [String]
    var body: some View {
        let command = context.preview(arguments)
        TartkitFormSection(title: "命令预览") {
            HStack(spacing: Space.md) {
                CommandText(command, replay: context.copyCommand(arguments))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button { AppConnections.copy(context.copyCommand(arguments)) } label: { SolarIcon(.copy) }
                    .buttonStyle(FlatIconButtonStyle()).help("复制命令").accessibilityLabel("复制命令")
            }
        }
    }
}
