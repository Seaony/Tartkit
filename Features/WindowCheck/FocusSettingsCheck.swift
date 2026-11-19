#if DEBUG
import AppKit
import SwiftUI
import TartCore

@MainActor
enum FocusSettingsCheck {
    private static let suite = "com.seaony.Tartkit.FocusCheck.\(ProcessInfo.processInfo.processIdentifier)"
    static let defaults = UserDefaults(suiteName: suite)!
    static let model: AppModel = {
        let file = FileManager.default.temporaryDirectory.appending(path: "TartkitFocus-\(ProcessInfo.processInfo.processIdentifier)/profiles.json")
        let model = AppModel(profileFile: file)
        model.installation = TartInstallation(executable: URL(filePath: "/usr/bin/true"), version: "2.41.1")
        model.locating = false
        for (name, os) in [("codeedge-sequoia", "darwin"), ("ubuntu-dev", "linux")] {
            model.machines.append(VM(name: name))
            model.details[name] = VMDetail(os: os, cpu: 4, memoryMB: 8192, diskGB: 50, sizeGB: 29,
                diskFormat: "raw", display: "1440x900pt", macAddress: "", state: .stopped)
        }
        return model
    }()

    static var onlyGeneral: Bool { ProcessInfo.processInfo.environment["TARTKIT_CHECK_SCREEN"] == "general" }
    private static var onlyUpdates: Bool { ProcessInfo.processInfo.environment["TARTKIT_CHECK_SCREEN"] == "updates" }
    private static var destination: URL {
        let output = ProcessInfo.processInfo.environment["TARTKIT_CHECK_OUTPUT"]
        return URL(filePath: output ?? (onlyGeneral ? "/tmp/tartkit-ui-preview/profile-form" : "/tmp/tartkit-ui-preview/fix-focus-settings"),
            directoryHint: .isDirectory)
    }

    static func run() async throws {
        guard CommandLine.arguments.contains("--check-focus-settings") else { return }
        guard let front = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              front != ProcessInfo.processInfo.processIdentifier else { throw error("没有可核对的前台进程") }
        guard CGPreflightScreenCaptureAccess() else { throw error("尚未获准截屏，未请求系统权限") }
        defer { defaults.removePersistentDomain(forName: suite) }
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        let settingsItem = try await settingsMenuItem()
        guard NSApp.setActivationPolicy(.prohibited) else { throw error("无法禁止验收进程激活") }
        try checkFront(front)
        defaults.set("general", forKey: "settings.selectedTab")
        guard let action = settingsItem.action, NSApp.sendAction(action, to: settingsItem.target, from: settingsItem)
        else { throw error("当前进程未能打开系统设置场景") }
        var settings: NSWindow?
        for _ in 0..<30 {
            try await Task.sleep(for: .milliseconds(50))
            try checkFront(front)
            if let window = NSApp.windows.first(where: { $0.toolbar != nil && $0.contentView != nil && $0.frame.width >= 550 }) {
                settings = window
                break
            }
        }
        guard let settings else {
            let windows = NSApp.windows.map { "\(type(of: $0)) \($0.title) \($0.frame.size)" }
            throw error("当前进程未出现包含原生工具栏的设置窗口。\(windows)")
        }
        settings.ignoresMouseEvents = true
        settings.animationBehavior = .none
        settings.orderBack(nil)
        defer { settings.orderOut(nil); settings.close() }
        for dark in [false, true] {
            let suffix = dark ? "dark" : "light"
            let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            NSApp.appearance = appearance
            settings.appearance = appearance
            if let appearance = ProcessInfo.processInfo.environment["TARTKIT_CHECK_APPEARANCE"], appearance != suffix { continue }
            for (index, key) in ["general", "storage", "about"].enumerated() {
                if (onlyGeneral && key != "general") || (onlyUpdates && key == "storage") { continue }
                defaults.set(key, forKey: "settings.selectedTab")
                try await Task.sleep(for: .milliseconds(280))
                guard let toolbar = settings.toolbar, toolbar.isVisible, !toolbar.items.isEmpty else {
                    throw error("系统设置窗口没有可见的 NSToolbar")
                }
                let labels = toolbar.items.map(\.label)
                guard labels == ["通用", "存储", "关于"],
                      toolbar.selectedItemIdentifier == toolbar.items[index].itemIdentifier,
                      settings.title == labels[index], abs(settings.frame.width - 560) < 1
                else { throw error("设置工具栏的当前选择与页面不一致：\(key)") }
                print("原生工具栏 \(labels.joined(separator: " / "))，选中 \(settings.title)。")
                if key == "general" { try verifyNoTextFocus(settings) }
                try capture(settings, name: "settings-\(key)-\(suffix)", front: front)
            }
            if !onlyGeneral && !onlyUpdates { try await checkPanel(dark: dark, front: front) }
        }
        defaults.set("general", forKey: "settings.selectedTab")
        try await Task.sleep(for: .milliseconds(280))
        try await checkTextFocusByTab(settings)
        if onlyUpdates {
            let updates = model.updates
            updates.setAutomaticallyChecksForUpdates(false)
            updates.setAutomaticallyDownloadsUpdates(true)
            updates.checkForUpdates()
            guard !updates.automaticallyChecksForUpdates, updates.automaticallyDownloadsUpdates,
                  updates.lastUpdateCheckDate != nil, updates.message != nil else {
                throw error("自动更新控件或手动检查状态未更新")
            }
            print("离线准备状态中，更新开关和手动检查结果均可更新。")
        }
        try checkFront(front)
        print("全部截图完成，前台 PID \(front)。")
    }

