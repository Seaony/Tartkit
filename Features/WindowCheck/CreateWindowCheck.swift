#if DEBUG
import AppKit
import SwiftUI
import TartCore

@MainActor
enum CreateWindowCheck {
    private static let directory = URL(filePath: "/tmp/tartkit-ui-preview/create-redesign", directoryHint: .isDirectory)

    static func run() async throws {
        guard CommandLine.arguments.contains("--check-create-window") else { return }
        guard let front = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              front != ProcessInfo.processInfo.processIdentifier, NSApp.setActivationPolicy(.prohibited)
        else { throw error("无法在后台验收新建窗口") }
        guard CGPreflightScreenCaptureAccess() else { throw error("没有截屏权限，未请求系统授权") }
        let firmwares = try firmwareFixture()
        print("使用实测 IPSW 清单，\(firmwares.count) 个版本。")
        let model = AppModel(profileFile: directory.appending(path: "fixture-profiles.json"))
        model.installation = TartInstallation(executable: URL(filePath: "/usr/bin/true"), version: "2.41.1")
        model.locating = false
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let states: [(String, CreateWizardPreview)] = [
            ("picker", .picker), ("all-versions", .allVersions), ("macos", .macOS),
            ("official", .official), ("custom-url", .customURL), ("empty-name", .emptyName),
        ]
        let window = CreateCheckPanel(contentRect: .zero,
            styleMask: [.nonactivatingPanel, .titled, .closable, .miniaturizable],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = true
        window.hidesOnDeactivate = false
        window.isFloatingPanel = false
        window.animationBehavior = .none
        window.collectionBehavior = [.transient, .ignoresCycle]
        window.title = String(localized: "新建虚拟机")
        defer { window.orderOut(nil); window.close() }
        for dark in [false, true] {
            let suffix = dark ? "dark" : "light"
            let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            NSApp.appearance = appearance
            window.appearance = appearance
            for (label, state) in states {
                let saveImage = !CommandLine.arguments.contains("--revised-screens")
                    || [.picker, .allVersions, .macOS].contains(state)
                let wizard = CreateWizard(model: model, preview: state, previewFirmwares: firmwares)
                    .environment(\.locale, Locale(identifier: "zh-Hans"))
                    .environment(\.colorScheme, dark ? .dark : .light)
                let host = NSHostingView(rootView: wizard)
                window.contentView = host
                window.setContentSize(host.fittingSize)
                window.center()
                window.orderBack(nil)
                try await Task.sleep(for: .milliseconds(160))
                window.setContentSize(host.fittingSize)
                window.contentView?.layoutSubtreeIfNeeded()
                window.displayIfNeeded()
                try await Task.sleep(for: .milliseconds(80))
                try checkFront(front)
                guard window.isVisible, window.windowNumber > 0, !window.isKeyWindow,
                      host.bounds.width == 576, host.bounds.height > 0, host.bounds.height <= 680,
                      ![.picker, .allVersions].contains(state) || host.bounds.height >= 520,
                      state != .macOS || host.bounds.height < 520 else {
                    throw error("新建向导窗口不可见或内容尺寸异常：\(host.bounds.size)")
                }
                let file = directory.appending(path: "\(label)-\(suffix).png")
                print("内容尺寸：\(label) \(host.bounds.size)")
                if saveImage { try capture(window, to: file, front: front) }
            }
        }
    }

    static func firmwareFixture() throws -> [IPSWFirmware] {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let fixture = root.appending(path: "Packages/TartCore/Tests/TartCoreTests/Fixtures/ipsw-virtualmac.json")
        let firmwares = try IPSWCatalog.decode(Data(contentsOf: fixture))
        guard !firmwares.isEmpty, firmwares.contains(where: { $0.major == 26 }) else {
            throw error("实测清单缺少可展示的 macOS 26 版本")
        }
        return firmwares
    }

    static func capture(_ window: NSWindow, to file: URL, front: pid_t) throws {
        try checkFront(front)
        let process = Process()
        process.executableURL = URL(filePath: "/usr/sbin/screencapture")
        process.arguments = ["-x", "-o", "-l", String(window.windowNumber), file.path]
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0, let bitmap = NSBitmapImageRep(data: try Data(contentsOf: file)),
              bitmap.pixelsWide >= Int(window.frame.width), bitmap.pixelsHigh >= Int(window.frame.height) else {
            throw error("未能截取完整的新建向导窗口：\(file.lastPathComponent)")
        }
        print("\(file.lastPathComponent)：窗口 \(window.windowNumber)，\(bitmap.pixelsWide) × \(bitmap.pixelsHigh) px，前台 PID \(front)。")
        try checkFront(front)
    }

    private static func checkFront(_ expected: pid_t) throws {
        if NSWorkspace.shared.frontmostApplication?.processIdentifier != expected || NSApp.isActive {
            throw error("前台进程变化，停止截图")
        }
    }

    private static func error(_ text: String) -> NSError {
        NSError(domain: "Tartkit.CreateWindowCheck", code: 1, userInfo: [NSLocalizedDescriptionKey: text])
    }
}

final class CreateCheckPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
#endif
