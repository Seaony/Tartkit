import SwiftUI
import TartCore

struct CreateSourcePicker: View {
    let firmwares: [IPSWFirmware]
    let failed: Bool
    let loading: Bool
    let hostVersion: OperatingSystemVersion
    @Binding var selection: CreateSource?
    let onSelect: (CreateSource) -> Void
    let onCancel: () -> Void

    @Environment(\.locale) private var locale
    @FocusState private var focused: CreateSource?

    private struct Tile: Identifiable {
        var id: CreateSource { source }
        let source: CreateSource
        let title: String
        let subtitle: String
        let icon: PhIconName
        let color: String
        var help: String = ""
        var unavailable: String? = nil
    }

    private struct SourceGroup: Identifiable {
        let id: String
        let title: String
        var note: String?
        let tiles: [Tile]
    }

    private func size(_ bytes: Int64) -> String {
        (Double(bytes) / 1_000_000_000).formatted(.number.locale(locale).precision(.fractionLength(1))) + " GB"
    }

    private func upgrade(_ version: String) -> String {
        String(localized: "需要宿主机升级到 macOS \(version)", locale: locale)
    }

    private func firmwareTile(_ firmware: IPSWFirmware) -> Tile {
        let amount = size(firmware.size)
        let date = firmware.date.formatted(.dateTime.locale(locale).year().month().day())
        return Tile(source: .official(firmware), title: "macOS " + firmware.version,
                    subtitle: firmware.build + " · " + amount,
                    icon: .download, color: "teal", help: [firmware.version, firmware.build, date, amount].joined(separator: " · "),
                    unavailable: firmware.isAvailable(on: hostVersion) ? nil : upgrade(String(firmware.major)))
    }

    private var groups: [SourceGroup] {
        let releases = failed ? [] : IPSWCatalog.groups(firmwares)
        let presets: [MacTemplate] = [.goldenGate, .tahoe, .sequoia, .sonoma]
        let mac = presets.map { preset in
            Tile(source: .macOS(preset), title: "macOS " + String(preset.major),
                 subtitle: preset.codename, icon: .macVM, color: "blue",
                 unavailable: preset.major <= hostVersion.majorVersion ? nil : upgrade(String(preset.major)))
        }
        var result = [SourceGroup(id: "mac", title: String(localized: "预装好的系统", locale: locale),
                                  note: String(localized: "开箱即用，用户名和密码都是 admin。", locale: locale), tiles: mac)]

        let installs: [Tile]
        if failed {
            installs = [Tile(source: .latest, title: String(localized: "最新版本", locale: locale),
                             subtitle: "macOS · IPSW", icon: .download, color: "teal")]
        } else {
            installs = releases.flatMap(\.versions).map(firmwareTile)
        }
        result.append(SourceGroup(id: "official", title: String(localized: "官方安装镜像", locale: locale),
                                  note: String(localized: "全新系统，首次启动要走设置向导。", locale: locale), tiles: installs))
        let linux: [LinuxTemplate] = [.ubuntu2404, .ubuntu2204, .debian, .fedora]
        var linuxTiles = linux.map { system in
            let description = switch system {
            case .ubuntu2404, .ubuntu2204: String(localized: "长期支持版", locale: locale)
            case .debian, .fedora: String(localized: "最新版", locale: locale)
            }
            return Tile(source: .linux(system), title: system.title,
                        subtitle: description, icon: .linuxVM, color: "orange")
        }
        linuxTiles.append(Tile(source: .blankLinux, title: String(localized: "空白磁盘", locale: locale),
                               subtitle: String(localized: "从 ISO 安装", locale: locale), icon: .storage, color: "gray"))
        result.append(SourceGroup(id: "linux", title: "Linux",
                                  note: String(localized: "预装镜像的用户名和密码都是 admin。", locale: locale), tiles: linuxTiles))
        result.append(SourceGroup(id: "custom", title: String(localized: "自定义", locale: locale), tiles: [
            Tile(source: .customURL, title: String(localized: "IPSW 下载地址", locale: locale),
                 subtitle: String(localized: "输入 URL", locale: locale), icon: .download, color: "blue"),
            Tile(source: .localFile, title: String(localized: "本地 IPSW 文件", locale: locale),
                 subtitle: String(localized: "从本机选择", locale: locale), icon: .folder, color: "purple"),
            Tile(source: .customImage, title: String(localized: "镜像地址", locale: locale),
                 subtitle: String(localized: "从仓库克隆", locale: locale), icon: .registry, color: "teal")
        ]))
        return result
    }

