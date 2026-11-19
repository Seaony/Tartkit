import Network
import SwiftUI
import TartCore

struct BasicProfileTab: View {
    let tab: String
    @Binding var profile: Profile
    let interfaces: [String]
    let hasSoftnet: Bool
    let resuming: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            switch tab {
            case "display": display
            case "boot": boot
            case "network": network
            default: EmptyView()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .toggleStyle(TartkitFormSwitchStyle())
        .foregroundStyle(TartkitTheme.primaryText)
    }

    private var display: some View {
        TartkitFormSection {
            ProfileSettingExplanation(displayDescription) {
                TartkitFormRow("显示方式") {
                    Picker("显示方式", selection: Binding(get: { profile.display }, set: { mode in
                        profile.display = mode
                        if mode != .window { profile.captureSystemKeys = false }
                    })) {
                        Text("虚拟机窗口").tag(Profile.Display.window)
                        Text("不开窗口（后台运行）").tag(Profile.Display.headless)
                        Text("屏幕共享").tag(Profile.Display.vnc)
                        Text("内置 VNC（实验）").tag(Profile.Display.experimental)
                    }
                    .menuPicker()
                }
            }
            ProfileSettingExplanation(profile.display == .window
                ? "启用后，Command + Tab 等系统快捷键会在虚拟机里生效。"
                : "系统快捷键需要使用虚拟机窗口。") {
                Toggle("系统快捷键发给虚拟机", isOn: $profile.captureSystemKeys)
                    .disabled(profile.display != .window)
            }
        }
    }

    private var displayDescription: LocalizedStringKey? {
        switch profile.display {
        case .window: nil
        case .headless: "可用 tart ip 查找地址，以便通过 SSH 等工具连接。"
        case .vnc: "支持复制和拖放。请先在虚拟机中开启「远程登录」。"
        case .experimental: "安装系统和进入恢复模式时也能连接。"
        }
    }

    private var boot: some View {
        TartkitFormSection {
            Toggle("进入恢复模式", isOn: $profile.recovery)
            ProfileSettingExplanation(resuming
                ? "恢复现场时会沿用可挂起设备，本次忽略关闭触控板、鼠标和键盘的选项。"
                : "启用后可以保存运行现场供稍后恢复。虚拟机将停用音频，且需要保留输入设备。") {
                Toggle("允许挂起", isOn: resuming ? .constant(true) : $profile.suspendable)
                    .disabled(resuming)
            }
        }
    }

    @ViewBuilder private var network: some View {
        TartkitFormSection {
            ProfileSettingExplanation(networkDescription) {
                TartkitFormRow("网络模式") {
                    Picker("网络模式", selection: $profile.network.mode) {
                        Text("共享网络（NAT）").tag(Profile.Network.Mode.nat)
                        Text("桥接").tag(Profile.Network.Mode.bridged)
                        Text("仅与本机通信").tag(Profile.Network.Mode.host)
                        Text("软件网络").tag(Profile.Network.Mode.softnet)
                    }
                    .menuPicker()
                }
            }
            if profile.network.mode == .bridged {
                TartkitFormRow("桥接网卡") {
                    Picker("桥接网卡", selection: $profile.network.interface) {
                        Text("选择网卡").tag("")
                        if !profile.network.interface.isEmpty && !interfaces.contains(profile.network.interface) {
                            Text("\(profile.network.interface)（当前不可用）").tag(profile.network.interface)
                        }
                        ForEach(interfaces, id: \.self) { interface in Text(verbatim: interface).tag(interface) }
                    }
                    .menuPicker().disabled(interfaces.isEmpty)
                }
            }
        } footer: {
            if profile.network.mode == .bridged && interfaces.isEmpty { note("tart 没有列出可桥接的网卡。") }
        }
        if profile.network.mode == .softnet {
            if !hasSoftnet {
                TartkitFormSection(title: "需要安装 softnet") {
                    VStack(alignment: .leading, spacing: Space.sm) {
                        CommandText("brew install cirruslabs/cli/softnet")
                        note("安装后按说明设置 SUID，或仅允许 softnet 免密使用 sudo 来创建网络接口。")
                        Link("查看 softnet 权限说明", destination: URL(string: "https://github.com/cirruslabs/softnet#installing")!)
                            .foregroundStyle(TartkitTheme.accent).tint(TartkitTheme.accent).pointerStyle(.link)
                    }
                }
            }
            NetworkRules(title: "允许的网段", explanation: "可放行默认被隔离的私有 IPv4 网段。", values: $profile.network.allow)
            NetworkRules(title: "拦截的网段", explanation: "可限制虚拟机访问指定的 IPv4 网段。", values: $profile.network.block)
            note("优先采用最长前缀，前缀相同时优先拦截。")
            PortForwards(values: $profile.network.expose)
        }
    }

