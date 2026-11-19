#if DEBUG
import AppKit
import CoreGraphics
import SwiftUI
import TartCore

private final class CheckPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
enum WindowCheck {
    static func run(model: AppModel) async throws {
        guard CommandLine.arguments.contains("--check-window") else { return }
        let workspace = NSWorkspace.shared
        guard let front = workspace.frontmostApplication?.processIdentifier,
              front != ProcessInfo.processInfo.processIdentifier else {
            throw error("无法在后台核验窗口")
        }
        let environment = ProcessInfo.processInfo.environment
        let screen = environment["TARTKIT_CHECK_SCREEN"]
        let checkIcons = screen == "vm-icons"
        let checkSolar = screen == "solar-icons"
        let checkOverview = screen == "fix5-overview"
        let destination = URL(filePath: environment["TARTKIT_CHECK_OUTPUT"] ?? "/tmp/tartkit-ui-preview/M7",
                              directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        model.installation = TartInstallation(executable: URL(filePath: "/usr/bin/true"), version: "2.41.1")
        model.locating = false
        let examples: [(String, String, VMState, String?)] = checkIcons || checkSolar || checkOverview ? [
            ("codeedge-sequoia", "darwin", .running, nil),
            ("ubuntu-dev", "linux", .stopped, "SystemIcon-ubuntu"),
            ("sonoma-build", "darwin", .suspended, "SystemIcon-macos14"),
            ("linux-test", "linux", .stopped, nil),
        ] : [("codeedge-sequoia", "darwin", .stopped, nil)]
        model.machines = examples.map { VM(name: $0.0, state: $0.2) }
        for (name, os, state, icon) in examples {
            model.details[name] = VMDetail(os: os, cpu: 4, memoryMB: 8192, diskGB: 50, sizeGB: 29,
                diskFormat: "raw", display: "1440x900pt", macAddress: "", state: state)
            if let icon {
                try model.store?.saveCreatedProfile(Profile(), for: name, password: nil, systemIcon: icon)
            }
        }

        guard NSApp.setActivationPolicy(.prohibited) else { throw error("无法禁止验收进程激活") }
        if checkOverview {
            guard CGPreflightScreenCaptureAccess() else { throw error("没有截屏权限，未请求系统授权") }
            try await captureManager(model: model, destination: destination, front: front)
            return
        }
        let panel = CheckPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.ignoresCycle, .transient]
        defer { panel.orderOut(nil); panel.close() }

        let canCapture = CGPreflightScreenCaptureAccess()
        for (list, dark) in (checkIcons ? [false, true] : [false]).flatMap({ list in [false, true].map { (list, $0) } }) {
            let content = NSHostingView(rootView: PanelView(model: model, closesOnOpen: false, offline: true, layoutOverride: list)
                .environment(\.locale, Locale(identifier: "zh-Hans"))
                .environment(\.colorScheme, dark ? .dark : .light))
            panel.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            panel.contentView = content
            panel.setContentSize(content.fittingSize)
            panel.center()
            panel.orderBack(nil)
            content.layoutSubtreeIfNeeded()
            panel.displayIfNeeded()
            try await Task.sleep(for: .milliseconds(160))
            guard checkIcons || checkSolar ? !NSApp.isActive : workspace.frontmostApplication?.processIdentifier == front,
                  !panel.isKeyWindow,
                  !panel.isMainWindow, panel.isVisible, panel.windowNumber > 0,
                  abs(content.bounds.width - 380) < 1, content.bounds.height > 0, content.bounds.height <= 560
            else {
                throw error("窗口核验失败：预期前台 PID \(front)，实测 \(workspace.frontmostApplication?.processIdentifier ?? -1)，主窗口 \(panel.isMainWindow)，键盘窗口 \(panel.isKeyWindow)，可见 \(panel.isVisible)，窗口号 \(panel.windowNumber)，尺寸 \(content.bounds.size)")
            }

            let layout = checkIcons ? (list ? "list-" : "grid-") : ""
            let name = "panel-\(layout)\(dark ? "dark" : "light")"
            let windowNumber = panel.windowNumber
            print("\(name)：窗口 \(windowNumber)，\(Int(content.bounds.width)) × \(Int(content.bounds.height)) pt，前台 PID \(front)。")
            guard canCapture else { continue }
            let file = destination.appending(path: name + ".png")
            let capture = Process()
            capture.executableURL = URL(filePath: "/usr/sbin/screencapture")
            capture.arguments = ["-x", "-o", "-l", String(windowNumber), file.path]
            try capture.run()
            capture.waitUntilExit()
            guard capture.terminationStatus == 0, let bitmap = NSBitmapImageRep(data: try Data(contentsOf: file)),
                  bitmap.pixelsWide >= 380, bitmap.pixelsHigh >= Int(content.bounds.height)
            else { throw error("系统未能截取 Tartkit 的独立窗口") }
            print("\(file.path)：\(bitmap.pixelsWide) × \(bitmap.pixelsHigh) px。")
        }
        panel.orderOut(nil)
        if checkSolar && canCapture {
            try await captureManager(model: model, destination: destination, front: front)
        }
        guard checkIcons || checkSolar ? !NSApp.isActive : workspace.frontmostApplication?.processIdentifier == front
        else { throw error("核验窗口的前台校验失败") }
        print("窗口已收起，验收进程保持在后台。")
        if !canCapture { print("窗口截图未测：缺少屏幕录制权限，未请求授权。") }
    }

    private static func captureManager(model: AppModel, destination: URL, front: pid_t) async throws {
        model.selected = model.machines.first(where: { $0.state == .stopped })?.name
        let configuration = try JSONDecoder().decode(VMConfig.self,
            from: Data(#"{"cpuCountMin":2,"memorySizeMin":4294967296,"os":"linux"}"#.utf8))
        let window = CheckPanel(contentRect: CGRect(x: 0, y: 0, width: 900, height: 590),
            styleMask: [.titled, .closable, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = true
        window.hidesOnDeactivate = false
        window.animationBehavior = .none
        window.title = String(localized: "虚拟机管理")
        window.center()
        defer { window.orderOut(nil); window.close() }
        for dark in [false, true] {
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.contentView = NSHostingView(rootView: ManagerView(model: model, offline: true, previewConfig: configuration)
                .environment(\.locale, Locale(identifier: "zh-Hans"))
                .environment(\.colorScheme, dark ? .dark : .light))
            window.orderBack(nil)
            try await Task.sleep(for: .milliseconds(220))
            let file = destination.appending(path: "manager-\(dark ? "dark" : "light").png")
            try CreateWindowCheck.capture(window, to: file, front: front, allowOtherForegroundChanges: true)
        }
    }

    private static func error(_ reason: String) -> NSError {
        NSError(domain: "Tartkit.WindowCheck", code: 1, userInfo: [NSLocalizedDescriptionKey: reason])
    }
}
#endif
