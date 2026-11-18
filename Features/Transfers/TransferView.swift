import AppKit
import SwiftUI
import TartCore
import UniformTypeIdentifiers

extension TransferKind {
    var title: LocalizedStringKey {
        switch self {
        case .create: "新建虚拟机"
        case .clone: "克隆虚拟机"
        case .pull: "拉取镜像"
        case .push: "推送镜像"
        case .import: "导入虚拟机"
        case .export: "导出虚拟机"
        }
    }

    var icon: PhIconName {
        switch self {
        case .create: .cube
        case .clone: .copy
        case .pull: .download
        case .push: .upload
        case .import, .export: .folder
        }
    }

    var verb: LocalizedStringKey {
        switch self {
        case .create: "新建"
        case .clone: "克隆"
        case .pull: "拉取"
        case .push: "推送"
        case .import: "导入"
        case .export: "导出"
        }
    }
}

struct TransferView: View {
    let model: AppModel
    var previewDraft: TransferDraft?
    var advanced: Bool?

    var body: some View {
        Group {
            if model.transfer == "create" && previewDraft == nil {
                CreateWizard(model: model)
            } else {
                let kind = TransferKind(rawValue: model.transfer) ?? .create
                let vm = [.push, .export, .clone].contains(kind) ? model.selected ?? model.machines.first?.name : nil
                let initial = previewDraft ?? TransferDraft(kind: kind, vm: vm, file: kind == .import ? model.importURL : nil)
                TransferForm(model: model, initial: initial, advanced: advanced,
                             creationSource: initial.kind == .create ? .latest : nil)
            }
        }.id(model.transferRequest)
    }
}

struct TransferForm: View {
    let model: AppModel
    let creationSource: CreateSource?
    var goBack: ((TransferDraft, TemplateFlavor) -> Void)?
    let onHeightChange: ((CGFloat) -> Void)?
    @State private var flavor: TemplateFlavor
    @State private var draft: TransferDraft
    @State private var advanced: Bool
    @State private var attempted = false
    @State private var measuredFormHeight: CGFloat = 0
    @AppStorage("pruneLimit") private var inheritedPruneLimit = 100
    @Environment(\.dismissWindow) private var dismissWindow

    init(model: AppModel, initial: TransferDraft, advanced: Bool? = nil, creationSource: CreateSource? = nil,
         flavor: TemplateFlavor = .base, onHeightChange: ((CGFloat) -> Void)? = nil,
         goBack: ((TransferDraft, TemplateFlavor) -> Void)? = nil) {
        self.model = model
        self.creationSource = creationSource
        self.goBack = goBack
        self.onHeightChange = onHeightChange
        _draft = State(initialValue: initial)
        _flavor = State(initialValue: flavor)
        _advanced = State(initialValue: advanced ?? (initial.kind == .clone && (creationSource == nil || creationSource == .customImage)))
    }

    private var namePool: Set<String> {
        Set((model.machines + model.snapshots).map(\.name)).union(model.jobs.reservedNames(in: model.home))
    }

