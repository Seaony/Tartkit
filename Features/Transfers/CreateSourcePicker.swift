import SwiftUI
import TartCore

struct CreateSourcePicker: View {
    let firmwares: [IPSWFirmware]
    let failed: Bool
    let loading: Bool
    let hostVersion: OperatingSystemVersion
    @Binding var search: String
    @Binding var selection: CreateSource?
    let onSelect: (CreateSource) -> Void
    let onCancel: () -> Void

    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focus: Focus?
    // 只有用键盘在卡片间移动后才画焦点框，鼠标点选和返回后都不显示
    @State private var navigatingByKeyboard = false

    private enum Focus: Hashable { case search, tile(CreateSource) }

    private struct Tile: Identifiable {
        var id: CreateSource { source }
        let source: CreateSource
        let title: String
        let subtitle: String
        let icon: String
        var keywords = ""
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
                    subtitle: firmware.build + " · " + amount, icon: CreateSource.official(firmware).systemIcon,
                    keywords: MacRelease.codename(firmware.major) ?? "",
                    help: [firmware.version, firmware.build, date, amount].joined(separator: " · "),
                    unavailable: firmware.isAvailable(on: hostVersion) ? nil : upgrade(String(firmware.major)))
    }

    private var allGroups: [SourceGroup] {
        let releases = failed ? [] : IPSWCatalog.groups(firmwares)
        let presets: [MacTemplate] = [.goldenGate, .tahoe, .sequoia, .sonoma]
        let mac = presets.map { preset in
            Tile(source: .macOS(preset), title: "macOS " + String(preset.major),
                 subtitle: preset.codename, icon: CreateSource.macOS(preset).systemIcon,
                 unavailable: preset.major <= hostVersion.majorVersion ? nil : upgrade(String(preset.major)))
        }
        var result = [SourceGroup(id: "mac", title: String(localized: "预装好的系统", locale: locale),
                                  note: String(localized: "开箱即用，用户名和密码都是 admin。", locale: locale), tiles: mac)]

        let installs: [Tile]
        if failed {
            installs = [Tile(source: .latest, title: String(localized: "最新版本", locale: locale),
                             subtitle: "macOS · IPSW", icon: CreateSource.latest.systemIcon)]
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
                        subtitle: description, icon: CreateSource.linux(system).systemIcon)
        }
        linuxTiles.append(Tile(source: .blankLinux, title: String(localized: "空白磁盘", locale: locale),
                               subtitle: String(localized: "从 ISO 安装", locale: locale), icon: CreateSource.blankLinux.systemIcon))
        result.append(SourceGroup(id: "linux", title: "Linux",
                                  note: String(localized: "预装镜像的用户名和密码都是 admin。", locale: locale), tiles: linuxTiles))
        result.append(SourceGroup(id: "custom", title: String(localized: "自定义", locale: locale), tiles: [
            Tile(source: .customURL, title: String(localized: "IPSW 下载地址", locale: locale),
                 subtitle: String(localized: "输入 URL", locale: locale), icon: CreateSource.customURL.systemIcon),
            Tile(source: .localFile, title: String(localized: "本地 IPSW 文件", locale: locale),
                 subtitle: String(localized: "从本机选择", locale: locale), icon: CreateSource.localFile.systemIcon),
            Tile(source: .customImage, title: String(localized: "镜像地址", locale: locale),
                 subtitle: String(localized: "从仓库克隆", locale: locale), icon: CreateSource.customImage.systemIcon)
        ]))
        return result
    }

    // 搜索词按空格拆开，每个词都要出现在分组名、标题、说明或代号里
    private func filtered(_ groups: [SourceGroup]) -> [SourceGroup] {
        let words = search.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return groups }
        return groups.compactMap { group in
            let tiles = group.tiles.filter { tile in
                let text = [group.title, tile.title, tile.subtitle, tile.keywords].joined(separator: " ")
                return words.allSatisfy { text.localizedStandardContains($0) }
            }
            return tiles.isEmpty ? nil : SourceGroup(id: group.id, title: group.title, note: group.note, tiles: tiles)
        }
    }

    private var firstMatch: CreateSource? {
        filtered(allGroups).lazy.flatMap(\.tiles).first { $0.unavailable == nil }?.source
    }

    var body: some View {
        let sections = filtered(allGroups)
        let options = CreatePickerSelection(rows: sections.map { group in
            group.tiles.map { $0.unavailable == nil ? $0.source : nil }
        })
        VStack(spacing: 0) {
            searchField(options: options)
            VStack(alignment: .leading, spacing: Space.xxl) {
                ForEach(sections) { group in
                    sectionView(group, options: options)
                }
                if sections.isEmpty {
                    ContentUnavailableView("没有匹配的系统", image: SolarIconName.search.rawValue,
                                           description: Text("换个关键词试试"))
                        .frame(maxWidth: .infinity).padding(.vertical, Space.xl)
                }
            }
            .padding(.horizontal, Space.xxl).padding(.top, Space.lg).padding(.bottom, Space.xxl)
            .onKeyPress(.leftArrow) { move(.left, options: options) }
            .onKeyPress(.rightArrow) { move(.right, options: options) }
            .onKeyPress(.upArrow) { move(.up, options: options) }
            .onKeyPress(.downArrow) { move(.down, options: options) }
            .onKeyPress(.return) { apply(.confirm, options: options); return .handled }
        }
        .frame(width: 576)
        .fixedSize(horizontal: false, vertical: true)
        .background(TartkitTheme.background)
        .foregroundStyle(TartkitTheme.primaryText)
        // 没有底部按钮，Esc 仍然关闭窗口
        .background {
            Button("关闭", action: onCancel).keyboardShortcut(.cancelAction)
                .hidden().frame(width: 0, height: 0).accessibilityHidden(true)
        }
        .animation(Motion.change(reduceMotion: reduceMotion), value: search)
        .onChange(of: search) { _, _ in
            navigatingByKeyboard = false
            selection = firstMatch
        }
        .onChange(of: focus) { _, value in
            if case .tile(let id) = value, NSApp.currentEvent?.type == .keyDown, NSApp.currentEvent?.keyCode == 48 {
                navigatingByKeyboard = true
                selection = id
            }
        }
        .task { focus = .search }
    }

    private func searchField(options: CreatePickerSelection) -> some View {
        HStack(spacing: Space.sm) {
            SolarIcon(.search, size: 15).foregroundStyle(TartkitTheme.secondaryText)
                .accessibilityHidden(true)
            TextField("搜索系统，例如 Tahoe、Ubuntu、26.1", text: $search)
                .textFieldStyle(.plain).focused($focus, equals: .search)
                .onSubmit {
                    // 版本列表可能在输入后才加载完，回车时再按当前结果取第一个
                    if !options.canAdvance(selection), !search.isEmpty { selection = firstMatch }
                    apply(.confirm, options: options)
                }
                .onKeyPress(.downArrow) {
                    // 已经按搜索结果选好时先落在它上面，否则从第一个开始
                    if options.canAdvance(selection), let selection {
                        navigatingByKeyboard = true
                        focus = .tile(selection)
                        return .handled
                    }
                    return move(.down, options: options)
                }
            if !search.isEmpty {
                Button {
                    search = ""
                    focus = .search
                } label: {
                    SolarIcon(.clear, size: 15)
                }
                .buttonStyle(.plain).foregroundStyle(TartkitTheme.secondaryText).pointerStyle(.link)
                .help("清除搜索").accessibilityLabel("清除搜索")
            }
        }
        .padding(.horizontal, Space.md).frame(height: 40)
        .background(TartkitTheme.surface, in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.control, style: .continuous).strokeBorder(TartkitTheme.border, lineWidth: 0.5)
        }
        .padding(.horizontal, Space.xxl).padding(.top, Space.xs)
    }

    private func move(_ direction: CreatePickerSelection.Direction, options: CreatePickerSelection) -> KeyPress.Result {
        apply(.move(direction), options: options)
        navigatingByKeyboard = selection != nil
        return .handled
    }

    private func apply(_ input: CreatePickerSelection.Input, options: CreatePickerSelection) {
        let result = options.apply(input, to: selection)
        selection = result.selected
        if let source = result.selected {
            if result.advance { onSelect(source) }
            else { focus = .tile(source) }
        }
    }

    private func sectionView(_ group: SourceGroup, options: CreatePickerSelection) -> some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                Text(verbatim: group.title).font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(TartkitTheme.primaryText)
                if let note = group.note {
                    Text(verbatim: note).font(.system(size: 11)).foregroundStyle(TartkitTheme.secondaryText)
                }
                if group.id == "official", loading, !failed { ProgressView().controlSize(.mini) }
            }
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
        let focused = navigatingByKeyboard && selection == entry.source && entry.unavailable == nil
        return Button {
            navigatingByKeyboard = false
            apply(.click(entry.source), options: options)
        } label: {
            VStack(spacing: Space.xs) {
                SystemIcon(name: entry.icon, size: 30)
                VStack(spacing: 2) {
                    Text(verbatim: entry.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                        .foregroundStyle(TartkitTheme.primaryText)
                    Text(verbatim: entry.subtitle).font(.system(size: 10)).lineLimit(1)
                        .foregroundStyle(TartkitTheme.secondaryText)
                }
            }
            .padding(.horizontal, 10).frame(width: 120, height: 92)
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(VMCardStyle(focused: focused))
        .focusable().focusEffectDisabled().focused($focus, equals: .tile(entry.source))
        .disabled(entry.unavailable != nil)
        .opacity(entry.unavailable == nil ? 1 : 0.47)
        .help(Text(verbatim: help))
        .accessibilityLabel(Text(verbatim: entry.title))
        .accessibilityValue(Text(verbatim: entry.unavailable ?? entry.subtitle))
        .accessibilityAddTraits(focused ? .isSelected : [])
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
