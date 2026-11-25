import SwiftUI
import TartCore

struct ManagerView: View {
    private struct NameEdit: Identifiable {
        let id = UUID()
        let renaming: Bool
        let targets: [String]
        let storage: URL
    }

    @Bindable var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.locale) private var locale
    @State private var page: String? = "vms"
    @State private var tab = "overview"
    @State private var watcher = UUID()
    @State private var nameEdit: NameEdit?
    @State private var input = ""
    @State private var batch = Set<String>()
    @State private var guest: VM?
    var offline = false
    var previewConfig: VMConfig?
    var active: VM? { model.machines.first { $0.name == model.selected } }
    var body: some View {
        NavigationSplitView {
            ScrollView {
                VStack(alignment:.leading,spacing:Space.xs) {
                    Text("虚拟机  \(model.machines.count)").font(.system(size: 11, weight: .semibold)).foregroundStyle(TartkitTheme.secondaryText)
                        .padding(.horizontal,Space.sm)
                    ForEach(model.machines) { vm in
                        sidebarRow("vm/" + vm.name, title:vm.name, icon: .cube, systemIcon: model.systemIconName(for: vm.name))
                    }
                    Text("管理").font(.system(size: 11, weight: .semibold)).foregroundStyle(TartkitTheme.secondaryText)
                        .padding(.horizontal, Space.sm).padding(.top, Space.md)
                    ForEach([("cache","镜像缓存（侧栏）",SolarIconName.download),("jobs","任务",.jobs),("storage","存储",.storage),("registry","仓库",.registry)],id:\.0) { item in
                        sidebarRow(item.0,title:NSLocalizedString(item.1,comment:""),icon:item.2, count:item.0 == "cache" ? model.images.count : item.0 == "jobs" ? model.jobs.jobs.filter { $0.state.isActive }.count : nil)

                    }
                }.padding(Space.sm)
            }
            .background(TartkitTheme.surface)
            .onChange(of: batch) { _, new in
                if let first = new.sorted().first {
                    if first.hasPrefix("vm/") {
                        page = "vms"
                        if new.count == 1 { model.selected = String(first.dropFirst(3)) }
                    } else { page = first }
                }
            }
            .navigationSplitViewColumnWidth(min: 160, ideal: 194, max: 270)
            .safeAreaInset(edge: .bottom) {
                if let version = model.installation?.version {
                    HStack { Circle().fill(TartkitTheme.statusGreen).frame(width: 6,height: 6); Text(verbatim: "tart " + version); Spacer() }
                        .font(.caption).padding(Space.md)
                }
            }
        } detail: {
            VStack(alignment: .leading, spacing: 0) {
                if batch.count > 1 && batch.allSatisfy({ $0.hasPrefix("vm/") }) {
                    TartkitFormSection {
                        HStack(spacing: Space.md) {
                            SolarIcon(.cube, size: 22).foregroundStyle(TartkitTheme.accent)
                            Text("已选择 \(batch.count) 台虚拟机").font(.headline)
                            Spacer()
                            Button("删除所选虚拟机…") { showNameEdit(renaming: false, targets: selectedTargets) }
                                .buttonStyle(FlatButtonStyle())
                                .disabled(model.machines.contains { batch.contains("vm/" + $0.name) && $0.running })
                        }
                    }
                } else if page == "jobs" {
                    JobsView(model:model)
                } else if page == "cache" {
                    CacheView(model:model)
                } else if page == "storage" {
                    StorageView(model:model)
                } else if page == "registry" {
                    RegistryView(model:model)
                } else if let vm = active {
                    header(vm)
                    TartkitSeparator().padding(.top, Space.md)
                    Picker("", selection: $tab) {
                        ForEach([("overview","概览"),("snapshots","快照"),("shares","共享目录"),("logs","日志")],id: \.0) { item in
                            Text(LocalizedStringKey(item.1)).tag(item.0)
                        }
                    }.labelsHidden().pickerStyle(.segmented).padding(.vertical, Space.lg)
                    Group {
                        switch tab {
                        case "logs": LogView(url: TartLog.runFile(name: vm.name, directory: model.runLogDirectory))
                        case "overview":
                            ScrollView {
                                OverviewView(model: model, vm: vm, configuration: previewConfig)
                            }
                        case "shares":
                            SharedDirectoryList(directories: model.profile(for: vm.name).dirs)
                        default: SnapshotsView(model:model,vm:vm)
                        }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    CommandBar(context: model.commandContext, arguments: model.profile(for: vm.name).runArguments(vm: vm.name, resuming: vm.state == .suspended))
                        .padding(.top, Space.md)
                } else {
                    Text("选择虚拟机").foregroundStyle(.secondary)
                }
            }
            .padding(page == "vms" ? Space.margin : 0).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(TartkitTheme.background)
        }
        .frame(minWidth: 760,minHeight: 490)
        .focusedSceneValue(\.targetVM, page == "vms" && batch.count == 1 ? active?.name : nil)
        .background(WindowPresence())
        .tint(TartkitTheme.accent)
        .tartImportDrop(model:model)
        .toolbar {
            Button("导入…") { transfer("import") }
            Button("拉取…") { transfer("pull") }
            Button("新建…") { transfer("create") }
        }
        .task {
            if !offline {
                await model.locate(UserDefaults.standard.string(forKey: "tartPath") ?? "")
                await model.refresh()
                model.watch(watcher)
            }
            if model.selected == nil { model.selected = model.machines.first?.name }
            if let name = model.selected { batch = ["vm/" + name] }
        }
        .onDisappear { if !offline { model.unwatch(watcher) } }
        .onChange(of:model.runLogDirectory) { _, _ in
            batch = []
            nameEdit = nil
            guest = nil
            input = ""
            tab = "overview"
            page = "vms"
        }
        .onChange(of: model.selected) { _, name in if let name { batch = ["vm/" + name]; page = "vms" } }
        .onChange(of: model.pendingManagerNameEdit, initial: true) { _, request in
            guard let request else { return }
            model.pendingManagerNameEdit = nil
            let name = request.name
            guard model.machines.contains(where: { $0.name == name && !$0.running }),
                  !model.busy.contains(name) else { return }
            model.selected = name
            batch = ["vm/" + name]
            page = "vms"
            showNameEdit(renaming: request.renaming, targets: [name])
        }
        .sheet(item: $guest) { vm in GuestCommandView(model: model, vm: vm) }
        .sheet(item: $nameEdit) { edit in editSheet(edit) }
        .alert("操作失败", isPresented: Binding(get:{model.errorMessage != nil},set:{ if !$0 {model.errorMessage = nil} })) {
            Button("好") {}
        } message: { Text(verbatim: model.errorMessage ?? "") }
    }

    func sidebarRow(_ id:String, title:String, icon:SolarIconName, systemIcon: String? = nil, count:Int? = nil) -> some View {
        Button {
            if id.hasPrefix("vm/"), NSEvent.modifierFlags.contains(.command), batch.allSatisfy({ $0.hasPrefix("vm/") }) {
                if batch.contains(id) { batch.remove(id) } else { batch.insert(id) }
            } else { batch = [id] }
        } label: {
            HStack(spacing: Space.sm) {
                if let systemIcon { SystemIcon(name: systemIcon, size: 18) }
                else { SolarIcon(icon, size: 18).foregroundStyle(TartkitTheme.secondaryText) }
                Text(verbatim: title).lineLimit(1).truncationMode(.middle).help(title)
                Spacer(minLength: Space.xs)
                if let count { Text(verbatim: String(count)).monospacedDigit().foregroundStyle(TartkitTheme.secondaryText) }
            }
            .font(.system(size: 13, weight: batch.contains(id) ? .medium : .regular))
            .padding(.horizontal, Space.sm)
            .frame(height: Space.section)
            .foregroundStyle(TartkitTheme.primaryText)
            .contentShape(Rectangle())
        }.buttonStyle(.plain).pointerStyle(.link)
            .background(batch.contains(id) ? TartkitTheme.selection : .clear,in:.rect(cornerRadius:Radius.control))
            .accessibilityAddTraits(batch.contains(id) ? .isSelected : [])
    }

    @ViewBuilder func header(_ vm: VM) -> some View {
        HStack {
            SystemIcon(name: model.systemIconName(for: vm.name), size: 38)
                .frame(width: 44, height: 44)
            VStack(alignment: .leading) {
                Text(verbatim: vm.name).font(.system(size: 19, weight: .semibold))
                    .lineLimit(1).truncationMode(.middle).help(vm.name)
                HStack(spacing: Space.xs) {
                    Circle().fill(vm.running ? TartkitTheme.statusGreen : vm.state == .suspended ? TartkitTheme.statusAmber : TartkitTheme.statusGrey).frame(width: 7,height: 7)
                    Text(vm.running ? "运行中" : vm.state == .suspended ? "已挂起" : "已停止")
                    Text(verbatim: "· " + (model.details[vm.name]?.os == "linux" ? "Linux" : "macOS") + " ·")
                    Text("上次使用 \(Self.lastUsed(vm.accessed, locale: locale))")
                }.font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            HStack(spacing: 0) {
                Button {
                    Task { if vm.running { await model.stop(vm) } else { await model.start(vm) } }
                } label: {
                    Text(vm.running ? "停止" : "启动")
                        .font(.body.weight(.medium))
                        .padding(.horizontal, Space.md).frame(height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                Rectangle().fill(TartkitTheme.actionText.opacity(0.4)).frame(width: 1, height: 18)
                Menu {
                    TartkitMenuAction("设置…", icon: .gear) {
                        model.editProfile(vm.name, temporary: false)
                        openWindow(id: "profile")
                    }
                    if vm.state == .stopped {
                        TartkitMenuAction("用临时设置启动…", icon: .tuning) {
                            model.editProfile(vm.name, temporary: true)
                            openWindow(id: "profile")
                        }
                    }
                } label: {
                    SolarIcon(.chevron, size: 13).frame(width: 28, height: 28).contentShape(Rectangle())
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden)
                .fixedSize().frame(width: 28, height: 28)
                .overlay {
                    TartkitTheme.accent.overlay {
                        SolarIcon(.chevron, size: 13).foregroundStyle(TartkitTheme.actionText)
                    }
                    .allowsHitTesting(false).accessibilityHidden(true)
                }
                .accessibilityLabel("启动选项")
            }
            .foregroundStyle(TartkitTheme.actionText)
            .background(TartkitTheme.accent)
            .clipShape(.rect(cornerRadius: Radius.control))
            .pointerStyle(.link)
            .disabled(model.busy.contains(vm.name))
            Menu {
                moreMenu(for: vm)
            } label: { SolarIcon(.more) }.menuIndicator(.hidden).fixedSize()
        }
    }

    enum MoreFileAction: Hashable {
        case clone, export, push, rename, reveal, delete
    }

    static func moreFileActions(state: VMState, busy: Bool, stacked: Bool) -> [MoreFileAction] {
        if busy { return [.reveal] }
        var actions: [MoreFileAction] = state == .stopped || !stacked ? [.clone, .export] : []
        if state != .running { actions += [.push, .rename] }
        actions.append(.reveal)
        if state != .running { actions.append(.delete) }
        return actions
    }

    @ViewBuilder private func moreMenu(for vm: VM) -> some View {
        let overview = OverviewActions(model: model, vm: vm) { guest = vm }
        if !overview.actions.isEmpty {
            overview
            Divider()
        }
        let directory = model.home.appending(path: "vms").appending(component: vm.name)
        let busy = model.busy.contains(vm.name)
        // Tart 要求堆叠盘先停止再克隆或导出，普通磁盘可直接操作。
        let stacked = vm.state != .stopped && !busy &&
            FileManager.default.fileExists(atPath: directory.appending(component: "overlay.asif").path) &&
            FileManager.default.fileExists(atPath: directory.appending(component: "manifest.json").path)
        ForEach(Self.moreFileActions(state: vm.state, busy: busy, stacked: stacked), id: \.self) { action in
            switch action {
            case .clone: TartkitMenuAction("克隆…", icon: .copy) { transfer("clone") }
            case .export: TartkitMenuAction("导出…", icon: .upload) { transfer("export") }
            case .push: TartkitMenuAction("推送…", icon: .upload) { transfer("push") }
            case .rename:
                TartkitMenuAction("重命名…", icon: .rename) { showNameEdit(renaming: true, targets: [vm.name]) }
            case .reveal:
                TartkitMenuAction("在 Finder 中显示", icon: .folder) {
                    NSWorkspace.shared.activateFileViewerSelecting([directory])
                }
            case .delete:
                TartkitMenuAction("删除…", icon: .trash, role: .destructive) {
                    showNameEdit(renaming: false, targets: [vm.name])
                }
            }
        }
    }

    static func lastUsed(_ accessed: Date, now: Date = .now, locale: Locale) -> String {
        let past = min(accessed, now)
        guard now.timeIntervalSince(past) >= 60 else { return String(localized: "刚刚", locale: locale) }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = locale
        formatter.dateTimeStyle = .numeric
        return formatter.localizedString(for: past, relativeTo: now)
    }

    private var selectedTargets: [String] { batch.filter { $0.hasPrefix("vm/") }.map { String($0.dropFirst(3)) }.sorted() }

    private func showNameEdit(renaming: Bool, targets: [String]) {
        input = renaming ? targets.first ?? "" : ""
        nameEdit = NameEdit(renaming: renaming, targets: targets, storage: model.runLogDirectory)
    }

    private func editSheet(_ edit: NameEdit) -> some View {
        VMNameConfirmation(renaming: edit.renaming, targets: edit.targets, input: $input,
                           context: model.commandContext, cancel: { nameEdit = nil }) {
            let new = input
            nameEdit = nil
            model.perform {
                guard edit.storage == model.runLogDirectory, let client = model.client,
                      let first = edit.targets.first, let store = model.store else { return }
                for name in edit.targets where try await client.get(name).running {
                    throw NSError(domain:"Tartkit", code:2, userInfo:[NSLocalizedDescriptionKey:String(localized:"请先停止虚拟机") + " · " + name])
                }
                if edit.renaming {
                    guard store.vms[new] == nil else { throw NSError(domain:"Tartkit",code:2,userInfo:[NSLocalizedDescriptionKey:String(localized:"该名称已有保存的虚拟机设置")]) }
                    try await client.rename(first,to:new); try store.renameVM(first,to:new); model.selected = new
                    // 已打开的设置窗口和启动失败标记跟着改名；改名期间换了存储位置就不动。
                    if edit.storage == model.runLogDirectory {
                        if model.editorVM == first { model.editorVM = new }
                        if let failure = model.failures.removeValue(forKey: first) { model.failures[new] = failure }
                    }
                } else {
                    for name in edit.targets {
                        try await client.delete([name])
                        do { try store.removeVM(name) } catch { await model.refresh(); throw error }
                        await model.refresh()
                    }
                    model.selected = nil
                }
                await model.refresh()
            }
        }
    }

    func transfer(_ kind: String) { model.openTransfer(kind); openWindow(id:"transfer") }
}

struct VMNameConfirmation: View {
    let renaming: Bool
    let targets: [String]
    @Binding var input: String
    let context: TartCommandContext
    let cancel: () -> Void
    let approve: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            EditorHeading(icon: renaming ? .rename : .trash, title: renaming ? "重命名虚拟机" : "删除虚拟机",
                          subtitle: renaming ? targets.first : nil, color: renaming ? TartkitTheme.accent : TartkitTheme.error)
            EditorFormBody {
                TartkitFormSection {
                    if !renaming {
                        VStack(alignment: .leading, spacing: Space.sm) {
                            Text("输入下列名称确认删除，每行一个。").font(.callout).foregroundStyle(TartkitTheme.secondaryText)
                            Text(verbatim: targets.joined(separator: "\n")).textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    TartkitFormRow(renaming ? "新名称" : "确认名称") {
                        TextField(renaming ? "新名称" : "确认名称", text: $input, axis: .vertical)
                            .textFieldStyle(.plain).lineLimit(1...5).padding(.horizontal, 10).padding(.vertical, 6)
                            .background(TartkitTheme.field, in: .rect(cornerRadius: Radius.control))
                            .overlay { RoundedRectangle(cornerRadius: Radius.control).strokeBorder(TartkitTheme.border, lineWidth: 0.5) }
                    }
                }
                if let name = targets.first {
                    CommandBar(context: context, arguments: renaming ? ["rename", name, input] : ["delete"] + targets)
                }
            }
            EditorActionBar(onCancel: cancel) {
                Spacer()
                Button(role: renaming ? nil : .destructive, action: approve) {
                    Label { Text(renaming ? "重命名" : "删除") } icon: { SolarIcon(renaming ? .rename : .trash, size: 14) }
                }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(FlatButtonStyle(prominent: true))
                    .disabled(renaming ? input.isEmpty || input == targets.first : input.components(separatedBy: "\n").sorted() != targets)
            }
        }.frame(width: 490).frame(maxHeight: 680).fixedSize(horizontal: false, vertical: true)
            .background(TartkitTheme.background)
    }
}

struct CommandBar: View {
    let context: TartCommandContext
    var arguments: [String]
    var body: some View {
        OverviewCommandLine(context: context, arguments: arguments)
    }
}

struct SharedDirectoryList: View {
    let directories: [Profile.Directory]
    var body: some View {
        ScrollView {
            TartkitFormSection(title: "共享目录") {
                if directories.isEmpty { Text("没有共享目录").foregroundStyle(TartkitTheme.secondaryText) }
                ForEach(directories) { dir in
                    HStack(spacing: Space.md) {
                        SolarIcon(.folder).foregroundStyle(TartkitTheme.locationColor("blue"))
                        Text(verbatim: dir.path).textSelection(.enabled)
                    }
                }
            }
        }
    }
}

struct LogView: View {
    let url: URL
    @State private var text: String

    init(url: URL, initialText: String = "") {
        self.url = url
        _text = State(initialValue: initialText)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            TartkitFormSection(title: "运行日志") {
                HStack {
                    Text(verbatim: url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("在 Finder 中显示") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                        .buttonStyle(FlatButtonStyle())
                }
                ScrollView {
                    Text(verbatim: text).font(.system(.callout, design: .monospaced))
                        .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                }.frame(maxHeight: .infinity)
            }
        }.task(id:url) {
            while !Task.isCancelled {
                do { text = try String(contentsOf:url,encoding:.utf8) }
                catch let e as CocoaError where e.code == .fileReadNoSuchFile { text = String(localized:"暂无启动日志") }
                catch { text = error.localizedDescription }
                do { try await Task.sleep(for:.seconds(2)) } catch { break }
            }
        }
    }
}

struct WindowPresence: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { WindowObserver() }
    func updateNSView(_ view: NSView, context: Context) {}
    final class WindowObserver: NSView {
        private var observer: NSObjectProtocol?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, observer == nil, !CommandLine.arguments.contains(where: { $0.hasPrefix("--render") }) else { return }
            NSApp.setActivationPolicy(.regular)
            observer = NotificationCenter.default.addObserver(forName:NSWindow.willCloseNotification,object:window,queue:.main) { _ in
                Task { @MainActor in NSApp.setActivationPolicy(.accessory) }
            }
        }
        isolated deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }
    }
}