    var body: some View {
        let hasMeasuredForm = measuredFormHeight > 0
        let issue = draft.issue(existingVMs: Set((model.machines + model.snapshots).map(\.name)),
                                linuxVMs: Set(model.details.keys.filter { model.details[$0]?.os.lowercased() == "linux" }),
                                reservedNames: model.jobs.reservedNames(in: model.home))
        let request = draft.request(environment: model.environment)
        let commands = draft.formCommands(in: model.commandContext, environment: model.environment, namePlaceholder: String(localized: "<名称>"))
        VStack(alignment: .leading, spacing: 0) {
            WindowHeading(icon: creationSource?.icon ?? draft.kind.icon,
                          title: creationSource == nil ? draft.kind.title : "新建虚拟机",
                          subtitle: creationSource?.detailTitle ?? subtitle, color: creationSource?.color ?? headingColor)
            if goBack != nil {
                ScrollView {
                    formContent(commands: commands)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { measuredFormHeight = $0 }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(idealHeight: measuredFormHeight)
            } else {
                ViewThatFits(in: .vertical) {
                    formContent(commands: commands).fixedSize(horizontal: false, vertical: true)
                    ScrollView { formContent(commands: commands) }.frame(height: formHeightLimit)
                }
                .frame(maxHeight: formHeightLimit)
            }
            TartkitActionBar {
                if let goBack { Button("上一步") { goBack(draft, flavor) } }
                if model.installation == nil {
                    Text("没找到 tart").font(.caption).foregroundStyle(TartkitTheme.error)
                } else if attempted || creationSource != nil, let issue {
                    Text(LocalizedStringKey(issue)).font(.caption).foregroundStyle(TartkitTheme.error)
                }
                Spacer(minLength: Space.sm)
                Button("取消") { dismissWindow(id: "transfer") }
                    .keyboardShortcut(.cancelAction)
                Button(creationSource == nil ? draft.kind.verb : "新建", role: draft.kind == .clone && draft.overwrite ? .destructive : nil) {
                    attempted = true
                    guard issue == nil, let installation = model.installation else { return }
                    model.submitTransfer(draft, request: request, installation: installation)
                    dismissWindow(id: "transfer")
                }
                .buttonStyle(FlatButtonStyle(prominent: true)).keyboardShortcut(.defaultAction)
                .disabled(model.installation == nil || (creationSource != nil && issue != nil))
            }
        }
        .font(.system(size: 13))
        .background(TartkitTheme.background)
        .foregroundStyle(TartkitTheme.primaryText)
        .tint(TartkitTheme.accent)
        .frame(minWidth: goBack == nil ? 500 : 576, idealWidth: 576, maxWidth: goBack == nil ? 720 : 576)
        .frame(maxHeight: goBack == nil ? nil : 680)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat?.self) { geometry in
            hasMeasuredForm ? geometry.size.height : nil
        } action: { height in
            if let height { onHeightChange?(height) }
        }
    }

    private var formHeightLimit: CGFloat {
        // 窗口按表单收放；表单超过屏幕时，只滚动标题与操作栏之间的内容。
        (NSScreen.main?.visibleFrame.height ?? 900) - 172
    }

    private var headingColor: Color {
        switch draft.kind {
        case .create: TartkitTheme.locationColor(draft.linux ? "orange" : "blue")
        case .clone: TartkitTheme.locationColor("blue")
        case .pull, .push: TartkitTheme.locationColor("teal")
        case .import, .export: TartkitTheme.locationColor("purple")
        }
    }

    private var subtitle: String? {
        switch draft.kind {
        case .create: draft.linux ? "Linux · ARM64" : "macOS · IPSW"
        case .clone where draft.overwrite: String(localized: "同名虚拟机的磁盘和配置会被替换。")
        case .pull: String(localized: "镜像将保存在本机缓存中。")
        default: nil
        }
    }

