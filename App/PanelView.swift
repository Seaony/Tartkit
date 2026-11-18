import SwiftUI
import TartCore

struct PanelIconButton: View {
    var icon: PhIconName
    var title: LocalizedStringKey
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            PhIcon(icon, size: 16)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .help(Text(title))
        .accessibilityLabel(Text(title))
    }
}

struct PanelView: View {
    var model: AppModel
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("listLayout") var list = false
    @State private var watcher = UUID()
    @State private var selection: String?
    @State private var visibleNames: Set<String>?
    @State private var logText: String?
    var offline = false
    var layoutOverride: Bool?
    var isList: Bool { layoutOverride ?? list }
    var running: [VM] { model.machines.filter(\.running) }
    var allocatedCPU: Int { running.compactMap { model.details[$0.name]?.cpu }.reduce(0,+) }
    var allocatedMemory: Int { running.compactMap { model.details[$0.name]?.memoryMB }.reduce(0,+) }

    private var selectedVM: VM? {
        guard let selection, visibleNames?.contains(selection) != false else { return nil }
        return model.machines.first { $0.name == selection }
    }

    private func gigabytes(_ megabytes: Int) -> String {
        (Double(megabytes) / 1024).formatted(.number.locale(locale).precision(.fractionLength(0...10)))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(verbatim: "Tartkit").font(.headline)
                if !running.isEmpty {
                    Text("\(running.count) 台运行中").font(.caption).foregroundStyle(TartkitTheme.secondaryText)
                }
                Spacer()
                if model.installation != nil {
                    HStack(spacing: 0) {
                        PanelIconButton(icon: .grid, title: "卡片视图") { list = false }
                            .background(!isList ? TartkitTheme.selection : .clear, in: .rect(cornerRadius: 6))
                        PanelIconButton(icon: .list, title: "列表视图") { list = true }
                            .background(isList ? TartkitTheme.selection : .clear, in: .rect(cornerRadius: 6))
                    }
                    PanelIconButton(icon: .plus, title: "新建虚拟机") { model.openTransfer("create"); openWindow(id: "transfer") }
                }
            }
            .padding(.horizontal, Space.lg).frame(height: 44)
            Divider()
            ViewThatFits(in: .vertical) {
                panelContents.onAppear { visibleNames = nil }
                ScrollViewReader { reader in
                    ScrollView { panelContents }
                        .onScrollTargetVisibilityChange(idType: String.self, threshold: 0.5) { names in
                            visibleNames = Set(names)
                        }
                        .onChange(of: selection) { _, name in
                            if let name { reader.scrollTo(name) }
                        }
                        .onChange(of: isList) {
                            if let selection { reader.scrollTo(selection) }
                        }
                }
            }
            if !running.isEmpty {
                Text("已分配 \(allocatedCPU) / \(model.hostCPU) 核 · \(gigabytes(allocatedMemory)) / \(gigabytes(model.hostMemory)) GB 内存")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(allocatedMemory * 4 > model.hostMemory * 3 ? TartkitTheme.warning : TartkitTheme.secondaryText)
                    .padding(.horizontal, Space.lg).padding(.bottom, Space.sm).frame(maxWidth: .infinity, alignment: .leading)
            }
            Divider()
            HStack(spacing: Space.xs) {
                Text(verbatim: "Tartkit \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0")")
                if let found = model.installation { Text(verbatim: "·  tart \(found.version)") }
                Spacer()
                PanelIconButton(icon: .gear, title: "设置", action: openSettings.callAsFunction)
                PanelIconButton(icon: .power, title: "退出") { NSApp.terminate(nil) }
            }
            .font(.caption).foregroundStyle(TartkitTheme.secondaryText)
            .padding(.horizontal, Space.md).frame(height: 40)
        }
        .frame(width: 380)
        .frame(maxHeight: 560)
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(TartkitTheme.primaryText)
        .background(TartkitTheme.background)
        .animation(reduceMotion ? nil : VMPanelMotion.animation, value: model.machines)
        .onAppear { if !offline { model.panelVisible = true; model.watch(watcher) } }
        .onDisappear { if !offline { model.panelVisible = false; model.unwatch(watcher) } }
        .focusable().focusEffectDisabled()
        .onMoveCommand { direction in
            let step = direction == .left ? -1 : direction == .right ? 1 : direction == .up ? (isList ? -1 : -2) : (isList ? 1 : 2)
            if let current = selectedVM, let index = model.machines.firstIndex(where: { $0.name == current.name }) {
                selection = model.machines[min(max(0, index + step), model.machines.count - 1)].name
            } else {
                selection = model.machines.first { visibleNames?.contains($0.name) != false }?.name
            }
        }
        .focusedSceneValue(\.targetVM, selectedVM?.name)
        .onChange(of: model.machines.map(\.name)) { _, names in
            if let selection, !names.contains(selection) { self.selection = nil }
        }
        .onChange(of:selection) { _, name in if let name { model.selected = name } }
        .onKeyPress(.return) {
            guard let vm = selectedVM else { return .ignored }
            primary(vm)
            return .handled
        }
        .onExitCommand { dismiss() }
        .popover(isPresented: Binding(get: { logText != nil }, set: { if !$0 { logText = nil } })) {
            ScrollView { Text(verbatim: logText ?? "").font(.caption.monospaced()).textSelection(.enabled).padding() }
                .frame(width: 360, height: 220)
        }
    }

    private var panelContents: some View {
        VStack(spacing: Space.md) {
            if model.locating {
                ProgressView().controlSize(.small)
            } else if model.installation == nil {
                PhIcon(.terminal, size: 28).foregroundStyle(TartkitTheme.secondaryText)
                Text("没找到 tart").font(.headline)
                HStack(spacing: Space.xs) {
                    Text(verbatim: Self.installCommand).font(.caption.monospaced()).textSelection(.enabled)
                    PanelIconButton(icon: .copy, title: "复制安装命令") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(Self.installCommand, forType: .string)
                    }
                }
                Button("已装在别处？在设置中指定", action: openSettings.callAsFunction)
                    .buttonStyle(FlatButtonStyle())
            } else if model.machines.isEmpty {
                PhIcon(.cube, size: 32).foregroundStyle(TartkitTheme.tertiaryText)
                Text("没有虚拟机").foregroundStyle(TartkitTheme.secondaryText)
                HStack {
                    Button("新建…") { model.openTransfer("create"); openWindow(id: "transfer") }
                    Button("拉取镜像…") { model.openTransfer("pull"); openWindow(id: "transfer") }
                }.buttonStyle(FlatButtonStyle())
            } else {
                items
            }
            if let error = model.errorMessage {
                Text(verbatim: error).font(.caption).textSelection(.enabled)
            }
            if model.installation?.needsUpgrade == true {
                Text("建议将 tart 升级到 2.41 或更新版本").font(.caption)
            }
        }
        .padding(model.machines.isEmpty ? Space.xl : Space.sm).frame(maxWidth: .infinity)
    }

    @ViewBuilder var items: some View {
        if isList {
            VStack(spacing: Space.xs) { rows }.scrollTargetLayout()
        } else {
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: Space.sm) { rows }.scrollTargetLayout()
        }
    }

    @ViewBuilder var rows: some View {
        ForEach(model.machines) { vm in
            let detail = model.details[vm.name]
            VMPanelItem(name: vm.name, os: detail?.os ?? "", state: vm.state, busy: model.busy.contains(vm.name),
                        failure: model.failures[vm.name], profile: model.profile(for: vm.name).name,
                        ip: model.ips[vm.name], resources: detail.map { String(localized: "\($0.cpu) 核 \(gigabytes($0.memoryMB)) GB") },
                        grid: !isList, selected: selection == vm.name, primary: { selection = vm.name; primary(vm) },
                        control: { selection = vm.name; Task { if vm.running { await model.stop(vm) } else { await model.start(vm) } } })
                .contextMenu {
                    Menu("用启动配置启动") {
                        ForEach(model.store?.vms[vm.name]?.profiles ?? [model.profile(for: vm.name)]) { p in
                            Button(p.userFacingName) { Task { await model.start(vm, profile: p) } }
                        }
                    }.disabled(vm.running)
                    Button("停止") { Task { await model.stop(vm) } }.disabled(!vm.running)
                    Button("强制停止") { Task { await model.stop(vm, force: true) } }.disabled(!vm.running)
                    Button("挂起") { Task { await model.stop(vm, suspend: true) } }
                        .disabled(model.processes[vm.name]?.suspendable != true)
                        .help("需用可挂起配置启动")
                    Divider()
                    Button("复制 IP") { if let ip = model.ips[vm.name] { AppConnections.copy(ip) } }.disabled(model.ips[vm.name] == nil)
                    Button("SSH 连接") {
                        if let ip = model.ips[vm.name] { model.perform { try AppConnections.ssh(user: model.store?.vms[vm.name]?.sshUser ?? "admin", ip: ip) } }
                    }.disabled(model.ips[vm.name] == nil)
                    Button("屏幕共享连接") {
                        if let ip = model.ips[vm.name] { model.perform { try AppConnections.screenSharing(ip: ip) } }
                    }.disabled(model.ips[vm.name] == nil)
                    Divider()
                    Button("在管理窗口中打开") { model.selected = vm.name; openWindow(id: "manager") }
                    Button("编辑启动配置…") { model.selected = vm.name; model.editProfile(vm.name, profile:model.profile(for:vm.name),temporary:false); openWindow(id: "profile") }
                }
                .transition(.vmPanelItem(reduceMotion: reduceMotion))
        }
    }

    func primary(_ vm: VM) {
        guard !model.busy.contains(vm.name) else { return }
        if let failure = model.failures[vm.name] { logText = failure }
        else if vm.running { model.activate(vm) }
        else { Task { await model.start(vm) } }
    }

    static let installCommand = "brew install cirruslabs/cli/tart"
}

struct SettingsContent: View {
    @Binding var path: String
    var body: some View {
        Form {
            TextField("tart 可执行文件", text: $path, prompt: Text("自动查找"))
                .textFieldStyle(.roundedBorder)
        }
        .padding(Space.margin).frame(width: 460)
        .background(TartkitTheme.background)
    }
}
