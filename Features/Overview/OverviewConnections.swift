import SwiftUI
import TartCore

struct OverviewActions: View {
    let model: AppModel
    let vm: VM
    let onGuestCommand: () -> Void

    var body: some View {
        Button("SSH 连接") {
            guard let ip = model.ips[vm.name] else { return }
            model.perform { try AppConnections.ssh(user: model.store?.vms[vm.name]?.sshUser ?? "admin", ip: ip) }
        }.disabled(!vm.running || model.ips[vm.name] == nil)
        Button("屏幕共享连接") {
            guard let ip = model.ips[vm.name] else { return }
            model.perform { try AppConnections.screenSharing(ip: ip) }
        }.disabled(!vm.running || model.ips[vm.name] == nil)
        Button("在虚拟机中执行…", action: onGuestCommand)
            .disabled(!vm.running || !model.agentVMs.contains(vm.name))
        Button("在终端中打开 Shell") {
            guard model.installation != nil else { return }
            model.perform {
                try AppConnections.terminal(model.commandContext.copyCommand(["exec", "-i", "-t", vm.name, "zsh"]))
            }
        }.disabled(!vm.running || !model.agentVMs.contains(vm.name))
        if vm.running && !model.agentVMs.contains(vm.name) {
            Link("安装客户端代理…", destination: URL(string: "https://github.com/cirruslabs/tart-guest-agent")!)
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
            WindowHeading(icon: .registry, title: "解析 IP 地址", subtitle: vm.name, color: TartkitTheme.locationColor("blue"))
            VStack(alignment: .leading, spacing: Space.xl) {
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
                OverviewCommandLine(context: model.commandContext, arguments: args)
            }.padding(Space.xl)
            TartkitActionBar {
                if let error { Text(verbatim: error).font(.caption).foregroundStyle(TartkitTheme.error).textSelection(.enabled) }
                Spacer(minLength: Space.sm)
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("查询") {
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
                }.buttonStyle(FlatButtonStyle(prominent: true)).keyboardShortcut(.defaultAction).disabled(wait < 0 || wait > Int(Int32.max))
            }
        }.frame(width: 460)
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
            WindowHeading(icon: .terminal, title: "在虚拟机中执行", subtitle: vm.name, color: TartkitTheme.locationColor("purple"))
            VStack(alignment: .leading, spacing: Space.xl) {
                TartkitFormSection(title: "命令") {
                    TextField("命令", text: $command, axis: .vertical)
                        .font(.system(.body, design: .monospaced)).lineLimit(2...6).textFieldStyle(.plain)
                        .padding(Space.sm)
                        .background(TartkitTheme.field, in: .rect(cornerRadius: Radius.control))
                        .overlay { RoundedRectangle(cornerRadius: Radius.control).strokeBorder(TartkitTheme.border, lineWidth: 0.5) }
                }
                if let output {
                    TartkitFormSection(title: "输出") {
                        ScrollView {
                            Text(verbatim: output).font(.system(.callout, design: .monospaced))
                                .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                        }.frame(height: 120)
                    }
                }
                OverviewCommandLine(context: model.commandContext, arguments: args)
            }.padding(Space.xl)
            TartkitActionBar {
                if running { ProgressView().controlSize(.small) }
                Spacer()
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("执行") {
                    Task {
                        guard let client = model.client else { return }
                        running = true
                        defer { running = false }
                        do {
                            let result = try await client.execute(args)
                            output = result.diagnostic.isEmpty ? String(localized: "命令已退出，没有输出。") : result.diagnostic
                        } catch { output = error.localizedDescription }
                    }
                }.buttonStyle(FlatButtonStyle(prominent: true)).keyboardShortcut(.defaultAction).disabled(command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || running)
            }
        }
        .frame(width: 500)
        .background(TartkitTheme.background).buttonStyle(FlatButtonStyle())
    }
}