    private func formContent(commands: (preview: String, copy: String)) -> some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            if let creationSource {
                TartkitFormSection(title: "基本信息") {
                    row("名称") { TextField("", text: $draft.name).tartkitField().accessibilityLabel("虚拟机名称") }
                    if case .macOS = creationSource { flavorPicker(creationSource) }
                }
                if draft.kind == .create {
                    TartkitFormSection(title: "安装与磁盘") { createDiskFields }
                } else if creationSource == .customImage {
                    TartkitFormSection(title: "远程镜像") {
                        row("镜像地址") { TextField("主机/仓库:标签", text: $draft.source).tartkitField() }
                    }
                }
            } else {
                TartkitFormSection(title: "基本信息") { transferFields }
            }
            if [.clone, .pull, .push].contains(draft.kind) && (creationSource == nil || creationSource == .customImage) {
                TartkitFormSection {
                    Button { advanced.toggle() } label: {
                        HStack(spacing: Space.sm) {
                            PhIcon(.chevron, size: 13).rotationEffect(.degrees(advanced ? 0 : -90))
                            Text("高级").font(.system(size: 13, weight: .medium))
                            Spacer(minLength: 0)
                        }.contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).pointerStyle(.link)
                    .accessibilityValue(advanced ? Text("已展开") : Text("已收起"))
                    if advanced { advancedFields }
                }
            }
            TartkitFormSection(title: "命令预览") {
                TransferCommandLine(preview: commands.preview, replay: commands.copy)
            }
        }
        .padding(.horizontal, Space.xxl).padding(.vertical, Space.lg)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func flavorPicker(_ source: CreateSource) -> some View {
        row("种类") {
            Picker("种类", selection: Binding(get: { flavor }, set: { value in
                let defaultName = source.draft(flavor: flavor, existing: namePool).name
                let replacement = source.draft(flavor: value, existing: namePool)
                draft.source = replacement.source
                if draft.name == defaultName { draft.name = replacement.name }
                flavor = value
            })) {
                Text("纯净").tag(TemplateFlavor.vanilla)
                Text("基础").tag(TemplateFlavor.base)
                Text("含 Xcode").tag(TemplateFlavor.xcode)
            }.labelsHidden().pickerStyle(.segmented)
            switch flavor {
            case .vanilla: hint("已设置自动登录，未预装额外软件。")
            case .base: hint("已安装 Homebrew 等工具，不含 Xcode。")
            case .xcode: hint("在基础系统上预装 Xcode 和 Flutter，镜像较大。")
            }
        }
    }

    @ViewBuilder private var createDiskFields: some View {
        if draft.linux { hint("建好后，在启动配置中挂载 ARM64 安装 ISO。") }
        if creationSource == .localFile {
            row("IPSW 文件") {
                choose(draft.ipswLocation.isEmpty ? nil : URL(filePath: draft.ipswLocation)) {
                    if let url = openFile(extension: "ipsw") { draft.ipswLocation = url.path }
                }
            }
        } else if creationSource == .customURL {
            row("IPSW 下载地址") {
                TextField("https://", text: $draft.ipswLocation).tartkitField().accessibilityLabel("IPSW 下载地址")
            }
        }
        row("磁盘大小") { number($draft.diskSize, label: "磁盘大小", unit: "GB") }
        row("磁盘格式") {
            Picker("磁盘格式", selection: $draft.diskFormat) {
                Text(verbatim: "raw").tag("raw")
                Text(verbatim: "asif").tag("asif")
            }.labelsHidden()
        }
        if draft.diskFormat == "asif" { hint("ASIF 性能更好，需要 macOS 26 或更新版本。") }
    }

    @ViewBuilder private var transferFields: some View {
        switch draft.kind {
        case .create:
            EmptyView()
        case .clone:
            row("来源") {
                HStack {
                    TextField("本地名称或远程镜像名", text: $draft.source).tartkitField()
                    if !model.machines.isEmpty || !model.images.isEmpty {
                        Menu("选取") {
                            ForEach(model.machines + model.images, id: \.name) { vm in
                                Button(vm.name) { draft.source = vm.name }
                            }
                        }.fixedSize().pointerStyle(.link)
                    }
                }
            }
            row("新名称") { TextField("", text: $draft.name).tartkitField().accessibilityLabel("新名称") }
        case .pull:
            row("远程镜像") { TextField("主机/仓库:标签", text: $draft.source).tartkitField() }
        case .push:
            sourcePicker
            row("推送目标") { TransferLines("每行一个镜像名", text: $draft.remoteNames) }
        case .import:
            row("归档文件") {
                choose(draft.file) {
                    if let url = openFile(extension: "tvm") {
                        draft.file = url
                        if draft.name.isEmpty { draft.name = url.deletingPathExtension().lastPathComponent }
                    }
                }
            }
            row("名称") { TextField("", text: $draft.name).tartkitField().accessibilityLabel("虚拟机名称") }
        case .export:
            sourcePicker
            row("保存位置") {
                choose(draft.file) {
                    let panel = NSSavePanel()
                    panel.allowedContentTypes = [UTType(filenameExtension: "tvm") ?? .data]
                    panel.nameFieldStringValue = draft.source + ".tvm"
                    if panel.runModal() == .OK { draft.file = panel.url }
                }
            }
        }
    }

    @ViewBuilder private var advancedFields: some View {
        row("并发数") { number($draft.concurrency, label: "并发数") }
        option("使用 HTTP 连接", isOn: $draft.insecure)
        if draft.kind == .clone {
            option("使用堆叠磁盘", isOn: $draft.stacked)
            if draft.stacked { hint("仅适用于 macOS 镜像，底盘由副本只读共享。") }
            option("覆盖同名虚拟机", isOn: $draft.overwrite)
            row("自动清理上限") {
                HStack {
                    TextField("跟随设置", text: $draft.pruneLimit, prompt: Text(verbatim: String(inheritedPruneLimit))).tartkitField().frame(width: 100).accessibilityLabel("自动清理上限")
                    Text(verbatim: "GB")
                }
            }
        }
        if draft.kind == .push {
            row("标签") { TransferLines("每行一个 key=value", text: $draft.labels) }
            row("分块大小") { number($draft.chunkSize, label: "分块大小", unit: "MB") }
            hint("0 表示整块上传。GHCR 要求小于 4 MB，ECR 要求大于 5 MB，GCR 仅支持整块上传。")
            option("同时写入本地缓存", isOn: $draft.populateCache)
        }
    }

    private var sourcePicker: some View {
        row("虚拟机") {
            Picker("虚拟机", selection: $draft.source) {
                if draft.source.isEmpty { Text("请选择虚拟机").tag("") }
                ForEach(model.machines) { vm in Text(verbatim: vm.name).tag(vm.name) }
            }.labelsHidden()
        }
    }

    private func row(_ label: LocalizedStringKey, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(label).font(.system(size: 12)).foregroundStyle(TartkitTheme.secondaryText)
            content()
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func hint(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.system(size: 12)).foregroundStyle(TartkitTheme.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func option(_ title: LocalizedStringKey, isOn: Binding<Bool>) -> some View {
        Toggle(title, isOn: isOn).toggleStyle(TartkitFormSwitchStyle())
    }

    private func number(_ binding: Binding<String>, label: LocalizedStringKey, unit: String = "") -> some View {
        HStack(spacing: Space.sm) {
            TextField("", text: binding).tartkitField().accessibilityLabel(Text(label)).frame(width: 72).monospacedDigit()
            if !unit.isEmpty { Text(verbatim: unit) }
        }
    }

    private func choose(_ url: URL?, action: @escaping () -> Void) -> some View {
        HStack(spacing: Space.md) {
            if let url {
                Text(verbatim: url.path).lineLimit(1).truncationMode(.middle).help(url.path)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button("选择…", action: action).buttonStyle(FlatButtonStyle())
        }
    }

    private func openFile(extension suffix: String) -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: suffix) ?? .data]
        panel.canChooseDirectories = false
        return panel.runModal() == .OK ? panel.url : nil
    }
}

struct TransferCommandLine: View {
    var preview: String
    var replay: String

    var body: some View {
        HStack(spacing: Space.md) {
            CommandText(preview, replay: replay).frame(maxWidth: .infinity, alignment: .leading)
            Button { AppConnections.copy(replay) } label: { PhIcon(.copy) }
                .buttonStyle(FlatIconButtonStyle()).disabled(replay.isEmpty).help("复制命令").accessibilityLabel("复制命令")
        }
    }
}

private struct TransferLines: View {
    let prompt: LocalizedStringKey
    @Binding var text: String
    @FocusState private var focused: Bool

    init(_ prompt: LocalizedStringKey, text: Binding<String>) {
        self.prompt = prompt
        _text = text
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
        TextField(prompt, text: $text, axis: .vertical)
            .textFieldStyle(.plain).focused($focused).lineLimit(2...5)
            .padding(.horizontal, 10).padding(.vertical, Space.sm)
            .background(TartkitTheme.field, in: shape)
            .overlay { shape.strokeBorder(focused ? TartkitTheme.focus : TartkitTheme.border, lineWidth: focused ? 2 : 0.5) }
    }
}
