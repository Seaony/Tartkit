#if DEBUG
import AppKit
import SwiftUI
import TartCore

@MainActor
enum PanelOpenWindowCheck {
    static func run() async throws {
        guard CommandLine.arguments.contains("--check-panel-open") else { return }
        guard let front = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              front != ProcessInfo.processInfo.processIdentifier, NSApp.setActivationPolicy(.prohibited),
              CGPreflightScreenCaptureAccess() else { throw failure("无法在不激活应用的情况下截屏") }
        let directory = URL(filePath: "/tmp/tartkit-ui-preview/panel-open", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let fixture = try CreateWindowCheck.firmwareFixture()
        let model = AppModel(profileFile: directory.appending(path: "fixture-profiles.json"))
        model.installation = TartInstallation(executable: URL(filePath: "/usr/bin/true"), version: "2.41.1")
        model.locating = false
        let source = checkWindow(titled: false)
        let destination = checkWindow(titled: true)
        defer {
            source.orderOut(nil); source.close()
            destination.orderOut(nil); destination.close()
        }
        let hostSystem = ProcessInfo.processInfo.operatingSystemVersion
        let available = MacTemplate.allCases.filter { $0.major <= hostSystem.majorVersion }
        guard available.count >= 2 else { throw failure("宿主机可选的预装版本少于两项") }
        for dark in [false, true] {
            let suffix = dark ? "dark" : "light"
            let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            NSApp.appearance = appearance
            source.appearance = appearance
            destination.appearance = appearance
            var selection: CreateSource?
            var confirmed: CreateSource?
            let picker = PickerProbe(firmwares: fixture, hostSystem: hostSystem,
                changed: { selection = $0 }, confirmed: { confirmed = $0 })
                .environment(\.locale, Locale(identifier: "zh-Hans"))
                .environment(\.colorScheme, dark ? .dark : .light)
            let targetContent = NSHostingView(rootView: picker)
            destination.contentView = targetContent
            destination.setContentSize(targetContent.fittingSize)
            destination.center()
            for closes in [false, true] {
                let panel = NSHostingView(rootView: PanelView(model: model, closesOnOpen: closes, offline: true))
                source.contentView = panel
                source.setContentSize(panel.fittingSize)
                source.orderBack(nil)
                var steps: [String] = []
                model.openTransfer("create")
                PanelWindowRouting.open("transfer", closesOnOpen: closes, present: { id in
                    steps.append(id)
                    destination.orderBack(nil)
                }, activate: {
                    // 验证生产策略发起了前台请求；探针不能实际夺走用户的前台。
                    steps.append("activate")
                }, dismiss: {
                    steps.append("dismiss")
                    source.orderOut(nil)
                })
                let expected = closes ? ["transfer", "activate", "dismiss"] : ["transfer"]
                guard steps == expected, source.isVisible == !closes, destination.isVisible else {
                    throw failure("面板路由执行顺序或窗口收起状态错误：\(steps)")
                }
                print("\(closes ? "正式" : "预览")策略：\(steps.joined(separator: " → "))，来源面板可见 \(source.isVisible)。")
            }
            try await Task.sleep(for: .milliseconds(250))
            destination.setContentSize(targetContent.fittingSize)
            targetContent.layoutSubtreeIfNeeded()
            destination.displayIfNeeded()
            try await Task.sleep(for: .milliseconds(60))
            try CreateWindowCheck.capture(destination, to: directory.appending(path: "create-open-\(suffix).png"), front: front)
            try key(36, characters: "\r", to: destination)
            try await Task.sleep(for: .milliseconds(80))
            guard selection == nil, confirmed == nil else { throw failure("初开未选择时回车进入了下一步") }
            // 打开时焦点在搜索框：先按下键进入第一张卡片，再右移
            let moves = dark ? 2 : 1
            try key(125, characters: "\u{F701}", to: destination)
            try await Task.sleep(for: .milliseconds(80))
            for _ in 1..<moves {
                try key(124, characters: "\u{F703}", to: destination)
                try await Task.sleep(for: .milliseconds(80))
            }
            let expectedSource = CreateSource.macOS(available[moves - 1])
            guard selection == expectedSource, confirmed == nil else { throw failure("移动选择时错误切换了步骤") }
            try key(36, characters: "\r", to: destination)
            try await Task.sleep(for: .milliseconds(100))
            guard confirmed == expectedSource else { throw failure("回车没有确认所选来源") }
            print("初开未选择，下移进入后右移 \(moves - 1) 次再回车：\(expectedSource.editorTitle)，前台 PID \(front)。")
            destination.orderOut(nil)
        }
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == front, !NSApp.isActive else {
            throw failure("验收期间前台发生变化")
        }
    }

    private struct PickerProbe: View {
        let firmwares: [IPSWFirmware]
        let hostSystem: OperatingSystemVersion
        let changed: (CreateSource?) -> Void
        let confirmed: (CreateSource) -> Void
        @State private var search = ""
        @State private var selection: CreateSource?
        var body: some View {
            CreateSourcePicker(firmwares: firmwares, failed: false, loading: false, hostVersion: hostSystem,
                search: $search, selection: $selection, onSelect: confirmed, onCancel: {})
                .onChange(of: selection) { _, value in changed(value) }
        }
    }

    private static func checkWindow(titled: Bool) -> NSPanel {
        let style: NSWindow.StyleMask = titled ? [.titled, .closable, .miniaturizable, .nonactivatingPanel, .fullSizeContentView]
            : [.nonactivatingPanel, .borderless]
        let window = CreateCheckPanel(contentRect: .zero, styleMask: style, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = true
        window.hidesOnDeactivate = false
        window.isFloatingPanel = false
        window.animationBehavior = .none
        window.collectionBehavior = [.ignoresCycle, .transient]
        if titled {
            window.title = String(localized: "新建虚拟机")
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.titlebarSeparatorStyle = .none
        }
        return window
    }

    private static func key(_ code: UInt16, characters: String, to window: NSWindow) throws {
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero,
            modifierFlags: code == 124 || code == 125 ? [.function, .numericPad] : [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: characters,
            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)
        else { throw failure("未能创建窗口内方向键事件") }
        window.sendEvent(event)
    }

    private static func failure(_ message: String) -> NSError {
        NSError(domain: "Tartkit.PanelOpenWindowCheck", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
#endif
