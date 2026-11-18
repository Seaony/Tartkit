import SwiftUI
import TartCore

struct HardwareEditor: View {
    let model: AppModel
    let vm: VM
    private let initialUser: String
    private static let presets = ["1024x768", "1280x800", "1440x900", "1920x1080", "2560x1440"]
    @Environment(\.dismiss) private var dismiss
    @State private var draft: HardwareDraft
    @State private var preset: String
    @State private var choosingDisk = false
    @State private var confirming = false
    @State private var saving = false
    @State private var error: String?

    init(model: AppModel, vm: VM, detail: VMDetail, configuration: VMConfig) {
        let user = model.store?.vms[vm.name]?.sshUser ?? "admin"
        self.init(model: model, vm: vm, draft: HardwareDraft(detail: detail, config: configuration, sshUser: user))
    }

    init(model: AppModel, vm: VM, draft: HardwareDraft) {
        self.model = model
        self.vm = vm
        self.initialUser = draft.sshUser
        self._draft = State(initialValue: draft)
        self._preset = State(initialValue: Self.presets.contains(draft.display) ? draft.display : "")
    }

    private var args: [String] { draft.arguments(name: vm.name) }

    var body: some View {
        VStack(spacing: 0) {
            EditorHeading(os: draft.detail.os, fallback: .gear, title: "修改配置", subtitle: vm.name)
            EditorFormBody {
                TartkitFormSection(title: "计算与存储") {
                    TartkitFormRow("CPU") {
                        HStack(spacing: Space.sm) {
                            Text("\(draft.cpu) 核").monospacedDigit()
                            Stepper("CPU", value: $draft.cpu, in: draft.config.minimumCPU...max(draft.config.minimumCPU, ProcessInfo.processInfo.processorCount))
                                .labelsHidden().accessibilityValue(Text("\(draft.cpu) 核"))
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                    inputRow("内存", field: .memory) {
                        HStack {
                            TextField("内存", text: $draft.memoryGB).tartkitField().frame(width: 88)
                            Text(verbatim: "GB").foregroundStyle(TartkitTheme.secondaryText)
                            Spacer()
                        }
                    }
                    if draft.detail.diskGB != nil {
                        inputRow("磁盘容量", field: .disk) {
                            HStack {
                                TextField("磁盘容量", text: $draft.diskGB).tartkitField().frame(width: 88)
                                Text(verbatim: "GB").foregroundStyle(TartkitTheme.secondaryText)
                                Spacer()
                            }
                        }
                    }
                    TartkitFormRow("磁盘镜像") {
                        HStack {
                            if let replacement = draft.replacement {
                                Text(verbatim: replacement.lastPathComponent).lineLimit(1).truncationMode(.middle)
                                Button("移除") { draft.replacement = nil }
                            }
                            Button("替换磁盘…") { choosingDisk = true }
                        }
                    }
                } footer: {
                    if draft.detail.diskGB != nil && Int(draft.diskGB) != draft.detail.diskGB {
                        Text("扩容后，还需要在虚拟机内扩大分区。")
                    }
                }
                TartkitFormSection(title: "显示与网络") {
                    inputRow("分辨率", field: .resolution) {
                        HStack {
                            Picker("常用分辨率", selection: $preset) {
                                ForEach(Self.presets, id: \.self) { Text(verbatim: $0.replacingOccurrences(of: "x", with: "×")).tag($0) }
                                Text("自定义").tag("")
                            }.labelsHidden().frame(width: 126)
                            if preset.isEmpty {
                                TextField("宽x高", text: $draft.display).tartkitField().frame(width: 92)
                            }
                            Picker("单位", selection: $draft.unit) {
                                Text(verbatim: "pt").tag("pt")
                                Text(verbatim: "px").tag("px")
                            }.labelsHidden().frame(width: 60)
                        }
                    }
                    Toggle("跟随窗口自动调整分辨率", isOn: $draft.refit).toggleStyle(TartkitFormSwitchStyle())
                    inputRow("MAC", field: .mac) {
                        HStack(spacing: Space.md) {
                            TextField("MAC", text: $draft.mac)
                                .tartkitField().foregroundStyle(draft.randomMAC ? TartkitTheme.disabledText : TartkitTheme.primaryText)
                                .disabled(draft.randomMAC)
                            Toggle("随机生成", isOn: $draft.randomMAC).toggleStyle(TartkitFormSwitchStyle()).fixedSize()
                        }
                    }
                    inputRow("SSH 用户名", field: .sshUser) {
                        TextField("SSH 用户名", text: $draft.sshUser).tartkitField()
                    }
                }
                if draft.detail.os.lowercased() != "linux" {
                    TartkitFormSection(title: "设备标识") {
                        Toggle("重新生成序列号", isOn: $draft.randomSerial).toggleStyle(TartkitFormSwitchStyle())
                    }
                }
                if let error { Text(verbatim: error).font(.caption).foregroundStyle(TartkitTheme.error).textSelection(.enabled) }
                OverviewCommandLine(context: model.commandContext, arguments: args)
            }
            EditorActionBar(onCancel: { dismiss() }) {
                Spacer(minLength: Space.sm)
                Button {
                    if draft.randomSerial || draft.replacement != nil { confirming = true }
                    else { Task { await save() } }
                } label: { Label { Text("保存") } icon: { PhIcon(.check, size: 14) } }
                .keyboardShortcut(.defaultAction).buttonStyle(FlatButtonStyle(prominent: true))
                    .disabled(draft.validation != nil || (args.count == 2 && draft.sshUser == initialUser))
            }
        }
        .frame(width: 576).frame(maxHeight: 680).fixedSize(horizontal: false, vertical: true)
        .background(TartkitTheme.background)
        .buttonStyle(FlatButtonStyle())
        .onChange(of: preset) { if !preset.isEmpty { draft.display = preset } }
        .disabled(saving)
        .interactiveDismissDisabled(saving)
        .fileImporter(isPresented: $choosingDisk, allowedContentTypes: [.data]) { result in
            do { draft.replacement = try result.get() }
            catch let failure as CocoaError where failure.code == .userCancelled { }
            catch { self.error = error.localizedDescription }
        }
        .sheet(isPresented: $confirming) {
            HardwareChangeConfirmation(replacesDisk: draft.replacement != nil, resetsSerial: draft.randomSerial) {
                confirming = false
                Task { await save() }
            }
        }
    }

    private func inputRow(_ title: LocalizedStringKey, field: HardwareDraft.Field, @ViewBuilder control: () -> some View) -> some View {
        TartkitFormRow(title) {
            VStack(alignment: .leading, spacing: Space.xs) {
                control()
                if let issue = draft.validationIssue, issue.field == field {
                    Text(verbatim: issue.message).font(.caption).foregroundStyle(TartkitTheme.error)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func save() async {
        guard let client = model.client, let store = model.store else {
            error = String(localized: "虚拟机配置尚未就绪。")
            return
        }
        saving = true
        defer { saving = false }
        var attemptedHardwareChange = false
        do {
            if args.count > 2 {
                let current = try await client.get(vm.name)
                guard current.state == .stopped else {
                    error = String(localized: "请先停止虚拟机，再修改配置。")
                    return
                }
                if let currentDisk = current.diskGB, let requested = Int(draft.diskGB), requested < currentDisk {
                    error = String(localized: "磁盘容量只能增大，当前为 \(currentDisk) GB。")
                    return
                }
                attemptedHardwareChange = true
                _ = try await client.execute(args)
                model.details[vm.name] = try await client.get(vm.name)
            }
            if draft.sshUser != initialUser { try store.setSSHUser(draft.sshUser, for: vm.name) }
            await model.refresh()
            dismiss()
        } catch {
            let message = error.localizedDescription
            if attemptedHardwareChange {
                // tart 可能已经修改了部分字段，丢弃旧表单，防止重试时再次替换磁盘。
                await model.refresh()
                do { model.details[vm.name] = try await client.get(vm.name) }
                catch { model.details[vm.name] = nil }
                dismiss()
                model.errorMessage = message
            } else {
                self.error = message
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
                Button(role: .destructive, action: approve) { Label { Text("应用更改") } icon: { PhIcon(.warning, size: 14) } }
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
                Button { AppConnections.copy(context.copyCommand(arguments)) } label: { PhIcon(.copy) }
                    .buttonStyle(FlatIconButtonStyle()).help("复制命令").accessibilityLabel("复制命令")
            }
        }
    }
}
