import SwiftUI
import TartCore

struct PanelIconButton: View {
    var icon: SolarIconName
    var title: LocalizedStringKey
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            SolarIcon(icon, size: 16)
                .frame(width: 28, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .pointerStyle(.link)
        .help(Text(title))
        .accessibilityLabel(Text(title))
    }
}

@MainActor
enum PanelWindowRouting {
    static func open(_ id: String, closesOnOpen: Bool, present: (String) -> Void,
                     activate: () -> Void, dismiss: () -> Void) {
        present(id)
        guard closesOnOpen else { return }
        activate()
        dismiss()
    }
}

struct PanelView: View {
    var model: AppModel
    var closesOnOpen = false
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("listLayout") var list = false
    @State private var watcher = UUID()
    @State private var selection: String?
    @State private var keyboardNavigating = false
    @FocusState private var focusedVM: String?
    @State private var visibleNames: Set<String>?
    @State private var logText: String?
    var offline = false
    var layoutOverride: Bool?
    var isList: Bool { layoutOverride ?? list }

    private var selectedVM: VM? {
        guard let selection, visibleNames?.contains(selection) != false else { return nil }
        return model.machines.first { $0.name == selection }
    }

    private func gigabytes(_ megabytes: Int) -> String {
        (Double(megabytes) / 1024).formatted(.number.locale(locale).precision(.fractionLength(0...10)))
    }

    var body: some View {
        VStack(spacing: 0) {
            panelHeader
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
            TartkitSeparator()
            panelFooter
        }
        .frame(width: 380)
        .frame(maxHeight: 560)
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(TartkitTheme.primaryText)
        .background(TartkitTheme.background)
        .animation(reduceMotion ? nil : VMPanelMotion.animation, value: model.machines)
        .background(PanelKeyboardAnchor(handle: initialKey))
        .onAppear {
            if !offline {
                selection = nil
                keyboardNavigating = false
                model.panelVisible = true
                model.watch(watcher)
            }
        }
        .onDisappear {
            focusedVM = nil
            if !offline { model.panelVisible = false; model.unwatch(watcher) }
        }
        .onChange(of: focusedVM) { _, name in
            if let name {
                selection = name
                if NSApp.currentEvent?.type == .keyDown { keyboardNavigating = true }
            } else {
                keyboardNavigating = false
            }
        }
        .onKeyPress(.upArrow) { navigate(by: -(isList ? 1 : Self.columnCount)) }
        .onKeyPress(.downArrow) { navigate(by: isList ? 1 : Self.columnCount) }
        .onKeyPress(.leftArrow) { isList ? .ignored : navigate(by: -1) }
        .onKeyPress(.rightArrow) { isList ? .ignored : navigate(by: 1) }
        .focusedSceneValue(\.targetVM, selectedVM?.name)
        .onChange(of: model.machines.map(\.name)) { _, names in
            if let selection, !names.contains(selection) { self.selection = nil }
        }
        .onChange(of:selection) { _, name in if let name { model.selected = name } }
        .onKeyPress(.return) {
            guard let vm = selectedVM, focusedVM == vm.name else { return .ignored }
            primary(vm)
            return .handled
        }
        .onKeyPress(.escape) { dismiss(); return .handled }
        .popover(isPresented: Binding(get: { logText != nil }, set: { if !$0 { logText = nil } })) {
            ScrollView { Text(verbatim: logText ?? "").font(.caption.monospaced()).textSelection(.enabled).padding() }
                .frame(width: 360, height: 220)
        }
    }

    private func open(_ id: String) {
        PanelWindowRouting.open(id, closesOnOpen: closesOnOpen, present: { target in
            if target == "settings" { openSettings() }
            else { openWindow(id: target) }
        }, activate: {
            NSApplication.shared.activate(ignoringOtherApps: true)
        }, dismiss: { dismiss() })
    }

    private func openTransfer(_ kind: String) {
        model.openTransfer(kind)
        open("transfer")
    }

