import SwiftUI
import TartCore

struct OverviewActions: View {
    let model: AppModel
    let vm: VM
    let onGuestCommand: () -> Void

    enum Action: Hashable {
        case ssh, screenSharing, guestCommand, guestShell, installAgent
    }

    static func availableActions(running: Bool, hasIP: Bool, hasGuestAgent: Bool, hasInstallation: Bool) -> [Action] {
        guard running else { return [] }
        let connections: [Action] = hasIP ? [.ssh, .screenSharing] : []
        if !hasGuestAgent { return connections + [.installAgent] }
        return hasInstallation ? connections + [.guestCommand, .guestShell] : connections
    }

    var actions: [Action] {
        Self.availableActions(running: vm.running, hasIP: model.ips[vm.name] != nil,
                              hasGuestAgent: model.agentVMs.contains(vm.name), hasInstallation: model.installation != nil)
    }

    var body: some View {
        ForEach(actions, id: \.self) { action in
            switch action {
            case .ssh:
                TartkitMenuAction("用 SSH 连接", icon: .terminal) {
                    guard let ip = model.ips[vm.name] else { return }
                    model.perform { try AppConnections.ssh(user: model.store?.vms[vm.name]?.sshUser ?? "admin", ip: ip) }
                }
            case .screenSharing:
                TartkitMenuAction("用屏幕共享连接", icon: .screencast) {
                    guard let ip = model.ips[vm.name] else { return }
                    model.perform { try AppConnections.screenSharing(ip: ip) }
                }
            case .guestCommand:
                TartkitMenuAction("在虚拟机中执行…", icon: .terminal, action: onGuestCommand)
            case .guestShell:
                TartkitMenuAction("在终端中打开 Shell", icon: .terminal) {
                    guard model.installation != nil else { return }
                    model.perform {
                        try AppConnections.terminal(model.commandContext.copyCommand(["exec", "-i", "-t", vm.name, "zsh"]))
                    }
                }
            case .installAgent:
                Link(destination: URL(string: "https://github.com/cirruslabs/tart-guest-agent")!) {
                    TartkitMenuLabel("安装客户端代理", icon: .download)
                }
            }
        }
    }
}

struct ResolverView: View {
    let model: AppModel
    let vm: VM
    @Binding var resolver: String
    @Binding var wait: Int
    @Binding var address: String?
    @Environment(\.dismiss) private var dismiss
    @State private var running = false
    @State private var error: String?

    private var args: [String] { ["ip", vm.name, "--resolver", resolver, "--wait", String(wait)] }

    var body: some View {
        VStack(spacing: 0) {
            EditorHeading(icon: .registry, title: "解析 IP 地址", subtitle: vm.name, color: TartkitTheme.locationColor("blue"))
            EditorFormBody {
                TartkitFormSection(title: "查询设置") {
                    TartkitFormRow("解析方式") {
                        Picker("解析方式", selection: $resolver) {
                            Text("DHCP 租约").tag("dhcp")
                            Text("ARP 邻居表").tag("arp")
                            Text("客户端代理").tag("agent")
                        }.labelsHidden()
                    }
                    TartkitFormRow("等待时间") {
                        HStack {
                            TextField("秒", value: $wait, format: .number).tartkitField().frame(width: 80)
                            Text("秒").foregroundStyle(TartkitTheme.secondaryText)
                        }
                    }
                }
                if let error { Text(verbatim: error).font(.caption).foregroundStyle(TartkitTheme.error).textSelection(.enabled) }
                OverviewCommandLine(context: model.commandContext, arguments: args)
            }
            EditorActionBar(onCancel: { dismiss() }) {
                Spacer(minLength: Space.sm)
                Button {
                    Task {
                        guard let client = model.client else {
                            self.error = String(localized: "没找到 tart")
                            return
                        }
                        running = true
                        defer { running = false }
                        do {
                            let result = try await client.ip(vm.name, resolver: resolver, wait: wait)
                            guard model.machines.contains(where: { $0.name == vm.name && $0.running }) else {
                                dismiss()
                                return
                            }
                            guard !result.isEmpty else {
                                error = String(localized: "等待地址")
                                return
                            }
                            address = result
                            model.ips[vm.name] = result
                            if resolver == "agent" { model.agentVMs.insert(vm.name) }
                            dismiss()
                        } catch { self.error = error.localizedDescription }
                    }
                } label: { Label { Text("查询") } icon: { SolarIcon(.registry, size: 14) } }
                .buttonStyle(FlatButtonStyle(prominent: true)).keyboardShortcut(.defaultAction).disabled(wait < 0 || wait > Int(Int32.max))
            }
        }.frame(width: 460).frame(maxHeight: 680).fixedSize(horizontal: false, vertical: true)
            .background(TartkitTheme.background)
            .buttonStyle(FlatButtonStyle()).disabled(running)
    }
}

struct GuestCommandView: View {
    let model: AppModel
    let vm: VM
    @State private var command = ""
    @State private var output: String?
    @State private var running = false
    @Environment(\.dismiss) private var dismiss

    private var args: [String] { ["exec", vm.name, "/bin/sh", "-lc", command] }

    var body: some View {
        VStack(spacing: 0) {
            EditorHeading(icon: .terminal, title: "在虚拟机中执行", subtitle: vm.name, color: TartkitTheme.locationColor("purple"))
            EditorFormBody {
                TartkitFormSection {
                    TartkitFormRow("命令") {
                        TextField("命令", text: $command, axis: .vertical)
                            .font(.system(.body, design: .monospaced)).lineLimit(2...6).textFieldStyle(.plain)
                            .padding(Space.sm)
                            .background(TartkitTheme.field, in: .rect(cornerRadius: Radius.control))
                            .overlay { RoundedRectangle(cornerRadius: Radius.control).strokeBorder(TartkitTheme.border, lineWidth: 0.5) }
                    }
                }
                if let output {
                    TartkitFormSection(title: "输出") {
                        Text(verbatim: output).font(.system(.callout, design: .monospaced))
                            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                OverviewCommandLine(context: model.commandContext, arguments: args)
            }
            EditorActionBar(onCancel: { dismiss() }) {
                if running { ProgressView().controlSize(.small) }
                Spacer()
                Button {
                    Task {
                        guard let client = model.client else { return }
                        running = true
                        defer { running = false }
                        do {
                            let result = try await client.execute(args)
                            output = result.diagnostic.isEmpty ? String(localized: "命令已退出，没有输出。") : result.diagnostic
                        } catch { output = error.localizedDescription }
                    }
                } label: { Label { Text("执行") } icon: { SolarIcon(.play, size: 14) } }
                .buttonStyle(FlatButtonStyle(prominent: true)).keyboardShortcut(.defaultAction).disabled(command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || running)
            }
        }
        .frame(width: 500).frame(maxHeight: 680).fixedSize(horizontal: false, vertical: true)
        .background(TartkitTheme.background).buttonStyle(FlatButtonStyle())
    }
}
