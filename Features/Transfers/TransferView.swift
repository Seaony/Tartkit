import AppKit
import SwiftUI
import TartCore
import UniformTypeIdentifiers
import Virtualization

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

    var icon: SolarIconName {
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

struct CreateLaunchSettings {
    var profile = Profile()
    var password = ""
    var tab = "display"
}

struct TransferForm: View {
    let model: AppModel
    let creationSource: CreateSource?
    var goBack: ((TransferDraft, TemplateFlavor, CreateLaunchSettings) -> Void)?
    let onHeightChange: ((CGFloat) -> Void)?
    @State private var flavor: TemplateFlavor
    @State private var draft: TransferDraft
    @State private var advanced: Bool
    @State private var launchSettings: CreateLaunchSettings
    @State private var localInstall: (path: String, major: Int)?
    @State private var attempted = false
    @State private var measuredFormHeight: CGFloat = 0
    @AppStorage("pruneLimit") private var inheritedPruneLimit = 100
    @Environment(\.dismissWindow) private var dismissWindow

    init(model: AppModel, initial: TransferDraft, advanced: Bool? = nil, creationSource: CreateSource? = nil,
         flavor: TemplateFlavor = .base, launchSettings: CreateLaunchSettings = .init(),
         onHeightChange: ((CGFloat) -> Void)? = nil,
         goBack: ((TransferDraft, TemplateFlavor, CreateLaunchSettings) -> Void)? = nil) {
        self.model = model
        self.creationSource = creationSource
        self.goBack = goBack
        self.onHeightChange = onHeightChange
        _draft = State(initialValue: initial)
        _flavor = State(initialValue: flavor)
        _launchSettings = State(initialValue: launchSettings)
        _advanced = State(initialValue: advanced ?? (initial.kind == .clone && (creationSource == nil || creationSource == .customImage)))
    }

    private var namePool: Set<String> {
        Set((model.machines + model.snapshots).map(\.name)).union(model.jobs.reservedNames(in: model.home))
    }

    private var validationIssue: String? {
        draft.issue(existingVMs: Set((model.machines + model.snapshots).map(\.name)),
                    linuxVMs: Set(model.details.keys.filter { model.details[$0]?.os.lowercased() == "linux" }),
                    reservedNames: model.jobs.reservedNames(in: model.home))
    }

    private var catalogInstallMajor: Int? {
        if case .official(let firmware) = creationSource { return firmware.major }
        return nil
    }

    private var launchContext: ValidationContext? {
        guard let creationSource else { return nil }
        switch creationSource {
        case .macOS:
            return model.launchContext(os: "darwin", hasMachineIdentifier: true, canProvision: false)
        case .linux, .blankLinux:
            return model.launchContext(os: "linux", hasMachineIdentifier: false, canProvision: false)
        case .customImage:
            return model.launchContext(os: model.details[draft.source]?.os ?? "", hasMachineIdentifier: false, canProvision: false)
        case .official, .latest, .localFile, .customURL:
            let localMajor = localInstall?.path == draft.ipswLocation ? localInstall?.major : nil
            return model.launchContext(os: "darwin", hasMachineIdentifier: true,
                                       canProvision: (catalogInstallMajor ?? localMajor ?? 0) >= 27)
        }
    }

    var body: some View {
        let hasMeasuredForm = measuredFormHeight > 0
        let issue = validationIssue
        let context = launchContext
        let profileIssue = context.flatMap {
            ProfileValidator.validate(launchSettings.profile, context: $0, password: launchSettings.password).first
        }
        let profileStoreMissing = creationSource != nil && model.store == nil
        let request = draft.request(environment: model.environment)
        let commands = draft.formCommands(in: model.commandContext, environment: model.environment, namePlaceholder: String(localized: "<名称>"))
        VStack(alignment: .leading, spacing: 0) {
            EditorHeading(icon: draft.kind.icon,
                          title: creationSource.map { LocalizedStringKey($0.editorTitle) } ?? draft.kind.title,
                          subtitle: creationSource?.editorSubtitle ?? subtitle, color: headingColor,
                          systemIcon: creationSource?.systemIcon)
            EditorFormBody(onMeasured: { measuredFormHeight = $0 }) {
                formSections(commands: commands, launchContext: context)
            }
            .labeledContentStyle(TartkitFormRowStyle())
            EditorActionBar(onCancel: { dismissWindow(id: "transfer") }) {
                if let goBack {
                    Button { goBack(draft, flavor, launchSettings) } label: {
                        Label {
                            Text("上一步")
                        } icon: {
                            SolarIcon(.chevron, size: 14).rotationEffect(.degrees(90))
                        }
                    }
                }
                if model.installation == nil {
                    Text("没找到 tart").font(.caption).foregroundStyle(TartkitTheme.error)
                } else if profileStoreMissing {
                    Text("无法保存设置").font(.caption).foregroundStyle(TartkitTheme.error)
                } else if let profileIssue {
                    Text(LocalizedStringKey(profileIssue.rawValue)).font(.caption).foregroundStyle(TartkitTheme.error)
                        .fixedSize(horizontal: false, vertical: true)
                } else if !advanced {
                    fieldError(for: Self.advancedIssues)
                }
                Spacer(minLength: Space.sm)
                Button(role: draft.kind == .clone && draft.overwrite ? .destructive : nil) {
                    attempted = true
                    guard issue == nil, profileIssue == nil, !profileStoreMissing, let installation = model.installation else { return }
                    let profile = creationSource == nil ? nil : launchSettings.profile
                    model.submitTransfer(draft, request: request, installation: installation, launchProfile: profile,
                                         launchPassword: profile?.provisioning == nil ? nil : launchSettings.password,
                                         catalogInstallMajor: catalogInstallMajor, systemIcon: creationSource?.systemIcon)
                    dismissWindow(id: "transfer")
                } label: {
                    Label {
                        Text(creationSource == nil ? draft.kind.verb : "新建")
                    } icon: {
                        SolarIcon(creationSource == nil ? draft.kind.icon : .plus, size: 14)
                    }
                }
                .buttonStyle(FlatButtonStyle(prominent: true)).keyboardShortcut(.defaultAction)
                .disabled(model.installation == nil || profileStoreMissing ||
                          (creationSource != nil && (issue != nil || profileIssue != nil)))
            }
        }
        .font(.system(size: 13))
        .foregroundStyle(TartkitTheme.primaryText)
        .tint(TartkitTheme.accent)
        .frame(minWidth: goBack == nil ? 500 : 576, idealWidth: 576, maxWidth: goBack == nil ? 720 : 576)
        .frame(maxHeight: 680)
        .fixedSize(horizontal: false, vertical: true)
        .onGeometryChange(for: CGFloat?.self) { geometry in
            hasMeasuredForm ? geometry.size.height : nil
        } action: { height in
            if let height { onHeightChange?(height) }
        }
        .task(id: draft.ipswLocation) {
            let path = draft.ipswLocation
            guard creationSource == .localFile, !path.isEmpty else { return }
            let file = URL(filePath: path).resolvingSymlinksInPath()
            // 启动前仍会校验本地安装镜像，无法读出版本时先显示通用设置。
            let image = try? await VZMacOSRestoreImage.image(from: file)
            if !Task.isCancelled { localInstall = image.map { (path, $0.operatingSystemVersion.majorVersion) } }
        }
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
        case .clone where draft.overwrite: String(localized: "同名虚拟机的磁盘和设置会被替换。")
        case .pull: String(localized: "镜像将保存在本机缓存中。")
        default: nil
        }
    }

    @ViewBuilder private func formSections(commands: (preview: String, copy: String), launchContext: ValidationContext?) -> some View {
        if let creationSource {
            TartkitFormSection(title: "基本信息") {
                row("名称", issues: Self.nameIssues) { TextField("", text: $draft.name).tartkitField().accessibilityLabel("虚拟机名称") }
                if case .macOS = creationSource { flavorPicker(creationSource) }
            }
            if draft.kind == .create {
                TartkitFormSection(title: "安装与磁盘") { createDiskFields }
            } else if creationSource == .customImage {
                TartkitFormSection(title: "远程镜像") {
                    row("镜像地址", issues: ["请选择克隆来源"]) { TextField("主机/仓库:标签", text: $draft.source).tartkitField() }
                }
            }
        } else {
            TartkitFormSection(title: "基本信息") { transferFields }
        }
        if [.clone, .pull, .push].contains(draft.kind) && (creationSource == nil || creationSource == .customImage) {
            TartkitFormSection {
                Button { advanced.toggle() } label: {
                    HStack(spacing: Space.sm) {
                        SolarIcon(.chevron, size: 13).rotationEffect(.degrees(advanced ? 0 : -90))
                        Text("高级").font(.system(size: 13, weight: .medium))
                        Spacer(minLength: 0)
                    }.contentShape(Rectangle())
                }
                .buttonStyle(.plain).pointerStyle(.link)
                .accessibilityValue(advanced ? Text("已展开") : Text("已收起"))
                if advanced { advancedFields }
            }
        }
        if let launchContext {
            VStack(alignment: .leading, spacing: Space.sm) {
                TartkitSectionTitle("设置")
                ProfilePages(tab: $launchSettings.tab, profile: $launchSettings.profile,
                             password: $launchSettings.password, context: launchContext)
            }
        }
        TartkitFormSection(title: "命令预览") {
            TransferCommandLine(preview: commands.preview, replay: commands.copy)
        }
    }

    private static let advancedIssues = ["并发数须为正整数", "堆叠磁盘仅支持 macOS 镜像", "清理上限须为非负整数",
                                         "标签须使用 key=value 格式", "分块大小须为非负整数"]
    private static let nameIssues = ["请输入虚拟机名称", "虚拟机名称不能是路径或选项", "该名称已被使用", "来源与新名称不能相同"]

    private func flavorPicker(_ source: CreateSource) -> some View {
        let description: LocalizedStringKey = switch flavor {
        case .vanilla: "已设置自动登录，未预装额外软件。"
        case .base: "已安装 Homebrew 等工具，不含 Xcode。"
        case .xcode: "在基础系统上预装 Xcode 和 Flutter，镜像较大。"
        }
        return VStack(alignment: .leading, spacing: Space.xs) {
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
                }.menuPicker()
            }
            Text(description).font(.system(size: 11)).foregroundStyle(TartkitTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var createDiskFields: some View {
        if draft.linux { hint("在下方设置的「磁盘」页挂载 ARM64 安装 ISO。") }
        if creationSource == .localFile {
            row("IPSW 文件", issues: ["请选择 IPSW 文件"]) {
                choose(draft.ipswLocation.isEmpty ? nil : URL(filePath: draft.ipswLocation)) {
                    if let url = openFile(extension: "ipsw") { draft.ipswLocation = url.path }
                }
            }
        } else if creationSource == .customURL {
            row("IPSW 下载地址", issues: ["请输入完整的 IPSW 下载地址"]) {
                TextField("https://", text: $draft.ipswLocation).tartkitField().accessibilityLabel("IPSW 下载地址")
            }
        }
        row("磁盘大小", issues: ["磁盘大小须为正整数"]) { number($draft.diskSize, label: "磁盘大小", unit: "GB") }
        row("磁盘格式") {
            Picker("磁盘格式", selection: $draft.diskFormat) {
                Text(verbatim: "raw").tag("raw")
                Text(verbatim: "asif").tag("asif")
            }.menuPicker()
        }
        if draft.diskFormat == "asif" { hint("ASIF 性能更好，需要 macOS 26 或更新版本。") }
    }

    @ViewBuilder private var transferFields: some View {
        switch draft.kind {
        case .create:
            EmptyView()
        case .clone:
            row("来源", issues: ["请选择克隆来源"]) {
                HStack {
                    TextField("本地名称或远程镜像名", text: $draft.source).tartkitField()
                    if !model.machines.isEmpty || !model.images.isEmpty {
                        Menu("选取") {
                            ForEach(model.machines + model.images, id: \.name) { vm in
                                TartkitMenuAction(verbatim: vm.name, icon: vm.source == "oci" ? .registry : .cube) {
                                    draft.source = vm.name
                                }
                            }
                        }
                        .menuStyle(.borderlessButton)
                        .tint(TartkitTheme.primaryText)
                        .fixedSize().padding(.trailing, -6)
                        .pointerStyle(.link)
                    }
                }
            }
            row("新名称", issues: Self.nameIssues) { TextField("", text: $draft.name).tartkitField().accessibilityLabel("新名称") }
        case .pull:
            row("远程镜像", issues: ["请输入远程镜像名"]) { TextField("主机/仓库:标签", text: $draft.source).tartkitField() }
        case .push:
            sourcePicker
            row("推送目标", issues: ["请填写推送目标"]) { TransferLines("每行一个镜像名", text: $draft.remoteNames) }
        case .import:
            row("归档文件", issues: ["请选择导入文件"]) {
                choose(draft.file) {
                    if let url = openFile(extension: "tvm") {
                        draft.file = url
                        if draft.name.isEmpty { draft.name = url.deletingPathExtension().lastPathComponent }
                    }
                }
            }
            row("名称", issues: Self.nameIssues) { TextField("", text: $draft.name).tartkitField().accessibilityLabel("虚拟机名称") }
        case .export:
            sourcePicker
            row("保存位置", issues: ["请选择导出位置"]) {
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
        row("并发数", issues: ["并发数须为正整数"]) { number($draft.concurrency, label: "并发数") }
        option("使用 HTTP 连接", isOn: $draft.insecure)
        if draft.kind == .clone {
            VStack(alignment: .leading, spacing: Space.xs) {
                option("使用堆叠磁盘", isOn: $draft.stacked)
                fieldError(for: ["堆叠磁盘仅支持 macOS 镜像"])
            }
            if draft.stacked { hint("仅适用于 macOS 镜像，底盘由副本只读共享。") }
            option("覆盖同名虚拟机", isOn: $draft.overwrite)
            row("自动清理上限", issues: ["清理上限须为非负整数"]) {
                HStack(spacing: Space.sm) {
                    TextField("跟随设置", text: $draft.pruneLimit, prompt: Text(verbatim: String(inheritedPruneLimit)))
                        .tartkitField().accessibilityLabel("自动清理上限").monospacedDigit()
                    Text(verbatim: "GB")
                }
            }
        }
        if draft.kind == .push {
            row("标签", issues: ["标签须使用 key=value 格式"]) { TransferLines("每行一个 key=value", text: $draft.labels) }
            row("分块大小", issues: ["分块大小须为非负整数"]) { number($draft.chunkSize, label: "分块大小", unit: "MB") }
            hint("0 表示整块上传。GHCR 要求小于 4 MB，ECR 要求大于 5 MB，GCR 仅支持整块上传。")
            option("同时写入本地缓存", isOn: $draft.populateCache)
        }
    }

    private var sourcePicker: some View {
        row("虚拟机", issues: ["请选择虚拟机"]) {
            Picker("虚拟机", selection: $draft.source) {
                if draft.source.isEmpty { Text("请选择虚拟机").tag("") }
                ForEach(model.machines) { vm in Text(verbatim: vm.name).tag(vm.name) }
            }.menuPicker()
        }
    }

    private func row(_ label: LocalizedStringKey, issues: [String] = [], @ViewBuilder content: () -> some View) -> some View {
        LabeledContent(label) {
            VStack(alignment: .trailing, spacing: Space.xs) {
                content()
                fieldError(for: issues)
            }
        }
    }

    @ViewBuilder private func fieldError(for keys: [String]) -> some View {
        if !keys.isEmpty, attempted || creationSource != nil, let message = validationIssue, keys.contains(message) {
            Text(LocalizedStringKey(message)).font(.caption).foregroundStyle(TartkitTheme.error)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func hint(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.system(size: 12)).foregroundStyle(TartkitTheme.secondaryText)
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func option(_ title: LocalizedStringKey, isOn: Binding<Bool>) -> some View {
        Toggle(title, isOn: isOn).toggleStyle(TartkitFormSwitchStyle())
    }

    private func number(_ binding: Binding<String>, label: LocalizedStringKey, unit: String = "") -> some View {
        HStack(spacing: Space.sm) {
            TextField("", text: binding).tartkitField().accessibilityLabel(Text(label)).monospacedDigit()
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
            Button { AppConnections.copy(replay) } label: { SolarIcon(.copy) }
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