    private func navigate(by offset: Int) -> KeyPress.Result {
        let names = model.machines.map(\.name)
        let next: String?
        if let current = selectedVM, let index = names.firstIndex(of: current.name) {
            next = names[min(max(0, index + offset), names.count - 1)]
        } else {
            next = names.first { visibleNames?.contains($0) != false }
        }
        guard let next else { return .ignored }
        selection = next
        keyboardNavigating = true
        focusedVM = next
        return .handled
    }

    // 初次打开先让没有焦点环的接收器处理按键，移动后交给具体的一台虚拟机。
    private func initialKey(_ code: UInt16) -> Bool {
        switch code {
        case 126: return navigate(by: -(isList ? 1 : Self.columnCount)) == .handled
        case 125: return navigate(by: isList ? 1 : Self.columnCount) == .handled
        case 123: return !isList && navigate(by: -1) == .handled
        case 124: return !isList && navigate(by: 1) == .handled
        case 36, 76:
            guard let vm = selectedVM else { return false }
            primary(vm)
        case 53: dismiss()
        default: return false
        }
        return true
    }

    private static let columnCount = 3

    private var panelHeader: some View {
        HStack(spacing: Space.sm) {
            TartkitAppIcon(size: 20).clipShape(.rect(cornerRadius: 5))
            Text(verbatim: "Tartkit").font(.system(size: 14, weight: .semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
            if model.installation != nil {
                HStack(spacing: 2) {
                    layoutButton(listLayout: false, icon: .grid, title: "卡片视图")
                    layoutButton(listLayout: true, icon: .list, title: "列表视图")
                }
                .padding(2)
                .background(TartkitTheme.surface, in: .rect(cornerRadius: 7))
                .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(TartkitTheme.border, lineWidth: 0.5) }

                Button { openTransfer("create") } label: {
                    SolarIcon(.plus, size: 15)
                        .foregroundStyle(TartkitTheme.actionText)
                        .frame(width: 26, height: 26)
                        .background(TartkitTheme.accent, in: .rect(cornerRadius: 7))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).pointerStyle(.link)
                .help("新建虚拟机").accessibilityLabel("新建虚拟机")
            }
        }
        .padding(.horizontal, Space.lg).padding(.top, Space.md).padding(.bottom, 10)
    }

    private func layoutButton(listLayout: Bool, icon: SolarIconName, title: LocalizedStringKey) -> some View {
        let active = isList == listLayout
        return Button { list = listLayout } label: {
            SolarIcon(icon, size: 13)
                .foregroundStyle(active ? TartkitTheme.primaryText : TartkitTheme.tertiaryText)
                .frame(width: 26, height: 22)
                .background(active ? TartkitTheme.segmentSelected : .clear, in: .rect(cornerRadius: 5))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).pointerStyle(.link)
        .help(Text(title)).accessibilityLabel(Text(title))
        .accessibilityAddTraits(active ? .isSelected : [])
    }

    private var panelFooter: some View {
        HStack(spacing: 2) {
            Text(verbatim: "Tartkit \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0")")
                .font(.system(size: 11)).monospacedDigit().foregroundStyle(TartkitTheme.tertiaryText)
                .padding(.leading, Space.xs)
            Spacer(minLength: Space.xs)
            Button { open("settings") } label: { SolarIcon(.gear, size: 16) }
                .help("设置").accessibilityLabel("设置")
            Button { NSApp.terminate(nil) } label: { SolarIcon(.power, size: 16) }
                .help("退出").accessibilityLabel("退出")
        }
        .buttonStyle(FlatIconButtonStyle())
        .padding(.horizontal, Space.md).padding(.top, 6).padding(.bottom, Space.sm)
    }

    private var panelContents: some View {
        VStack(spacing: Space.sm) {
            if model.locating {
                ProgressView().controlSize(.small).padding(Space.lg)
            } else if model.installation == nil {
                TartkitPanelBanner(title: "没找到 tart", message: Self.installCommand, warning: true, messageIsCommand: true) {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Space.sm) { installationActions }
                        VStack(alignment: .leading, spacing: Space.sm) { installationActions }
                    }
                    .padding(.top, Space.xs)
                }
            } else if model.machines.isEmpty {
                VStack(spacing: Space.sm) {
                    SolarIcon(.cube, size: 30)
                        .foregroundStyle(TartkitTheme.locationColor("blue"))
                        .frame(width: 54, height: 54)
                        .background(TartkitTheme.surface, in: .rect(cornerRadius: Radius.card))
                    Text("没有虚拟机").font(.system(size: 15, weight: .semibold))
                    Text("在终端创建的本地虚拟机也会显示在这里。")
                        .font(.system(size: 11.5)).foregroundStyle(TartkitTheme.secondaryText)
                        .multilineTextAlignment(.center)
                    HStack(spacing: Space.sm) {
                        Button("新建…") { openTransfer("create") }
                            .buttonStyle(FlatButtonStyle(prominent: true))
                        Button("拉取镜像…") { openTransfer("pull") }
                            .buttonStyle(FlatButtonStyle())
                    }
                    .padding(.top, Space.xs)
                }
                .padding(.vertical, Space.xxl)
            } else {
                ForEach(model.machines.filter { model.failures[$0.name] != nil }) { vm in
                    if let failure = model.failures[vm.name] {
                        TartkitPanelBanner(title: "\(vm.name) 启动失败",
                                           message: String(failure.prefix { !$0.isNewline })) {
                            Button("查看日志") { logText = failure }
                                .buttonStyle(FlatButtonStyle()).padding(.top, Space.xs)
                        }
                    }
                }
                items
            }
            if let error = model.errorMessage {
                Text(verbatim: error).font(.caption).textSelection(.enabled)
            }
            if model.installation?.needsUpgrade == true {
                Text("建议将 tart 升级到 2.41 或更新版本").font(.caption)
            }
        }
        .padding(.horizontal, Space.lg).padding(.bottom, Space.md).frame(maxWidth: .infinity)
    }

    @ViewBuilder private var installationActions: some View {
        Button("复制安装命令") { AppConnections.copy(Self.installCommand) }
            .buttonStyle(FlatButtonStyle(prominent: true))
        Button("已装在别处？在设置中指定") { open("settings") }
            .buttonStyle(FlatButtonStyle())
    }

    @ViewBuilder var items: some View {
        if isList {
            VStack(spacing: 0) { rows }
                .scrollTargetLayout()
                .padding(Space.xs)
                .background(TartkitTheme.surface, in: .rect(cornerRadius: Radius.card))
                .overlay { RoundedRectangle(cornerRadius: Radius.card).strokeBorder(TartkitTheme.border, lineWidth: 0.5) }
        } else {
            VMCardGrid(columns: Self.columnCount) { rows }.scrollTargetLayout()
        }
    }

    @ViewBuilder var rows: some View {
        ForEach(model.machines) { vm in
            let detail = model.details[vm.name]
            VMPanelItem(name: vm.name, iconName: model.systemIconName(for: vm.name), state: vm.state, busy: model.busy.contains(vm.name),
                        failure: model.failures[vm.name],
                        ip: model.ips[vm.name], resources: detail.map { String(localized: "\($0.cpu) 核 \(gigabytes($0.memoryMB)) GB") },
                        grid: !isList, selected: selection == vm.name, keyboardFocused: keyboardNavigating && focusedVM == vm.name,
                        rowFocus: $focusedVM, showsDivider: vm.name != model.machines.first?.name,
                        primary: { keyboardNavigating = false; selection = vm.name; primary(vm) },
                        control: { keyboardNavigating = false; selection = vm.name; Task { if vm.running { await model.stop(vm) } else { await model.start(vm) } } })
                .contextMenu {
                    let groups = PanelVMAction.groups(state: vm.state, busy: model.busy.contains(vm.name),
                        hasAddress: model.ips[vm.name] != nil, canSuspend: model.processes[vm.name]?.suspendable == true)
                    ForEach(Array(groups.enumerated()), id: \.offset) { index, group in
                        if index > 0 { Divider() }
                        ForEach(group, id: \.self) { action in vmMenuAction(action, vm: vm) }
                    }
                }
                .transition(.vmPanelItem(reduceMotion: reduceMotion))
        }
    }

    @ViewBuilder private func vmMenuAction(_ action: PanelVMAction, vm: VM) -> some View {
        switch action {
        case .start, .resume:
            TartkitMenuAction(action == .start ? "启动" : "恢复", icon: .play) {
                keyboardNavigating = false
                selection = vm.name
                Task { await model.start(vm) }
            }
        case .temporary:
            TartkitMenuAction("用临时设置启动…", icon: .tuning) {
                model.selected = vm.name
                model.editProfile(vm.name, temporary: true)
                open("profile")
            }
        case .stop:
            TartkitMenuAction("停止", icon: .stop) { Task { await model.stop(vm) } }
        case .forceStop:
            TartkitMenuAction("强制停止", icon: .forceStop) { Task { await model.stop(vm, force: true) } }
        case .suspend:
            TartkitMenuAction("挂起", icon: .pause) { Task { await model.stop(vm, suspend: true) } }
        case .copyIP:
            TartkitMenuAction("复制 IP 地址", icon: .copy) {
                if let ip = model.ips[vm.name] { AppConnections.copy(ip) }
            }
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
        case .manager:
            TartkitMenuAction("在管理窗口中显示", icon: .appWindow) { model.selected = vm.name; open("manager") }
        case .settings:
            TartkitMenuAction("设置…", icon: .gear) {
                model.selected = vm.name
                model.editProfile(vm.name, temporary: false)
                open("profile")
            }
        case .rename:
            TartkitMenuAction("重命名…", icon: .rename) {
                if model.requestManagerNameEdit(vm.name, renaming: true) { open("manager") }
            }
        case .delete:
            TartkitMenuAction("删除…", icon: .trash, role: .destructive) {
                if model.requestManagerNameEdit(vm.name, renaming: false) { open("manager") }
            }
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

enum PanelVMAction: Hashable {
    case start, temporary, resume, stop, forceStop, suspend, copyIP, ssh, screenSharing, manager, settings, rename, delete

    static func groups(state: VMState, busy: Bool, hasAddress: Bool, canSuspend: Bool) -> [[Self]] {
        let power: [Self]
        if busy {
            power = []
        } else {
            switch state {
            case .stopped: power = [.start, .temporary]
            case .running: power = canSuspend ? [.stop, .forceStop, .suspend] : [.stop, .forceStop]
            case .suspended: power = [.resume]
            }
        }
        let connections: [Self] = state == .running && hasAddress ? [.copyIP, .ssh, .screenSharing] : []
        // 重命名和删除都要求虚拟机已停止或挂起，和管理窗口一致。
        let editable = state != .running && !busy
        let manage: [Self] = editable ? [.manager, .settings, .rename] : [.manager, .settings]
        return [power, connections, manage, editable ? [.delete] : []].filter { !$0.isEmpty }
    }
}

struct PanelKeyboardAnchor: NSViewRepresentable {
    let handle: (UInt16) -> Bool

    func makeNSView(context: Context) -> KeyView { KeyView() }
    func updateNSView(_ view: KeyView, context: Context) { view.handle = handle }

    final class KeyView: NSView {
        var handle: ((UInt16) -> Bool)?
        override var acceptsFirstResponder: Bool { true }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window, self.window === window else { return }
                window.makeFirstResponder(self)
            }
        }

        override func keyDown(with event: NSEvent) {
            if event.modifierFlags.intersection([.command, .control, .option]).isEmpty {
                if handle?(event.keyCode) == true { return }
                if event.keyCode == 48 {
                    if event.modifierFlags.contains(.shift) { window?.selectPreviousKeyView(self) }
                    else { window?.selectNextKeyView(self) }
                    return
                }
            }
            super.keyDown(with: event)
        }
    }
}