    var body: some View {
        let sections = groups
        let options = CreatePickerSelection(rows: sections.map { group in
            group.tiles.map { $0.unavailable == nil ? $0.source : nil }
        })
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: Space.lg) {
                ForEach(sections) { group in
                    sectionView(group, options: options)
                }
            }
            .padding(.horizontal, Space.xxl).padding(.vertical, Space.lg)
            EditorActionBar(onCancel: onCancel) {
                Spacer()
                Button { apply(.confirm, options: options) } label: {
                    HStack(spacing: Space.xs) {
                        Text("下一步")
                        PhIcon(.chevron, size: 12).rotationEffect(.degrees(-90))
                    }
                }
                .buttonStyle(FlatButtonStyle(prominent: true))
                .keyboardShortcut(.defaultAction)
                .disabled(!options.canAdvance(selection))
            }
        }
        .frame(width: 576)
        .fixedSize(horizontal: false, vertical: true)
        .background(TartkitTheme.background)
        .foregroundStyle(TartkitTheme.primaryText)
        .background(PanelKeyboardAnchor { key in
            switch key {
            case 123: apply(.move(.left), options: options)
            case 124: apply(.move(.right), options: options)
            case 125: apply(.move(.down), options: options)
            case 126: apply(.move(.up), options: options)
            case 36, 76: apply(.confirm, options: options)
            case 53: onCancel()
            default: return false
            }
            return true
        })
        .onKeyPress(.leftArrow) { apply(.move(.left), options: options); return .handled }
        .onKeyPress(.rightArrow) { apply(.move(.right), options: options); return .handled }
        .onKeyPress(.upArrow) { apply(.move(.up), options: options); return .handled }
        .onKeyPress(.downArrow) { apply(.move(.down), options: options); return .handled }
        .onKeyPress(.return) { apply(.confirm, options: options); return .handled }
        .onKeyPress(.escape) { onCancel(); return .handled }
        .onChange(of: focused) { _, id in
            if let id, NSApp.currentEvent?.type == .keyDown, NSApp.currentEvent?.keyCode == 48 {
                selection = id
            }
        }
    }

    private func apply(_ input: CreatePickerSelection.Input, options: CreatePickerSelection) {
        let result = options.apply(input, to: selection)
        selection = result.selected
        if let source = result.selected {
            if result.advance { onSelect(source) }
            else { focused = source }
        }
    }

    private func sectionView(_ group: SourceGroup, options: CreatePickerSelection) -> some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                Text(verbatim: group.title).font(.system(size: 12, weight: .semibold))
                if let note = group.note { Text(verbatim: note).font(.system(size: 11)) }
                if group.id == "official", loading, !failed { ProgressView().controlSize(.mini) }
            }
            .foregroundStyle(TartkitTheme.secondaryText)
            .padding(.horizontal, Space.xs)
            if group.id == "official", failed {
                Text("暂时取不到版本列表").font(.caption).foregroundStyle(TartkitTheme.secondaryText)
                    .padding(.horizontal, Space.xs)
            }
            if group.tiles.isEmpty {
                Text("正在获取版本列表…").font(.caption).foregroundStyle(TartkitTheme.secondaryText)
                    .frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
            } else {
                ScrollViewReader { reader in
                    ScrollView(.horizontal) {
                        HStack(spacing: Space.sm) {
                            ForEach(group.tiles) { entry in tile(entry, options: options) }
                        }
                        .background(HorizontalWheelRouting())
                    }
                    .scrollIndicators(.hidden)
                    .frame(height: 92)
                    .task(id: group.tiles.map(\.id)) {
                        guard let selection, group.tiles.contains(where: { $0.source == selection }) else { return }
                        await Task.yield()
                        reader.scrollTo(selection)
                    }
                    .onChange(of: selection) { _, target in
                        if let target, group.tiles.contains(where: { $0.source == target }) {
                            reader.scrollTo(target)
                        }
                    }
                }
            }
        }
    }

    private func tile(_ entry: Tile, options: CreatePickerSelection) -> some View {
        let full = entry.help.isEmpty ? entry.title + " · " + entry.subtitle : entry.help
        let help = entry.unavailable.map { full + "\n" + $0 } ?? full
        let selected = selection == entry.source && entry.unavailable == nil
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return Button { apply(.click(entry.source), options: options) } label: {
            VStack(spacing: Space.xs) {
                PhIcon(entry.icon, size: 30).foregroundStyle(TartkitTheme.locationColor(entry.color))
                VStack(spacing: 2) {
                    Text(verbatim: entry.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                        .foregroundStyle(TartkitTheme.primaryText)
                    Text(verbatim: entry.subtitle).font(.system(size: 10)).lineLimit(1)
                        .foregroundStyle(TartkitTheme.secondaryText)
                }
            }
            .padding(.horizontal, 10).frame(width: 120, height: 92)
            .background(selected ? TartkitTheme.accent.opacity(0.08) : .clear, in: shape)
            .contentShape(shape)
        }
        .buttonStyle(VMCardStyle())
        .overlay { if selected { shape.strokeBorder(TartkitTheme.accent, lineWidth: 2).allowsHitTesting(false) } }
        .simultaneousGesture(TapGesture(count: 2).onEnded { apply(.doubleClick(entry.source), options: options) })
        .focusable().focusEffectDisabled().focused($focused, equals: entry.source)
        .disabled(entry.unavailable != nil)
        .opacity(entry.unavailable == nil ? 1 : 0.47)
        .help(Text(verbatim: help))
        .accessibilityLabel(Text(verbatim: entry.title))
        .accessibilityValue(Text(verbatim: entry.unavailable ?? entry.subtitle))
        .accessibilityAddTraits(selected ? .isSelected : [])
        .id(entry.source)
    }
}

// 只转换位于这一排可见范围内的竖向滚轮，触控板横向手势仍由原生滚动视图处理。
private struct HorizontalWheelRouting: NSViewRepresentable {
    func makeNSView(context: Context) -> WheelView { WheelView() }
    func updateNSView(_ nsView: WheelView, context: Context) {}
    static func dismantleNSView(_ view: WheelView, coordinator: Void) { view.stop() }

    final class WheelView: NSView {
        private var monitor: Any?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self, event.window === window, !isHiddenOrHasHiddenAncestor,
                      abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX),
                      let scroll = enclosingScrollView, let document = scroll.documentView,
                      scroll.visibleRect.contains(scroll.convert(event.locationInWindow, from: nil))
                else { return event }
                let clip = scroll.contentView
                guard document.bounds.width > clip.bounds.width else { return event }
                var bounds = clip.bounds
                let step = event.hasPreciseScrollingDeltas ? 1 : scroll.horizontalLineScroll
                bounds.origin.x -= event.scrollingDeltaY * step
                clip.scroll(to: clip.constrainBoundsRect(bounds).origin)
                scroll.reflectScrolledClipView(clip)
                return nil
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}