    private static func fieldEditor(_ window: NSWindow) -> NSTextView? {
        guard let editor = window.firstResponder as? NSTextView, editor.isFieldEditor else { return nil }
        return editor
    }

    private static func verifyNoTextFocus(_ window: NSWindow) throws {
        guard fieldEditor(window) == nil, !(window.firstResponder is NSTextField) else {
            throw error("设置首次显示时已有输入框取得焦点")
        }
    }

    private static func checkTextFocusByTab(_ window: NSWindow) async throws {
        // 只让本窗口沿自己的 Tab 顺序移动，不投递键盘事件。
        var visited = Set<ObjectIdentifier>()
        while let responder = window.firstResponder, visited.insert(ObjectIdentifier(responder)).inserted {
            window.selectNextKeyView(nil)
            if fieldEditor(window) != nil { break }
        }
        guard let editor = fieldEditor(window) else { throw error("Tab 顺序未抵达路径输入框") }
        try await Task.sleep(for: .milliseconds(120))
        guard window.firstResponder === editor else { throw error("设置取走了主动选中的输入焦点") }
        print("通用页初开无输入焦点，Tab 顺序可进入路径输入框并保持编辑焦点。")
    }

    private static func settingsMenuItem() async throws -> NSMenuItem {
        for _ in 0..<25 {
            if let item = NSApp.mainMenu?.items.compactMap(\.submenu).flatMap(\.items)
                .first(where: { $0.keyEquivalent == "," && $0.keyEquivalentModifierMask.contains(.command) }) {
                return item
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw error("本进程的菜单尚无设置入口")
    }

    private static func checkPanel(dark: Bool, front: pid_t) async throws {
        let panel = FocusCheckPanel(contentRect: .zero, styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.ignoresCycle, .transient]
        panel.animationBehavior = .none
        panel.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        defer { panel.orderOut(nil); panel.close() }
        model.selected = nil
        let content = NSHostingView(rootView: PanelView(model: model, closesOnOpen: false, offline: true, layoutOverride: true)
            .environment(\.locale, Locale(identifier: "zh-Hans"))
            .environment(\.colorScheme, dark ? .dark : .light))
        panel.contentView = content
        panel.setContentSize(content.fittingSize)
        panel.center()
        panel.orderBack(nil)
        try await Task.sleep(for: .milliseconds(200))
        let suffix = dark ? "dark" : "light"
        guard model.selected == nil, panel.firstResponder is PanelKeyboardAnchor.KeyView,
              let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.numericPad, .function],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil,
                characters: "\u{F701}", charactersIgnoringModifiers: "\u{F701}", isARepeat: false, keyCode: 125)
        else { throw error("面板初开时的键盘接收器或选中状态不符") }
        try capture(panel, name: "panel-open-\(suffix)", front: front)
        // 只送给本窗口自己的第一响应者，不将事件投递给宿主系统。
        panel.sendEvent(event)
        try await Task.sleep(for: .milliseconds(180))
        guard model.selected == model.machines.first?.name else { throw error("面板没有通过方向键选中第一台虚拟机") }
        try capture(panel, name: "panel-keyboard-\(suffix)", front: front)
    }

    private static func capture(_ window: NSWindow, name: String, front: pid_t) throws {
        try checkFront(front)
        guard window.isVisible, window.windowNumber > 0 else { throw error("窗口未显示：\(name)") }
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        print("\(name) 窗口 \(window.windowNumber) 尺寸 \(window.frame.size)，前台 \(front)")
        let file = destination.appending(path: name + ".png")
        let task = Process()
        task.executableURL = URL(filePath: "/usr/sbin/screencapture")
        task.arguments = ["-x", "-o", "-l", String(window.windowNumber), file.path]
        try task.run()
        task.waitUntilExit()
        guard task.terminationStatus == 0, let bitmap = NSBitmapImageRep(data: try Data(contentsOf: file)),
              bitmap.pixelsWide >= Int(window.frame.width), bitmap.pixelsHigh >= Int(window.frame.height)
        else { throw error("窗口截图失败：\(name)") }
        try checkFront(front)
    }

    private static func checkFront(_ front: pid_t) throws {
        guard let observed = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              observed != ProcessInfo.processInfo.processIdentifier,
              !NSApp.isActive, onlyGeneral || onlyUpdates || observed == front else {
            throw error("验收进程成为前台或无法验证前台，已停止")
        }
    }

    private static func error(_ text: String) -> NSError {
        NSError(domain: "Tartkit.FocusSettingsCheck", code: 1, userInfo: [NSLocalizedDescriptionKey: text])
    }
}

private final class FocusCheckPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
#endif