// 先按实际列宽测量卡片，再将同一行排到最高卡片的高度。
private struct VMCardGrid: Layout {
    let columns: Int

    private func metrics(width: CGFloat, subviews: Subviews) -> (cellWidth: CGFloat, heights: [CGFloat]) {
        let cellWidth = max(0, (width - Space.sm * CGFloat(columns - 1)) / CGFloat(columns))
        let proposal = ProposedViewSize(width: cellWidth, height: nil)
        let heights = stride(from: 0, to: subviews.count, by: columns).map { first in
            subviews[first..<min(first + columns, subviews.count)].map { $0.sizeThatFits(proposal).height }.max() ?? 0
        }
        return (cellWidth, heights)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 380 - 2 * Space.lg
        let (_, heights) = metrics(width: width, subviews: subviews)
        return CGSize(width: width, height: heights.reduce(0, +) + CGFloat(max(0, heights.count - 1)) * Space.sm)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (cellWidth, heights) = metrics(width: bounds.width, subviews: subviews)
        var y = bounds.minY
        for (row, height) in heights.enumerated() {
            let origin = row * columns
            for column in 0..<min(columns, subviews.count - origin) {
                let x = bounds.minX + CGFloat(column) * (cellWidth + Space.sm)
                subviews[origin + column].place(at: .init(x: x, y: y), anchor: .topLeading,
                                                proposal: .init(width: cellWidth, height: height))
            }
            y += height + Space.sm
        }
    }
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

#if DEBUG
private extension PanelView {
    init(model: AppModel, list: Bool, selected: String?, keyboard: Bool) {
        self.init(model: model, closesOnOpen: false, offline: true, layoutOverride: list)
        _selection = State(initialValue: selected)
        _keyboardNavigating = State(initialValue: keyboard)
    }
}

@MainActor
enum AlignPanelPreview {
    static func render() throws {
        let scratch = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: scratch) }
        func fixture(_ state: String, list: Bool) -> AnyView {
            let model = AppModel(profileFile: scratch.appending(path: state + ".json"))
            model.locating = false
            if state != "missing" {
                model.installation = TartInstallation(executable: URL(filePath: "/usr/bin/true"), version: "2.41.1")
            }
            if state == "grid" || state == "list" || state == "failed" {
                let examples: [(String, String, VMState)] = [
                    ("codeedge-sequoia", "darwin", .running), ("ubuntu-dev", "linux", .stopped),
                    ("sonoma-build", "darwin", .suspended), ("fedora-linux", "linux", .stopped),
                    ("macOS-test", "darwin", .stopped), ("debian-ci", "linux", .stopped),
                ]
                for (name, os, status) in examples.prefix(state == "grid" ? 6 : state == "list" ? 4 : 1) {
                    let actual: VMState = switch (state, name) {
                    case ("failed", _), ("grid", "codeedge-sequoia"): .stopped
                    case ("grid", "macOS-test"): .running
                    default: status
                    }
                    model.machines.append(.init(name: name, state: actual))
                    model.details[name] = VMDetail(os: os, cpu: 4, memoryMB: 8192, diskGB: 50, sizeGB: 29,
                        diskFormat: "raw", display: "1440x900pt", macAddress: "", state: actual)
                    if actual == .running { model.ips[name] = "192.168.64.3" }
                }
                if state == "list" { model.busy.insert("fedora-linux") }
                if state == "failed" { model.failures["codeedge-sequoia"] = "Error: image is in use" }
            }
            let selected = state == "grid" ? "ubuntu-dev" : state == "list" ? "sonoma-build" : nil
            return AnyView(PanelView(model: model, list: list, selected: selected, keyboard: list))
        }
        let grid = fixture("grid", list: false)
        let states = [fixture("list", list: true), fixture("failed", list: false),
                      fixture("empty", list: false), fixture("missing", list: false)]
        for dark in [false, true] {
            try AlignmentPreview.save(grid, name: "panel-grid", dark: dark)
            try AlignmentPreview.sheet(states, name: "panel-states", dark: dark)
        }
    }
}
#endif
