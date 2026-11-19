import SwiftUI
import TartCore

// 官方镜像按大版本对应代号，搜索代号也能找到对应的安装镜像
enum MacRelease {
    static func codename(_ major: Int) -> String? {
        [27: "Golden Gate", 26: "Tahoe", 15: "Sequoia", 14: "Sonoma", 13: "Ventura", 12: "Monterey"][major]
    }

    static func icon(_ major: Int) -> String {
        codename(major) == nil ? "SystemIcon-macos" : "SystemIcon-macos\(major)"
    }
}

extension CreateSource {
    var systemIcon: String {
        switch self {
        case .macOS(let system): MacRelease.icon(system.major)
        case .official(let firmware): MacRelease.icon(firmware.major)
        case .latest: "SystemIcon-macos"
        case .linux(.ubuntu2404), .linux(.ubuntu2204): "SystemIcon-ubuntu"
        case .linux(.debian): "SystemIcon-debian"
        case .linux(.fedora): "SystemIcon-fedora"
        case .blankLinux: "SystemIcon-linuxDisk"
        case .customURL: "SystemIcon-ipswURL"
        case .localFile: "SystemIcon-ipswFile"
        case .customImage: "SystemIcon-registry"
        }
    }

    var editorTitle: String {
        switch self {
        case .macOS(let system): "macOS " + String(system.major) + " " + system.codename
        case .official(let firmware): "macOS " + firmware.version
        case .linux(let system): system.title
        case .latest: String(localized: "最新版本")
        case .blankLinux: String(localized: "Linux · 空白磁盘")
        case .customURL: String(localized: "自定义 IPSW 下载地址")
        case .localFile: String(localized: "本地 IPSW 文件")
        case .customImage: String(localized: "自定义镜像地址")
        }
    }

    var editorSubtitle: String {
        switch self {
        case .macOS, .linux: String(localized: "预装系统 · 开箱即用")
        case .official, .latest, .customURL, .localFile: String(localized: "官方安装镜像")
        case .blankLinux: String(localized: "从 ISO 安装")
        case .customImage: String(localized: "从仓库克隆")
        }
    }
}

enum CreateWizardPreview { case picker, selectedOfficial, search, noMatch, macOS, official, customURL, emptyName }

struct CreateWizard: View {
    let model: AppModel
    private let preview: CreateWizardPreview?
    @State private var firmware: [IPSWFirmware]
    @State private var failed = false
    @State private var loading = false
    @State private var search = ""
    @State private var selection: CreateSource?
    @State private var source: CreateSource?
    @State private var previousSource: CreateSource?
    @State private var details: TransferDraft?
    @State private var flavor = TemplateFlavor.base
    @State private var launchSettings = CreateLaunchSettings()
    @State private var pageHeight: CGFloat = 600
    @State private var pickerHeight: CGFloat = 600
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismissWindow) private var dismissWindow

    init(model: AppModel, preview: CreateWizardPreview? = nil, previewFirmwares: [IPSWFirmware] = []) {
        self.model = model
        self.preview = preview
        _firmware = State(initialValue: previewFirmwares)
        _search = State(initialValue: preview == .search ? "tahoe" : preview == .noMatch ? "windows" : "")
        let initial: CreateSource?
        switch preview {
        case .macOS: initial = .macOS(.tahoe)
        case .official, .emptyName: initial = previewFirmwares.first(where: { $0.major == 26 }).map(CreateSource.official)
        case .customURL: initial = .customURL
        default: initial = nil
        }
        let selected = preview == .selectedOfficial && !previewFirmwares.isEmpty
            ? CreateSource.official(previewFirmwares[previewFirmwares.count / 2]) : initial
        _selection = State(initialValue: selected)
        _source = State(initialValue: initial)
        var initialDraft = initial?.draft()
        if preview == .emptyName { initialDraft?.name = "" }
        if preview == .customURL { initialDraft?.ipswLocation = previewFirmwares.first(where: { $0.major == 26 })?.url.absoluteString ?? "" }
        _details = State(initialValue: initialDraft)
    }

    var body: some View {
        ZStack {
            if let source, let details {
                TransferForm(model: model, initial: details, creationSource: source, flavor: flavor,
                             launchSettings: launchSettings,
                             onHeightChange: { if self.source != nil { resize(to: $0) } }) { draft, variant, settings in
                    self.details = draft
                    self.flavor = variant
                    launchSettings = settings
                    previousSource = source
                    self.source = nil
                    resize(to: pickerHeight)
                }
                .transition(Motion.push(from: .trailing, reduceMotion: reduceMotion))
            } else {
                CreateSourcePicker(firmwares: firmware, failed: failed, loading: loading,
                                   hostVersion: ProcessInfo.processInfo.operatingSystemVersion,
                                   search: $search, selection: $selection, onSelect: select, onCancel: { dismissWindow(id: "transfer") })
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                        guard source == nil else { return }
                        pickerHeight = height
                        resize(to: height)
                    }
                    .transition(Motion.push(from: .leading, reduceMotion: reduceMotion))
            }
        }
        .modifier(WizardHeight(height: pageHeight))
        .clipped()
        .animation(Motion.page(reduceMotion: reduceMotion), value: source != nil)
        .task {
            guard preview == nil else { return }
            let catalog = IPSWCatalog()
            firmware = catalog.cached()
            loading = true
            defer { loading = false }
            do { firmware = try await catalog.refresh() }
            catch is CancellationError {}
            catch { firmware = []; failed = true }
        }
    }

    private func resize(to height: CGFloat) {
        guard height != pageHeight else { return }
        let animate = !reduceMotion && (preview == nil || preview == .picker || preview == .selectedOfficial)
        withAnimation(animate ? .easeInOut(duration: 0.25) : nil) { pageHeight = height }
    }

    private func select(_ choice: CreateSource) {
        if choice != previousSource || details == nil {
            let names = Set((model.machines + model.snapshots).map(\.name)).union(model.jobs.reservedNames(in: model.home))
            details = choice.draft(existing: names)
            flavor = .base
            launchSettings = CreateLaunchSettings()
        }
        source = choice
    }
}

// 逐帧更新内容尺寸，让系统窗口随页面一起收放。
private struct WizardHeight: ViewModifier, Animatable {
    var height: CGFloat

    nonisolated var animatableData: CGFloat {
        get { height }
        set { height = newValue }
    }

    func body(content: Content) -> some View {
        content.frame(width: 576, height: min(height, 680), alignment: .top)
    }
}
