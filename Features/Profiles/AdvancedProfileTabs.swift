import AppKit
import SwiftUI
import TartCore

struct AdvancedProfileTab: View {
    let tab: String
    @Binding var profile: Profile
    @Binding var password: String
    let context: ValidationContext
    var persistsProfile = true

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
        .toggleStyle(TartkitFormSwitchStyle())
        .foregroundStyle(TartkitTheme.primaryText)
    }

    private var sharing: some View {
        Group {
            TartkitFormSection(title: "共享目录") {
                ForEach($profile.dirs) { $directory in
                    TartkitFormRow("宿主机目录") {
                        HStack {
                            pathInput("宿主机目录", path: $directory.path, folder: true)
                            removeButton("移除目录") { profile.dirs.removeAll { $0.id == directory.id } }
                        }
                    }
                    TartkitFormRow("名称") { TextField("", text: $directory.name).accessibilityLabel("名称").tartkitField() }
                    ProfileSettingExplanation(context.os == "linux"
                        ? "在 Linux 虚拟机中手动挂载共享目录时，用这个标签指定目录。"
                        : "虚拟机用这个标签识别要挂载的共享目录。") {
                        TartkitFormRow("挂载标签") { TextField("", text: $directory.tag).accessibilityLabel("挂载标签").tartkitField() }
                    }
                    Toggle("只读", isOn: $directory.readOnly)
                }
                Button("添加目录") { profile.dirs.append(Profile.Directory()) }
                    .buttonStyle(FlatButtonStyle())
            } footer: {
                VStack(alignment: .leading, spacing: Space.xs) {
                    hint("使用相同挂载标签的目录需要不同的名称。名称、路径和标签不能含冒号或英文逗号。")
                    if context.os == "darwin" {
                        hint("使用默认标签时，目录会出现在虚拟机的 /Volumes/My Shared Files。")
                    }
                }
            }
            if context.os == "linux" {
                TartkitFormSection(title: "Rosetta") {
                    ProfileSettingExplanation("让 Linux 虚拟机运行 Intel 程序，虚拟机内仍需配置 Rosetta。") {
                        Toggle("共享 Rosetta", isOn: Binding(
                            get: { profile.rosettaTag != nil },
                            set: { profile.rosettaTag = $0 ? "rosetta" : nil }
                        ))
                        .disabled(!context.hasRosetta && profile.rosettaTag == nil)
                    }
                    if let tag = Binding($profile.rosettaTag) {
                        TartkitFormRow("挂载标签") { TextField("", text: tag).accessibilityLabel("挂载标签").tartkitField() }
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
            TartkitFormSection(title: "系统盘") {
                ProfileSettingExplanation(syncDescription) {
                    TartkitFormRow("同步方式") {
                        Picker("同步方式", selection: $profile.rootDisk.sync) {
                            Text("默认").tag(nil as String?)
                            Text("关闭同步").tag("none" as String?)
                            Text(verbatim: "fsync").tag("fsync" as String?)
                            Text(verbatim: "full").tag("full" as String?)
                        }
                        .menuPicker()
                    }
                }
                ProfileSettingExplanation(cacheDescription) {
                    TartkitFormRow("磁盘缓存") {
                        Picker("磁盘缓存", selection: $profile.rootDisk.caching) {
                            Text("默认").tag(nil as String?)
                            Text("自动").tag("automatic" as String?)
                            Text("开启").tag("cached" as String?)
                            Text("停用").tag("uncached" as String?)
                        }
                        .menuPicker()
                    }
                }
            }
            TartkitFormSection(title: "附加磁盘") {
                ForEach($profile.disks) { $disk in
                    ProfileSettingExplanation(diskSourceDescription(disk.kind)) {
                        TartkitFormRow("来源") {
                            HStack {
                                Picker("来源", selection: $disk.kind) {
                                    Text("镜像文件").tag(Profile.Disk.Kind.image)
                                    Text("块设备").tag(Profile.Disk.Kind.device)
                                    Text("远程虚拟机镜像").tag(Profile.Disk.Kind.remote)
                                    Text("NBD 地址").tag(Profile.Disk.Kind.nbd)
                                }
                                .menuPicker()
                                removeButton("移除磁盘") { profile.disks.removeAll { $0.id == disk.id } }
                            }
                        }
                    }
                    switch disk.kind {
                    case .image:
                        TartkitFormRow("镜像文件路径") { pathInput("镜像文件路径", path: $disk.path, folder: false) }
                    case .device:
                        TartkitFormRow("块设备路径") {
                            TextField("块设备路径", text: $disk.path, prompt: Text(verbatim: "/dev/diskX")).labelsHidden().tartkitField()
                        }
                        VStack(alignment: .leading, spacing: Space.xs) {
                            hint("先核对设备编号，再在终端调整权限。更改后，当前账户下的所有程序都能访问该设备。")
                            command("sudo chown \"$USER\" /dev/diskX")
                        }
                    case .remote:
                        TartkitFormRow("远程镜像") {
                            TextField("远程镜像", text: $disk.path, prompt: Text(verbatim: "ghcr.io/owner/image:tag")).labelsHidden().tartkitField()
                        }
                    case .nbd:
                        TartkitFormRow("NBD 地址") {
                            TextField("NBD 地址", text: $disk.path, prompt: Text(verbatim: "nbd://host:10809/disk")).labelsHidden().tartkitField()
                        }
                    }
                    Toggle("只读", isOn: $disk.readOnly)
                    ProfileSettingExplanation("关闭同步可以加快写入，但断电或崩溃可能导致数据丢失。") {
                        Toggle("关闭同步", isOn: $disk.noSync)
                    }
                }
                Button("添加磁盘") { profile.disks.append(Profile.Disk()) }.buttonStyle(FlatButtonStyle())
            }
        }
    }

    private var syncDescription: LocalizedStringKey? {
        switch profile.rootDisk.sync {
        case nil: "沿用 Tart 的同步设置。"
        case "none": "关闭同步可以加快写入，但断电或崩溃可能导致数据丢失。"
        case "fsync": "请求将数据同步到存储设备，但无法保证已写入。"
        case "full": "等待数据实际写入存储设备后再完成同步。"
        default: nil
        }
    }

    private var cacheDescription: LocalizedStringKey? {
        switch profile.rootDisk.caching {
        case nil: "沿用 Tart 的磁盘缓存设置。"
        case "automatic": "由系统虚拟化框架决定是否缓存磁盘数据。"
        case "cached": "在宿主机上缓存磁盘数据。"
        case "uncached": "让磁盘访问绕过宿主机的缓存。"
        default: nil
        }
    }

    private func diskSourceDescription(_ kind: Profile.Disk.Kind) -> LocalizedStringKey {
        switch kind {
        case .image: "可选择本机的磁盘镜像或 ISO 安装镜像。"
        case .device: "直接使用本机的磁盘或分区，需要该设备的访问权限。"
        case .remote: "只挂载远程镜像的磁盘，启动的仍是当前虚拟机。"
        case .nbd: "通过网络挂载块设备，地址包含服务器和要使用的磁盘。"
        }
    }

    private var devices: some View {
        Group {
            TartkitFormSection(title: "外设") {
                Toggle("声音", isOn: $profile.devices.audio)
                ProfileSettingExplanation(clipboardDescription) {
                    Toggle("共享剪贴板", isOn: $profile.devices.clipboard)
                }
                Toggle("USB 配件", isOn: $profile.devices.usbAccessories)
            }
            TartkitFormSection(title: "输入设备") {
                if context.os == "darwin" { Toggle("触控板", isOn: $profile.devices.trackpad) }
                Toggle("鼠标", isOn: $profile.devices.pointer)
                Toggle("键盘", isOn: $profile.devices.keyboard)
            } footer: {
                if profile.suspendable || context.resuming { hint("允许挂起时需要保留所有输入设备。") }
            }
        }
    }

    private var clipboardDescription: LocalizedStringKey? {
        switch context.os {
        case "darwin": "需在虚拟机内安装 tart-guest-agent。"
        case "linux": "需在虚拟机内安装 spice-vdagent。"
        default: nil
        }
    }

    private var advanced: some View {
        Group {
            TartkitFormSection(title: "虚拟化") {
                ProfileSettingExplanation("让这台虚拟机也能运行使用硬件虚拟化的虚拟机。") {
                    Toggle("嵌套虚拟化", isOn: $profile.nested)
                        .disabled(!profile.nested && (!context.supportsNested || context.hostMajor < 15))
                }
            } footer: {
                if !context.supportsNested || context.hostMajor < 15 {
                    hint("需要 macOS 15 或更新版本，以及 M3 或更新的芯片。")
                }
            }
            TartkitFormSection(title: "串口") {
                ProfileSettingExplanation(serialDescription) {
                    TartkitFormRow("串口连接") {
                        Picker("串口连接", selection: $profile.serial.mode) {
                            Text("停用").tag(Profile.Serial.Mode.off)
                            Text("自动创建").tag(Profile.Serial.Mode.automatic)
                            Text("使用已有串口").tag(Profile.Serial.Mode.path)
                        }
                        .menuPicker()
                    }
                }
                if profile.serial.mode == .path {
                    TartkitFormRow("串口路径") { TextField("串口路径", text: $profile.serial.path, prompt: Text(verbatim: "/dev/ttysXXX")).labelsHidden().tartkitField() }
                }
            }
            if context.os == "darwin" && context.hostMajor >= 27 && context.canProvision {
                TartkitFormSection(title: "首次启动设置") {
                    ProfileSettingExplanation("宿主机和虚拟机均需 macOS 27 或更新版本，仅在首次启动时生效。") {
                        Toggle("设置用户账户", isOn: Binding(
                            get: { profile.provisioning != nil },
                            set: { enabled in
                                profile.provisioning = enabled ? Profile.Provisioning() : nil
                                if !enabled { password = "" }
                            }
                        ))
                    }
                    if let setup = Binding($profile.provisioning) {
                        TartkitFormRow("全名") { TextField("", text: setup.fullName).accessibilityLabel("全名").tartkitField() }
                        TartkitFormRow("用户名") { TextField("", text: setup.username).accessibilityLabel("用户名").tartkitField() }
                        TartkitFormRow("密码") { SecureField("", text: $password).accessibilityLabel("密码").tartkitField() }
                        Toggle("自动登录", isOn: setup.logsInAutomatically)
                        Toggle("开启远程登录（SSH）", isOn: setup.enablesRemoteLogin)
                    }
                } footer: {
                    if persistsProfile && profile.provisioning != nil { hint("保存设置时，密码会存入钥匙串。") }
                }
            } else if profile.provisioning != nil {
                TartkitFormSection(title: "首次启动设置") {
                    Button("移除首次启动设置") {
                        profile.provisioning = nil
                        password = ""
                    }
                    .buttonStyle(FlatButtonStyle())
                }
            }
            TartkitFormSection {
                TartkitFormRow("额外参数") { ArgumentLines(arguments: $profile.extraArguments) }
            } footer: {
                hint("每行传入一个参数，空格会保留。--net-fd 和 --net-softnet-control-fd 需要父进程传入文件描述符，Tartkit 无法提供。")
            }
        }
    }

    private var serialDescription: LocalizedStringKey {
        switch profile.serial.mode {
        case .off: "串口可用于调试 Linux 内核，不需要时可以保持停用。"
        case .automatic: "启动后可在运行日志中查看串口路径。"
        case .path: "接入由其他程序创建的串口，便于和调试工具配合。"
        }
    }

    private func hint(_ message: LocalizedStringKey) -> some View {
        Text(message).font(.caption).foregroundStyle(TartkitTheme.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func command(_ value: String) -> some View {
        CommandText(value)
    }

    private func removeButton(_ label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            SolarIcon(.trash).frame(width: 28, height: 28).contentShape(Rectangle())
        }
        .buttonStyle(FlatIconButtonStyle()).help(Text(label)).accessibilityLabel(Text(label))
    }

    private func pathInput(_ label: LocalizedStringKey, path: Binding<String>, folder: Bool) -> some View {
        HStack(spacing: Space.sm) {
            TextField(label, text: path).labelsHidden().tartkitField()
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
            .overlay { RoundedRectangle(cornerRadius: Radius.control).strokeBorder(TartkitTheme.border, lineWidth: 0.5) }
            .onAppear { text = arguments.joined(separator: "\n") }
            .onChange(of: text) { _, value in
                arguments = value.split(separator: "\n").map(String.init)
            }
            .onChange(of: arguments) { _, value in
                if value != text.split(separator: "\n").map(String.init) { text = value.joined(separator: "\n") }
            }
    }
}
