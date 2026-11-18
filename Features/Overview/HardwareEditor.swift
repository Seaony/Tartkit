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
        VStack(alignment: .leading, spacing: Space.lg) {
            Text("修改配置").font(.title2.bold())
            Form {
                LabeledContent("CPU") {
                    HStack(spacing: Space.sm) {
                        Text("\(draft.cpu) 核").monospacedDigit()
                        Stepper("CPU", value: $draft.cpu, in: draft.config.minimumCPU...max(draft.config.minimumCPU, ProcessInfo.processInfo.processorCount))
                            .labelsHidden().accessibilityValue(Text("\(draft.cpu) 核"))
                    }
                }
                LabeledContent("内存") {
                    HStack {
                        TextField("内存", text: $draft.memoryGB).labelsHidden().frame(width: 80)
                        Text(verbatim: "GB")
                    }
                }
                LabeledContent("分辨率") {
                    HStack {
                        Picker("常用分辨率", selection: $preset) {
                            ForEach(Self.presets, id: \.self) { Text(verbatim: $0.replacingOccurrences(of: "x", with: "×")).tag($0) }
                            Text("自定义").tag("")
                        }.labelsHidden().frame(width: 132)
                        if preset.isEmpty {
                            TextField("宽x高", text: $draft.display).frame(width: 90)
                        }
                        Picker("单位", selection: $draft.unit) {
                            Text(verbatim: "pt").tag("pt")
                            Text(verbatim: "px").tag("px")
                        }.labelsHidden().frame(width: 64)
                    }
                }
                Toggle("跟随窗口自动调整分辨率", isOn: $draft.refit)
                LabeledContent("MAC") {
                    HStack {
                        TextField("MAC", text: $draft.mac)
                            .labelsHidden().frame(width: 152)
                            .foregroundStyle(draft.randomMAC ? TartkitTheme.disabledText : TartkitTheme.primaryText)
                            .disabled(draft.randomMAC)
                        Toggle("随机生成", isOn: $draft.randomMAC)
                    }
                }
                LabeledContent("SSH 用户名") {
                    TextField("SSH 用户名", text: $draft.sshUser).labelsHidden().frame(width: 152)
                }
                if draft.detail.diskGB != nil {
                    LabeledContent("磁盘容量") {
                        HStack {
                            TextField("磁盘容量", text: $draft.diskGB).labelsHidden().frame(width: 80)
                            Text(verbatim: "GB")
                        }
                    }
                    if Int(draft.diskGB) != draft.detail.diskGB {
                        Text("扩容后，还需要在虚拟机内扩大分区。").font(.caption).foregroundStyle(TartkitTheme.secondaryText)
                    }
                }
                LabeledContent("磁盘镜像") {
                    HStack {
                        if let replacement = draft.replacement {
                            Text(verbatim: replacement.lastPathComponent).lineLimit(1).truncationMode(.middle)
                            Button("移除") { draft.replacement = nil }
                        }
                        Button("替换磁盘…") { choosingDisk = true }
                    }
                }
                if draft.detail.os.lowercased() != "linux" {
                    Toggle("重新生成序列号", isOn: $draft.randomSerial)
                }
            }
            .formStyle(.columns)
            .onChange(of: preset) { if !preset.isEmpty { draft.display = preset } }

            OverviewCommandLine(context: model.commandContext, arguments: args)
            if let text = draft.validation ?? error {
                Text(verbatim: text).foregroundStyle(TartkitTheme.error).textSelection(.enabled)
            }

            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("保存") {
                    if draft.randomSerial || draft.replacement != nil { confirming = true }
                    else { Task { await save() } }
                }.keyboardShortcut(.defaultAction)
                    .disabled(draft.validation != nil || (args.count == 2 && draft.sshUser == initialUser))
            }
        }
        .padding(Space.xl).frame(width: 530)
        .background(TartkitTheme.background)
        .buttonStyle(FlatButtonStyle())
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
        VStack(alignment: .leading, spacing: Space.md) {
            Text("应用不可撤销的更改？").font(.title3.bold())
            if replacesDisk { Text("原磁盘内容会被覆盖，无法恢复。") }
            if resetsSerial { Text("更改序列号后，Apple ID 和 iCloud 可能需要重新登录。") }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("应用更改", role: .destructive, action: approve)
                    .buttonStyle(FlatButtonStyle(prominent: true))
            }
        }
        .padding(Space.margin).frame(width: 430)
        .background(TartkitTheme.background)
    }
}

struct OverviewCommandLine: View {
    let context: TartCommandContext
    let arguments: [String]
    var body: some View {
        let command = context.preview(arguments)
        HStack(alignment: .center, spacing: Space.md) {
            Text(verbatim: command).font(.system(.callout, design: .monospaced))
                .textSelection(.enabled)
                .lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                AppConnections.copy(context.copyCommand(arguments))
            } label: { PhIcon(.copy) }
            .fixedSize().buttonStyle(.plain).pointerStyle(.link).help("复制命令").accessibilityLabel("复制命令")
        }
        .padding(Space.md)
        .background(TartkitTheme.field, in: .rect(cornerRadius: Radius.control))
    }
}