    private var networkDescription: LocalizedStringKey {
        switch profile.network.mode {
        case .nat: "和 Mac 共用网络上网，局域网里的其他设备连不到这台虚拟机。"
        case .bridged: "直接接入所选网卡所在的局域网，拿到自己的 IP，局域网里的设备可以直接访问它。"
        case .host: "只能和这台 Mac 及上面的其他虚拟机通信，不能上网。"
        case .softnet: "能上网，但默认不能访问局域网里的其他设备，隔离更严。需要先安装 Softnet。"
        }
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.caption).foregroundStyle(TartkitTheme.secondaryText).fixedSize(horizontal: false, vertical: true)
    }
}

struct ProfileSettingExplanation<Content: View>: View {
    let explanation: LocalizedStringKey?
    let content: Content

    init(_ explanation: LocalizedStringKey?, @ViewBuilder content: () -> Content) {
        self.explanation = explanation
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            content
            if let explanation {
                Text(explanation).font(.system(size: 11)).foregroundStyle(TartkitTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct NetworkRules: View {
    let title: LocalizedStringKey
    let explanation: LocalizedStringKey
    @Binding var values: [String]
    @State private var draft = ""

    var body: some View {
        TartkitFormSection(title: title) {
            ForEach(values.indices, id: \.self) { index in
                HStack {
                    Text(verbatim: values[index]).font(.body.monospaced())
                    Spacer()
                    RuleButton(icon: .trash, label: "移除网段") { values.remove(at: index) }
                }
            }
            ProfileSettingExplanation(explanation) {
                TartkitFormRow("CIDR") {
                    HStack(spacing: Space.sm) {
                        TextField(title, text: $draft, prompt: Text(verbatim: "10.0.0.0/8"))
                            .labelsHidden().tartkitField().onSubmit(add)
                        RuleButton(icon: .plus, label: "添加网段", action: add)
                            .disabled(!valid)
                    }
                }
            }
        }
    }

    private var cidr: String { draft.trimmingCharacters(in: .whitespaces) }

    private var valid: Bool {
        let parts = cidr.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, let prefix = Int(parts[1]), !values.contains(cidr) else { return false }
        return IPv4Address(String(parts[0])) != nil && (0...32).contains(prefix)
    }

    private func add() {
        guard valid else { return }
        values.append(cidr)
        draft = ""
    }
}

private struct PortForwards: View {
    @Binding var values: [String]
    @State private var outside = ""
    @State private var inside = ""

    var body: some View {
        TartkitFormSection(title: "TCP 端口转发") {
            ForEach(values.indices, id: \.self) { index in
                let pair = values[index].split(separator: ":", maxSplits: 1)
                HStack(spacing: Space.sm) {
                    Text(verbatim: pair.map(String.init).joined(separator: " → ")).monospacedDigit()
                    Spacer()
                    RuleButton(icon: .trash, label: "移除端口转发") { values.remove(at: index) }
                }
            }
            TartkitFormRow("外部端口") {
                TextField("外部端口", text: $outside, prompt: Text(verbatim: "2222"))
                    .labelsHidden().tartkitField().onSubmit(add)
            }
            TartkitFormRow("虚拟机端口") {
                HStack(spacing: Space.sm) {
                    TextField("虚拟机端口", text: $inside, prompt: Text(verbatim: "22"))
                        .labelsHidden().tartkitField().onSubmit(add)
                    RuleButton(icon: .plus, label: "添加端口转发", action: add)
                        .disabled(!valid)
                }
            }
        } footer: {
            Text("转发的端口可从局域网或外网访问，宿主机无法直接连接。")
        }
    }

    private var valid: Bool {
        guard let external = UInt16(outside), let guest = UInt16(inside), external > 0, guest > 0 else { return false }
        return !values.contains(where: { $0.hasPrefix("\(external):") })
    }

    private func add() {
        guard valid, let external = UInt16(outside), let guest = UInt16(inside) else { return }
        values.append("\(external):\(guest)")
        outside = ""
        inside = ""
    }
}

private struct RuleButton: View {
    let icon: SolarIconName
    let label: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) { SolarIcon(icon, size: 14) }
            .buttonStyle(FlatIconButtonStyle())
            .accessibilityLabel(Text(label))
            .help(Text(label))
    }
}
