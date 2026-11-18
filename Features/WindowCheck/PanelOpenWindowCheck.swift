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
            let picker = CreateSourcePicker(firmwares: fixture, failed: false, loading: false,
                hostVersion: hostSystem, expanded: .constant(false), onSelect: { selection = $0 }, onCancel: {})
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
            if dark {
                try key(124, characters: "\u{F703}", to: destination)
                try await Task.sleep(for: .milliseconds(80))
            }
            try key(36, characters: "\r", to: destination)
            try await Task.sleep(for: .milliseconds(100))
            let expectedSource = CreateSource.macOS(available[dark ? 1 : 0])
            guard selection == expectedSource else { throw failure("打开后键盘选择不符：\(String(describing: selection))") }
            print("\(dark ? "右移后回车" : "初开直接回车")：\(expectedSource.detailTitle)，前台 PID \(front)。")
            destination.orderOut(nil)
        }
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == front, !NSApp.isActive else {
            throw failure("验收期间前台发生变化")
        }
    }

    private static func checkWindow(titled: Bool) -> NSPanel {
        let style: NSWindow.StyleMask = titled ? [.titled, .closable, .miniaturizable, .nonactivatingPanel]
            : [.nonactivatingPanel, .borderless]
        let window = CreateCheckPanel(contentRect: .zero, styleMask: style, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = true
        window.hidesOnDeactivate = false
        window.isFloatingPanel = false
        window.animationBehavior = .none
        window.collectionBehavior = [.ignoresCycle, .transient]
        if titled { window.title = String(localized: "新建虚拟机") }
        return window
    }

    private static func key(_ code: UInt16, characters: String, to window: NSWindow) throws {
        guard let event = NSEvent.keyEvent(with: .keyDown, location: .zero,
            modifierFlags: code == 124 ? [.function, .numericPad] : [], timestamp: ProcessInfo.processInfo.systemUptime,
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
