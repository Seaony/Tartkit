import SwiftUI
import TartCore

extension CreateSource {
    var icon: PhIconName {
        switch self {
        case .linux, .blankLinux: .linuxVM
        case .macOS, .official, .latest, .customURL, .localFile: .macVM
        case .customImage: .registry
        }
    }

    var color: Color {
        TartkitTheme.locationColor(icon == .linuxVM ? "orange" : "blue")
    }

    var detailTitle: String {
        switch self {
        case .macOS(let system): String(localized: "macOS \(system.major) \(system.codename) · 预装系统")
        case .official(let firmware): String(localized: "macOS \(firmware.version) · 官方安装镜像")
        case .latest: String(localized: "最新版本 · 官方安装镜像")
        case .linux(let system): String(localized: "\(system.title) · 预装系统")
        case .blankLinux: String(localized: "Linux · 空白磁盘")
        case .customURL: String(localized: "自定义 IPSW 下载地址")
        case .localFile: String(localized: "本地 IPSW 文件")
        case .customImage: String(localized: "自定义镜像地址")
        }
    }
}

enum CreateWizardPreview { case picker, allVersions, macOS, official, customURL, emptyName }

struct CreateWizard: View {
    let model: AppModel
    private let preview: CreateWizardPreview?
    @State private var firmware: [IPSWFirmware]
    @State private var failed = false
    @State private var loading = false
    @State private var expanded: Bool
    @State private var source: CreateSource?
    @State private var previousSource: CreateSource?
    @State private var details: TransferDraft?
    @State private var flavor = TemplateFlavor.base
    @State private var pageHeight: CGFloat = 680
    @State private var pickerHeight: CGFloat = 680
    @State private var pickerIsResizable: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dismissWindow) private var dismissWindow

    init(model: AppModel, preview: CreateWizardPreview? = nil, previewFirmwares: [IPSWFirmware] = []) {
        self.model = model
        self.preview = preview
        _firmware = State(initialValue: previewFirmwares)
        _expanded = State(initialValue: preview == .allVersions)
        let initial: CreateSource?
        switch preview {
        case .macOS: initial = .macOS(.tahoe)
        case .official, .emptyName: initial = previewFirmwares.first(where: { $0.major == 26 }).map(CreateSource.official)
        case .customURL: initial = .customURL
        default: initial = nil
        }
        _source = State(initialValue: initial)
        _pickerIsResizable = State(initialValue: initial == nil)
        var initialDraft = initial?.draft()
        if preview == .emptyName { initialDraft?.name = "" }
        if preview == .customURL { initialDraft?.ipswLocation = previewFirmwares.first(where: { $0.major == 26 })?.url.absoluteString ?? "" }
        _details = State(initialValue: initialDraft)
    }

    var body: some View {
        ZStack {
            if let source, let details {
                TransferForm(model: model, initial: details, creationSource: source, flavor: flavor,
                             onHeightChange: { if self.source != nil { resize(to: $0) } }) { draft, variant in
                    self.details = draft
                    self.flavor = variant
                    previousSource = source
                    self.source = nil
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                        pageHeight = pickerHeight
                    } completion: {
                        if self.source == nil { pickerIsResizable = true }
                    }
                }
                .transition(Motion.push(from: .trailing, reduceMotion: reduceMotion))
            } else {
                CreateSourcePicker(firmwares: firmware, failed: failed, loading: loading,
                                   hostVersion: ProcessInfo.processInfo.operatingSystemVersion,
                                   expanded: $expanded, onSelect: select, onCancel: { dismissWindow(id: "transfer") })
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                        if pickerIsResizable { pickerHeight = height }
                    }
                    .transition(Motion.push(from: .leading, reduceMotion: reduceMotion))
            }
        }
        .modifier(WizardHeight(height: pageHeight, flexible: pickerIsResizable))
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
        let animate = !reduceMotion && (preview == nil || preview == .picker || preview == .allVersions)
        withAnimation(animate ? .easeInOut(duration: 0.25) : nil) { pageHeight = height }
    }

    private func select(_ choice: CreateSource) {
        if choice != previousSource || details == nil {
            let names = Set((model.machines + model.snapshots).map(\.name)).union(model.jobs.reservedNames(in: model.home))
            details = choice.draft(existing: names)
            flavor = .base
        }
        pageHeight = pickerHeight
        pickerIsResizable = false
        source = choice
    }
}

// 逐帧更新内容尺寸，让系统窗口随页面一起收放。
private struct WizardHeight: ViewModifier, Animatable {
    var height: CGFloat
    let flexible: Bool

    nonisolated var animatableData: CGFloat {
        get { height }
        set { height = newValue }
    }

    func body(content: Content) -> some View {
        content.frame(width: 576)
            .frame(minHeight: flexible ? 520 : height, idealHeight: flexible ? 680 : height,
                   maxHeight: flexible ? 680 : height, alignment: .top)
    }
}
