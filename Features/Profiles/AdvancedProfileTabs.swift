import AppKit
import SwiftUI
import TartCore

struct AdvancedProfileTab: View {
    let tab: String
    @Binding var profile: Profile
    @Binding var password: String
    let context: ValidationContext

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xl) {
            switch tab {
            case "sharing": sharing
            case "disks": disks
            case "devices": devices
            case "advanced": advanced
            default: EmptyView()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.margin)
        .toggleStyle(.checkbox)
        .textFieldStyle(.roundedBorder)
        .foregroundStyle(TartkitTheme.primaryText)
    }

    private var sharing: some View {
        Group {
            editorSection("共享目录") {
                ForEach($profile.dirs) { $directory in
                    VStack(alignment: .leading, spacing: Space.sm) {
                        HStack {
                            pathInput("宿主机目录", path: $directory.path, folder: true)
                            removeButton("移除目录") { profile.dirs.removeAll { $0.id == directory.id } }
                        }
                        HStack(alignment: .bottom, spacing: Space.sm) {
                            VStack(alignment: .leading, spacing: Space.xs) {
                                Text("名称").font(.caption).foregroundStyle(TartkitTheme.secondaryText)
                                TextField("名称", text: $directory.name).labelsHidden()
                            }
                            VStack(alignment: .leading, spacing: Space.xs) {
                                Text("挂载标签").font(.caption).foregroundStyle(TartkitTheme.secondaryText)
                                TextField("挂载标签", text: $directory.tag).labelsHidden()
                            }
                            Toggle("只读", isOn: $directory.readOnly).frame(minHeight: 24)
                        }
                    }
                    Divider()
                }
                Button("添加目录") { profile.dirs.append(Profile.Directory()) }
                    .buttonStyle(FlatButtonStyle())
                hint("使用相同挂载标签的目录需要不同的名称。名称、路径和标签不能含冒号或英文逗号。")
                if context.os == "darwin" {
                    hint("使用默认标签时，目录会出现在虚拟机的 /Volumes/My Shared Files。")
                }
            }
            if context.os == "linux" {
                editorSection("Rosetta") {
                    Toggle("共享 Rosetta", isOn: Binding(
                        get: { profile.rosettaTag != nil },
                        set: { profile.rosettaTag = $0 ? "rosetta" : nil }
                    ))
                    .disabled(!context.hasRosetta && profile.rosettaTag == nil)
                    if let tag = Binding($profile.rosettaTag) {
                        LabeledContent("挂载标签") { TextField("挂载标签", text: tag).labelsHidden() }
                    }
                    if !context.hasRosetta {
                        hint("在宿主机的终端安装 Rosetta 后即可共享。")
                        command("softwareupdate --install-rosetta")
                    }
                }
            }
        }
    }

    private var disks: some View {
        Group {
            editorSection("系统盘") {
                Picker("同步方式", selection: $profile.rootDisk.sync) {
                    Text("默认").tag(nil as String?)
                    Text("关闭同步").tag("none" as String?)
                    Text(verbatim: "fsync").tag("fsync" as String?)
                    Text(verbatim: "full").tag("full" as String?)
                }
                Picker("磁盘缓存", selection: $profile.rootDisk.caching) {
                    Text("默认").tag(nil as String?)
                    Text("自动").tag("automatic" as String?)
                    Text("开启").tag("cached" as String?)
                    Text("关闭").tag("uncached" as String?)
                }
                if profile.rootDisk.sync == "none" { hint("关闭同步可以加快写入，但断电或崩溃可能导致数据丢失。") }
            }
            editorSection("附加磁盘") {
                ForEach($profile.disks) { $disk in
                    VStack(alignment: .leading, spacing: Space.sm) {
                        HStack {
                            Picker("来源", selection: $disk.kind) {
                                Text("镜像文件").tag(Profile.Disk.Kind.image)
                                Text("块设备").tag(Profile.Disk.Kind.device)
                                Text("远程虚拟机镜像").tag(Profile.Disk.Kind.remote)
                                Text("NBD 地址").tag(Profile.Disk.Kind.nbd)
                            }
                            removeButton("移除磁盘") { profile.disks.removeAll { $0.id == disk.id } }
                        }
                        switch disk.kind {
                        case .image:
                            pathInput("镜像文件路径", path: $disk.path, folder: false)
                        case .device:
                            TextField("块设备路径", text: $disk.path, prompt: Text(verbatim: "/dev/diskX"))
                            hint("先核对设备编号，再在终端调整权限。更改后，当前账户下的所有程序都能访问该设备。")
                            command("sudo chown \"$USER\" /dev/diskX")
                        case .remote:
                            TextField("远程镜像", text: $disk.path, prompt: Text(verbatim: "ghcr.io/owner/image:tag"))
                        case .nbd:
                            TextField("NBD 地址", text: $disk.path, prompt: Text(verbatim: "nbd://host:10809/disk"))
                        }
                        HStack(spacing: Space.xl) {
                            Toggle("只读", isOn: $disk.readOnly)
                            Toggle("关闭同步", isOn: $disk.noSync)
                        }
                        if disk.noSync { hint("关闭同步可以加快写入，但断电或崩溃可能导致数据丢失。") }
                    }
                    Divider()
                }
                Button("添加磁盘") { profile.disks.append(Profile.Disk()) }.buttonStyle(FlatButtonStyle())
            }
        }
    }

    private var devices: some View {
        Group {
            editorSection("外设") {
                Toggle("声音", isOn: $profile.devices.audio)
                Toggle("共享剪贴板", isOn: $profile.devices.clipboard)
                if context.os == "darwin" {
                    hint("共享剪贴板需要在虚拟机内安装 tart-guest-agent。")
                } else {
                    hint("共享剪贴板需要在虚拟机内安装 spice-vdagent。")
                }
                Toggle("USB 配件", isOn: $profile.devices.usbAccessories)
            }
            editorSection("输入设备") {
                if context.os == "darwin" { Toggle("触控板", isOn: $profile.devices.trackpad) }
                Toggle("鼠标", isOn: $profile.devices.pointer)
                Toggle("键盘", isOn: $profile.devices.keyboard)
                if profile.suspendable || context.resuming { hint("允许挂起时需要保留所有输入设备。") }
            }
        }
    }

    private var advanced: some View {
        Group {
            editorSection("虚拟化") {
                Toggle("嵌套虚拟化", isOn: $profile.nested)
                    .disabled(!profile.nested && (!context.supportsNested || context.hostMajor < 15))
                if !context.supportsNested || context.hostMajor < 15 {
                    hint("需要 macOS 15 或更新版本，以及 M3 或更新的芯片。")
                }
            }
            editorSection("串口") {
                Picker("串口连接", selection: $profile.serial.mode) {
                    Text("关闭").tag(Profile.Serial.Mode.off)
                    Text("自动创建").tag(Profile.Serial.Mode.automatic)
                    Text("使用已有串口").tag(Profile.Serial.Mode.path)
                }
                if profile.serial.mode == .path {
                    TextField("串口路径", text: $profile.serial.path, prompt: Text(verbatim: "/dev/ttysXXX"))
                } else if profile.serial.mode == .automatic {
                    hint("启动后可在运行日志中查看串口路径。")
                }
            }
            if context.os == "darwin" && context.hostMajor >= 27 && context.canProvision {
                editorSection("首次启动设置") {
                    Toggle("设置用户账户", isOn: Binding(
                        get: { profile.provisioning != nil },
                        set: { enabled in
                            profile.provisioning = enabled ? Profile.Provisioning() : nil
                            if !enabled { password = "" }
                        }
                    ))
                    if let setup = Binding($profile.provisioning) {
                        Grid(alignment: .leading, horizontalSpacing: Space.md, verticalSpacing: Space.sm) {
                            GridRow {
                                Text("全名")
                                TextField("全名", text: setup.fullName).labelsHidden()
                            }
                            GridRow {
                                Text("用户名")
                                TextField("用户名", text: setup.username).labelsHidden()
                            }
                            GridRow {
                                Text("密码")
                                SecureField("密码", text: $password).labelsHidden()
                            }
                        }
                        hint("保存配置时，密码会存入钥匙串。")
                        Toggle("自动登录", isOn: setup.logsInAutomatically)
                        Toggle("开启远程登录（SSH）", isOn: setup.enablesRemoteLogin)
                    }
                }
            } else if profile.provisioning != nil {
                editorSection("首次启动设置") {
                    Button("移除首次启动设置") {
                        profile.provisioning = nil
                        password = ""
                    }
                    .buttonStyle(FlatButtonStyle())
                }
            }
            editorSection("额外参数") {
                ArgumentLines(arguments: $profile.extraArguments)
                hint("每行传入一个参数，空格会保留。--net-fd 和 --net-softnet-control-fd 需要父进程传入文件描述符，Tartkit 无法提供。")
            }
        }
    }

    private func editorSection(_ title: LocalizedStringKey, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Text(title).font(.headline)
            VStack(alignment: .leading, spacing: Space.md, content: content)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Space.md)
                .background(TartkitTheme.surface, in: .rect(cornerRadius: Radius.card))
        }
    }

    private func hint(_ message: LocalizedStringKey) -> some View {
        Text(message).font(.caption).foregroundStyle(TartkitTheme.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func command(_ value: String) -> some View {
        Text(verbatim: value).font(.caption.monospaced()).textSelection(.enabled)
    }

    private func removeButton(_ label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            PhIcon(.trash).frame(width: 28, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(.plain).pointerStyle(.link).help(Text(label)).accessibilityLabel(Text(label))
    }

    private func pathInput(_ label: LocalizedStringKey, path: Binding<String>, folder: Bool) -> some View {
        HStack(spacing: Space.sm) {
            TextField(label, text: path)
            Button("选择…") {
                let panel = NSOpenPanel()
                panel.canChooseDirectories = folder
                panel.canChooseFiles = !folder
                panel.allowsMultipleSelection = false
                if panel.runModal() == .OK, let url = panel.url { path.wrappedValue = url.path }
            }
            .buttonStyle(FlatButtonStyle())
        }
    }
}

private struct ArgumentLines: View {
    @Binding var arguments: [String]
    @State private var text = ""

    var body: some View {
        TextEditor(text: $text)
            .accessibilityLabel(Text("额外参数"))
            .font(.body.monospaced()).frame(minHeight: 72)
            .scrollContentBackground(.hidden)
            .padding(Space.xs)
            .background(TartkitTheme.field, in: .rect(cornerRadius: Radius.control))
            .onAppear { text = arguments.joined(separator: "\n") }
            .onChange(of: text) { _, value in
                arguments = value.split(separator: "\n").map(String.init)
            }
            .onChange(of: arguments) { _, value in
                if value != text.split(separator: "\n").map(String.init) { text = value.joined(separator: "\n") }
            }
    }
}
