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
        TartkitFormSection(title: "画面") {
            ProfileFormRow("显示方式") {
                Picker("显示方式", selection: Binding(get: { profile.display }, set: { mode in
                    profile.display = mode
                    if mode != .window { profile.captureSystemKeys = false }
                })) {
                    Text("虚拟机窗口").tag(Profile.Display.window)
                    Text("不开窗口（后台运行）").tag(Profile.Display.headless)
                    Text("屏幕共享").tag(Profile.Display.vnc)
                    Text("内置 VNC（实验）").tag(Profile.Display.experimental)
                }
                .labelsHidden().pickerStyle(.radioGroup).frame(maxWidth: .infinity, alignment: .leading)
            }
            Toggle("系统快捷键发给虚拟机", isOn: $profile.captureSystemKeys)
                .disabled(profile.display != .window)
        } footer: {
            VStack(alignment: .leading, spacing: Space.xs) {
                if profile.display == .vnc {
                    note("请先在虚拟机中开启「远程登录」。")
                } else if profile.display == .experimental {
                    note("安装系统和进入恢复模式时也能连接。")
                }
                if profile.display != .window { note("系统快捷键需要使用虚拟机窗口。") }
            }
        }
    }

    private var boot: some View {
        TartkitFormSection(title: "启动方式") {
            Toggle("进入恢复模式", isOn: $profile.recovery)
            Toggle("允许挂起", isOn: resuming ? .constant(true) : $profile.suspendable)
                .disabled(resuming)
        } footer: {
            if resuming {
                note("恢复现场时会沿用可挂起设备，本次忽略关闭触控板、鼠标和键盘的选项。")
            } else if profile.suspendable {
                note("可挂起配置会精简声音设备，触控板、鼠标和键盘须保持开启。")
            }
        }
    }

    @ViewBuilder private var network: some View {
        TartkitFormSection(title: "网络") {
            ProfileFormRow("网络模式") {
                Picker("网络模式", selection: $profile.network.mode) {
                    Text("共享网络（NAT）").tag(Profile.Network.Mode.nat)
                    Text("桥接").tag(Profile.Network.Mode.bridged)
                    Text("仅与本机通信").tag(Profile.Network.Mode.host)
                    Text("软件网络").tag(Profile.Network.Mode.softnet)
                }
                .labelsHidden().pickerStyle(.radioGroup).frame(maxWidth: .infinity, alignment: .leading)
            }
            if profile.network.mode == .bridged {
                ProfileFormRow("桥接网卡") {
                    Picker("桥接网卡", selection: $profile.network.interface) {
                        Text("选择网卡").tag("")
                        if !profile.network.interface.isEmpty && !interfaces.contains(profile.network.interface) {
                            Text("\(profile.network.interface)（当前不可用）").tag(profile.network.interface)
                        }
                        ForEach(interfaces, id: \.self) { interface in Text(verbatim: interface).tag(interface) }
                    }
                    .labelsHidden().disabled(interfaces.isEmpty)
                }
            }
        } footer: {
            if profile.network.mode == .bridged && interfaces.isEmpty { note("tart 没有列出可桥接的网卡。") }
        }
        if profile.network.mode == .softnet {
            if !hasSoftnet {
                TartkitFormSection(title: "需要安装 softnet") {
                    VStack(alignment: .leading, spacing: Space.sm) {
                        Text(verbatim: "brew install cirruslabs/cli/softnet")
                            .font(.callout.monospaced()).textSelection(.enabled)
                        note("安装后按说明设置 SUID，或仅允许 softnet 免密使用 sudo 来创建网络接口。")
                        Link("查看 softnet 权限说明", destination: URL(string: "https://github.com/cirruslabs/softnet#installing")!)
                            .foregroundStyle(TartkitTheme.accent).tint(TartkitTheme.accent).pointerStyle(.link)
                    }
                }
            }
            NetworkRules(title: "允许的网段", values: $profile.network.allow)
            NetworkRules(title: "拦截的网段", values: $profile.network.block)
            note("优先采用最长前缀，前缀相同时优先拦截。")
            PortForwards(values: $profile.network.expose)
        }
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.caption).foregroundStyle(TartkitTheme.secondaryText).fixedSize(horizontal: false, vertical: true)
    }
}

private struct NetworkRules: View {
    let title: LocalizedStringKey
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
            HStack {
                TextField(title, text: $draft, prompt: Text(verbatim: "10.0.0.0/8"))
                    .tartkitField()
                    .onSubmit(add)
                RuleButton(icon: .plus, label: "添加网段", action: add)
                    .disabled(!valid)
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
            Grid(alignment: .leading, horizontalSpacing: Space.md, verticalSpacing: Space.sm) {
                GridRow {
                    Text("外部端口")
                    Text("虚拟机端口")
                }
                .font(.caption).foregroundStyle(TartkitTheme.secondaryText)
                ForEach(values.indices, id: \.self) { index in
                    let pair = values[index].split(separator: ":", maxSplits: 1)
                    GridRow {
                        Text(verbatim: pair.first.map(String.init) ?? "")
                        Text(verbatim: pair.dropFirst().first.map(String.init) ?? "")
                        RuleButton(icon: .trash, label: "移除端口转发") { values.remove(at: index) }
                    }
                    .monospacedDigit()
                }
                GridRow {
                    TextField("外部端口", text: $outside, prompt: Text("外部端口")).tartkitField()
                    TextField("虚拟机端口", text: $inside, prompt: Text("虚拟机端口")).tartkitField()
                    RuleButton(icon: .plus, label: "添加端口转发", action: add)
                        .disabled(!valid)
                }
                .onSubmit(add)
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
    let icon: PhIconName
    let label: LocalizedStringKey
    let action: () -> Void

    var body: some View {
        Button(action: action) { PhIcon(icon, size: 14) }
            .buttonStyle(FlatIconButtonStyle())
            .accessibilityLabel(Text(label))
            .help(Text(label))
    }
}
