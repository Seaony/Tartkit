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
            guard let executable = model.installation?.executable else { return }
            model.perform {
                let words = ["/usr/bin/env", "TART_HOME=" + model.home.path, executable.path, "exec", "-i", "-t", vm.name, "zsh"]
                try AppConnections.terminal(words.map(CommandPreview.quote).joined(separator: " "))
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
        VStack(alignment: .leading, spacing: Space.lg) {
            Text("解析 IP 地址").font(.title2.bold())
            Picker("解析方式", selection: $resolver) {
                Text("DHCP 租约").tag("dhcp")
                Text("ARP 邻居表").tag("arp")
                Text("客户端代理").tag("agent")
            }
            HStack {
                Text("等待时间")
                TextField("秒", value: $wait, format: .number).frame(width: 72)
                Text("秒")
            }
            OverviewCommandLine(arguments: args)
            if let error { Text(verbatim: error).foregroundStyle(TartkitTheme.error).textSelection(.enabled) }
            HStack {
                Spacer()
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
                }.keyboardShortcut(.defaultAction).disabled(wait < 0 || wait > Int(Int32.max))
            }
        }.padding(Space.xl).frame(width: 440)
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
        VStack(alignment: .leading, spacing: Space.lg) {
            Text("在虚拟机中执行").font(.title2.bold())
            TextField("命令", text: $command, axis: .vertical)
                .font(.system(.body, design: .monospaced)).lineLimit(2...6)
            OverviewCommandLine(arguments: args)
            if let output {
                ScrollView {
                    Text(verbatim: output).font(.system(.callout, design: .monospaced))
                        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(Space.md).frame(height: 150).background(TartkitTheme.field, in: .rect(cornerRadius: Radius.control))
            }
            HStack {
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
                }.keyboardShortcut(.defaultAction).disabled(command.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || running)
            }
        }
        .padding(Space.xl).frame(width: 480)
        .background(TartkitTheme.background).buttonStyle(FlatButtonStyle())
    }
}
