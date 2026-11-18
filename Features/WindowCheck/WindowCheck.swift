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
        let destination = URL(filePath: "/tmp/tartkit-ui-preview/M7", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
        model.installation = TartInstallation(executable: URL(filePath: "/usr/bin/true"), version: "2.41.1")
        model.locating = false
        model.machines = [VM(name: "codeedge-sequoia")]
        model.details["codeedge-sequoia"] = VMDetail(os: "darwin", cpu: 4, memoryMB: 8192, diskGB: 50,
            sizeGB: 29, diskFormat: "raw", display: "1440x900pt", macAddress: "", state: .stopped)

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
        for dark in [false, true] {
            let content = NSHostingView(rootView: PanelView(model: model, closesOnOpen: false, offline: true, layoutOverride: false)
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
            guard workspace.frontmostApplication?.processIdentifier == front, !panel.isKeyWindow,
                  !panel.isMainWindow, panel.isVisible, panel.windowNumber > 0,
                  abs(content.bounds.width - 380) < 1, content.bounds.height > 0, content.bounds.height <= 560
            else {
                throw error("窗口核验失败：预期前台 PID \(front)，实测 \(workspace.frontmostApplication?.processIdentifier ?? -1)，主窗口 \(panel.isMainWindow)，键盘窗口 \(panel.isKeyWindow)，可见 \(panel.isVisible)，窗口号 \(panel.windowNumber)，尺寸 \(content.bounds.size)")
            }

            let name = dark ? "panel-dark" : "panel-light"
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
        guard workspace.frontmostApplication?.processIdentifier == front else { throw error("核验期间前台进程发生变化") }
        print("窗口已收起，前台 PID 仍为 \(front)。")
        if !canCapture { print("窗口截图未测：缺少屏幕录制权限，未请求授权。") }
    }

    private static func error(_ reason: String) -> NSError {
        NSError(domain: "Tartkit.WindowCheck", code: 1, userInfo: [NSLocalizedDescriptionKey: reason])
    }
}
#endif
