import SwiftUI
import TartCore

struct CreateSourcePicker: View {
    let firmwares: [IPSWFirmware]
    let failed: Bool
    let loading: Bool
    let hostVersion: OperatingSystemVersion
    @Binding var expanded: Bool
    let onSelect: (CreateSource) -> Void
    let onCancel: () -> Void

    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focusedID: String?
    @State private var keyboardNavigation = false
    @State private var keyboardID: String?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: Space.sm), count: 4)
    private let disclosureID = "all-versions"

    private struct Tile: Identifiable {
        let id: String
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

    private func firmwareTile(_ firmware: IPSWFirmware, grouped: Bool) -> Tile {
        let amount = size(firmware.size)
        let date = firmware.date.formatted(.dateTime.locale(locale).year().month().day())
        return Tile(id: (grouped ? "version/" : "latest/") + firmware.id, source: .official(firmware),
                    title: firmware.version, subtitle: grouped ? firmware.build + " · " + amount : amount,
                    icon: .download, color: "teal", help: [firmware.version, firmware.build, date, amount].joined(separator: " · "),
                    unavailable: firmware.isAvailable(on: hostVersion) ? nil : upgrade(firmware.version))
    }

    private var groups: [SourceGroup] {
        let releases = failed ? [] : IPSWCatalog.groups(firmwares)
        let presets: [MacTemplate] = [.goldenGate, .tahoe, .sequoia, .sonoma]
        let mac = presets.map { preset in
            Tile(id: "mac/" + preset.slug, source: .macOS(preset), title: "macOS " + String(preset.major),
                 subtitle: preset.codename, icon: .macVM, color: "blue",
                 unavailable: preset.major <= hostVersion.majorVersion ? nil : upgrade(String(preset.major)))
        }
        var result = [SourceGroup(id: "mac", title: String(localized: "预装好的系统", locale: locale),
                                  note: String(localized: "开箱即用，用户名和密码都是 admin。", locale: locale), tiles: mac)]

        let installs: [Tile]
        if failed {
            installs = [Tile(id: "latest", source: .latest, title: String(localized: "最新版本", locale: locale),
                             subtitle: "macOS · IPSW", icon: .download, color: "teal")]
        } else {
            installs = releases.map { firmwareTile($0.latest, grouped: false) }
        }
        result.append(SourceGroup(id: "official", title: String(localized: "官方安装镜像", locale: locale),
                                  note: String(localized: "全新系统，首次启动要走设置向导。", locale: locale), tiles: installs))
        if expanded {
            for release in releases {
                result.append(SourceGroup(id: "group/" + String(release.major), title: "macOS " + String(release.major),
                                          tiles: release.versions.map { firmwareTile($0, grouped: true) }))
            }
        }

        let linux: [LinuxTemplate] = [.ubuntu2404, .ubuntu2204, .debian, .fedora]
        var linuxTiles = linux.map {
            Tile(id: "linux/" + $0.image, source: .linux($0), title: $0.title,
                 subtitle: String(localized: "预装系统", locale: locale), icon: .linuxVM, color: "orange")
        }
        linuxTiles.append(Tile(id: "blank", source: .blankLinux, title: String(localized: "空白磁盘", locale: locale),
                               subtitle: String(localized: "从 ISO 安装", locale: locale), icon: .storage, color: "gray"))
        result.append(SourceGroup(id: "linux", title: "Linux", tiles: linuxTiles))
        result.append(SourceGroup(id: "custom", title: String(localized: "自定义", locale: locale), tiles: [
            Tile(id: "url", source: .customURL, title: String(localized: "IPSW 下载地址", locale: locale),
                 subtitle: String(localized: "输入 URL", locale: locale), icon: .download, color: "blue"),
            Tile(id: "file", source: .localFile, title: String(localized: "本地 IPSW 文件", locale: locale),
                 subtitle: String(localized: "从本机选择", locale: locale), icon: .folder, color: "purple"),
            Tile(id: "oci", source: .customImage, title: String(localized: "镜像地址", locale: locale),
                 subtitle: String(localized: "从仓库克隆", locale: locale), icon: .registry, color: "teal")
        ]))
        return result
    }

    private var hasDisclosure: Bool { !failed && !firmwares.isEmpty }

    var body: some View {
        let sections = groups
        VStack(spacing: 0) {
            WindowHeading(icon: .cube, title: "新建虚拟机", subtitle: String(localized: "选择系统版本，再填写虚拟机名称和配置。", locale: locale))
            ViewThatFits(in: .vertical) {
                pickerContent(sections)
                ScrollViewReader { reader in
                    ScrollView { pickerContent(sections) }
                        .onAppear {
                            if expanded { reader.scrollTo(disclosureID, anchor: .top) }
                        }
                        .onChange(of: keyboardID) { _, target in
                            guard keyboardNavigation, let target else { return }
                            reader.scrollTo(target)
                            // 先让滚动区加载目标磁贴，再交给它接收后续按键。
                            Task { @MainActor in
                                await Task.yield()
                                if keyboardID == target { focusedID = target }
                            }
                        }
                        .onChange(of: expanded) { _, value in
                            if value { withAnimation(Motion.change(reduceMotion: reduceMotion)) { reader.scrollTo(disclosureID, anchor: .top) } }
                        }
                }
            }
            TartkitActionBar {
                Spacer()
                Button("取消", action: onCancel).keyboardShortcut(.cancelAction)
            }
        }
        .frame(minWidth: 560, idealWidth: 600, maxWidth: 720)
        .frame(maxHeight: NSScreen.main.map {
            NSWindow.contentRect(forFrameRect: $0.visibleFrame, styleMask: [.titled, .closable, .miniaturizable]).height
        } ?? 800)
        .fixedSize(horizontal: false, vertical: true)
        .background(TartkitTheme.background)
        .foregroundStyle(TartkitTheme.primaryText)
        .background(PanelKeyboardAnchor { code in initialKey(code, sections: sections) })
        .onChange(of: focusedID) { _, id in
            if let id, NSApp.currentEvent?.type == .keyDown {
                keyboardNavigation = true
                keyboardID = id
            }
        }
        .onKeyPress(.leftArrow) { move(horizontal: -1, sections: sections) }
        .onKeyPress(.rightArrow) { move(horizontal: 1, sections: sections) }
        .onKeyPress(.upArrow) { move(vertical: -1, sections: sections) }
        .onKeyPress(.downArrow) { move(vertical: 1, sections: sections) }
        .onKeyPress(.return) { choose(in: sections) }
    }

    private func pickerContent(_ sections: [SourceGroup]) -> some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            ForEach(sections) { section in sectionView(section) }
        }
        .padding(.horizontal, Space.xxl).padding(.vertical, Space.md)
    }

    private func sectionView(_ group: SourceGroup) -> some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                Text(verbatim: group.title).font(.system(size: 12, weight: .semibold))
                if let note = group.note { Text(verbatim: note).font(.system(size: 11)) }
                if group.id == "official", loading, !group.tiles.isEmpty, !failed {
                    ProgressView().controlSize(.mini)
                }
            }
            .foregroundStyle(TartkitTheme.secondaryText)
            .padding(.horizontal, Space.xs)
            if group.id == "official", failed {
                Text("暂时取不到版本列表").font(.caption).foregroundStyle(TartkitTheme.secondaryText)
                    .padding(.horizontal, Space.xs)
            } else if group.id == "official", group.tiles.isEmpty {
                HStack(spacing: Space.sm) {
                    ProgressView().controlSize(.small)
                    Text("正在获取版本列表…").font(.caption).foregroundStyle(TartkitTheme.secondaryText)
                }.padding(.horizontal, Space.xs)
            }
            LazyVGrid(columns: columns, spacing: Space.md) {
                ForEach(group.tiles) { entry in tile(entry) }
            }
            if group.id == "official", hasDisclosure {
                Button {
                    keyboardNavigation = false
                    expanded.toggle()
                } label: {
                    HStack(spacing: Space.xs) {
                        Text("全部版本")
                        PhIcon(.chevron, size: 11).rotationEffect(.degrees(expanded ? 0 : -90))
                    }
                }
                .buttonStyle(FlatButtonStyle(focusOverride: keyboardNavigation && focusedID == disclosureID))
                .focusable().focusEffectDisabled().focused($focusedID, equals: disclosureID)
                .id(disclosureID)
            }
        }
    }

    private func tile(_ entry: Tile) -> some View {
        let full = entry.help.isEmpty ? entry.title + " · " + entry.subtitle : entry.help
        let help = entry.unavailable.map { full + "\n" + $0 } ?? full
        let focused = keyboardNavigation && focusedID == entry.id
        return Button {
            keyboardNavigation = false
            onSelect(entry.source)
        } label: {
            VStack(spacing: Space.xs) {
                PhIcon(entry.icon, size: 30).foregroundStyle(TartkitTheme.locationColor(entry.color))
                VStack(spacing: 2) {
                    Text(verbatim: entry.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                        .foregroundStyle(TartkitTheme.primaryText)
                    Text(verbatim: entry.subtitle).font(.system(size: 10)).lineLimit(1)
                        .foregroundStyle(TartkitTheme.secondaryText)
                }
            }
            .padding(.horizontal, 10).frame(maxWidth: .infinity).frame(height: 92)
            .contentShape(.rect(cornerRadius: 10))
        }
        .buttonStyle(VMCardStyle(focused: focused))
        .focusable().focusEffectDisabled().focused($focusedID, equals: entry.id)
        .disabled(entry.unavailable != nil)
        .opacity(entry.unavailable == nil ? 1 : 0.47)
        .help(Text(verbatim: help))
        .accessibilityLabel(Text(verbatim: entry.title))
        .accessibilityValue(Text(verbatim: entry.unavailable ?? entry.subtitle))
        .accessibilityAddTraits(focused ? .isSelected : [])
        .id(entry.id)
    }

    // 末行不足四列时也按画面中的实际列寻找目标，跳过宿主机不能运行的版本。
    private func move(horizontal: Int = 0, vertical: Int = 0, sections: [SourceGroup]) -> KeyPress.Result {
        var rows: [[String?]] = []
        for section in sections {
            let ids = section.tiles.map { $0.unavailable == nil ? $0.id : nil }
            for start in stride(from: 0, to: ids.count, by: columns.count) {
                rows.append(Array(ids[start..<min(ids.count, start + columns.count)]))
            }
            if section.id == "official", hasDisclosure { rows.append([disclosureID]) }
        }
        let eligible = rows.flatMap { $0.compactMap { $0 } }
        guard let first = eligible.first else { return .ignored }
        var target = first
        if let id = focusedID ?? keyboardID ?? (expanded && hasDisclosure ? disclosureID : nil), let at = eligible.firstIndex(of: id) {
            if horizontal != 0 {
                target = eligible[min(max(0, at + horizontal), eligible.count - 1)]
            } else if let row = rows.firstIndex(where: { $0.contains(id) }), let column = rows[row].firstIndex(of: id) {
                target = id
                var next = row + vertical
                while rows.indices.contains(next) {
                    let valid = rows[next].indices.filter { rows[next][$0] != nil }
                    if let nearest = valid.min(by: { abs($0 - column) < abs($1 - column) }), let found = rows[next][nearest] {
                        target = found
                        break
                    }
                    next += vertical
                }
            }
        }
        keyboardNavigation = true
        keyboardID = target
        focusedID = target
        return .handled
    }

    private func choose(in sections: [SourceGroup]) -> KeyPress.Result {
        if focusedID == disclosureID, hasDisclosure {
            expanded.toggle()
            return .handled
        }
        guard let id = focusedID, let entry = sections.lazy.flatMap(\.tiles).first(where: { $0.id == id }),
              entry.unavailable == nil else { return .ignored }
        onSelect(entry.source)
        return .handled
    }

    private func initialKey(_ code: UInt16, sections: [SourceGroup]) -> Bool {
        switch code {
        case 123: return move(horizontal: -1, sections: sections) == .handled
        case 124: return move(horizontal: 1, sections: sections) == .handled
        case 125: return move(vertical: 1, sections: sections) == .handled
        case 126: return move(vertical: -1, sections: sections) == .handled
        case 36, 76: return choose(in: sections) == .handled
        case 53: onCancel(); return true
        default: return false
        }
    }
}
