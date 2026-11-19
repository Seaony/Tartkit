#if DEBUG
import AppKit
import SwiftUI
import TartCore

@MainActor
enum CreateWindowCheck {
    private static let directory = URL(filePath: "/tmp/tartkit-ui-preview/create-v3", directoryHint: .isDirectory)

    @Observable fileprivate final class Presentation {
        var view = AnyView(EmptyView())
        var id = UUID()
        var title: LocalizedStringKey = "新建虚拟机"
    }

    private static let presentation = Presentation()

    struct Content: View {
        var body: some View {
            presentation.view.id(presentation.id).navigationTitle(presentation.title)
        }
    }

    static func run() async throws {
        guard CommandLine.arguments.contains("--check-create-window") else { return }
        guard let front = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              front != ProcessInfo.processInfo.processIdentifier else { throw error("无法核对当前前台进程") }
        guard CGPreflightScreenCaptureAccess() else { throw error("没有截屏权限，未请求系统授权") }
        let firmwares = try firmwareFixture()
        let model = AppModel(profileFile: directory.appending(path: "fixture-profiles.json"))
        model.installation = TartInstallation(executable: URL(filePath: "/usr/bin/true"), version: "2.41.1")
        model.locating = false
        let vm = VM(name: "codeedge-sequoia")
        model.machines = [vm, VM(name: "macos-sequoia-base")]
        let profile = Profile()
        model.editProfile(vm.name, profile: profile, temporary: false)
        let context = ValidationContext(os: "darwin", hostMajor: 27, supportsNested: true, hasRosetta: true,
            hasMachineIdentifier: true, canProvision: false, macAddress: "86:44:0f:12:49:26", runningMACs: [])
        var clone = TransferDraft(kind: .clone, vm: "macos-sequoia-base")
        clone.name = "sequoia-dev"
        var pages: [(String, AnyView)] = [
            ("picker", .picker), ("selected-official", .selectedOfficial), ("search", .search), ("no-match", .noMatch), ("macos", .macOS), ("official", .official),
        ].map { (name: String, state: CreateWizardPreview) in
            (name, AnyView(CreateWizard(model: model, preview: state, previewFirmwares: firmwares)))
        }
        pages.append(("clone", AnyView(TransferView(model: model, previewDraft: clone, advanced: true))))
        pages.append(("profile", AnyView(ProfileEditor(model: model, previewProfile: profile, previewContext: context))))
        if let name = ProcessInfo.processInfo.environment["TARTKIT_CHECK_SCREEN"] {
            pages = pages.filter { $0.0 == name }
            guard !pages.isEmpty else { throw error("没有对应的验收画面：\(name)") }
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let item = try await newWindowItem()
        guard NSApp.setActivationPolicy(.prohibited) else { throw error("无法禁止验收进程激活") }
        select(pages[0].1, name: pages[0].0, dark: false)
        guard let action = item.action, NSApp.sendAction(action, to: item.target, from: item) else {
            throw error("未能打开本进程的虚拟机操作窗口")
        }
        var shown: NSWindow?
        for _ in 0..<30 {
            try await Task.sleep(for: .milliseconds(50))
            try checkFront(front, allowOtherForegroundChanges: true)
            if let window = NSApp.windows.first(where: { $0.isVisible && $0.styleMask.contains(.titled) && $0.frame.width >= 400 }) {
                shown = window
                break
            }
        }
        guard let window = shown else { throw error("系统未显示虚拟机操作窗口") }
        window.ignoresMouseEvents = true
        window.orderBack(nil)
        defer { window.orderOut(nil); window.close() }
        print("生产窗体 \(type(of: window))，标题 \(window.title)，隐藏标题 \(window.titleVisibility == .hidden)，透明标题栏 \(window.titlebarAppearsTransparent)，完整内容 \(window.styleMask.contains(.fullSizeContentView))，实测清单 \(firmwares.count) 个版本。")
        guard window.titleVisibility == .hidden, window.styleMask.contains(.fullSizeContentView) else {
            throw error("窗口未采用全尺寸内容或隐藏标题样式")
        }
        for dark in [false, true] {
            let suffix = dark ? "dark" : "light"
            if let appearance = ProcessInfo.processInfo.environment["TARTKIT_CHECK_APPEARANCE"], appearance != suffix { continue }
            let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            NSApp.appearance = appearance
            window.appearance = appearance
            for (name, page) in pages {
                select(page, name: name, dark: dark)
                try await Task.sleep(for: .milliseconds(450))
                window.contentView?.layoutSubtreeIfNeeded()
                window.displayIfNeeded()
                try checkFront(front, allowOtherForegroundChanges: true)
                let size = window.contentLayoutRect.size
                guard window.isVisible, window.windowNumber > 0, abs(size.width - 576) < 1,
                      size.height > 120, size.height <= 681 else {
                    throw error("系统窗口尺寸异常：\(name) \(size)，外框 \(window.frame.size)")
                }
                print("\(name) 内容尺寸 \(size)。")
                try capture(window, to: directory.appending(path: "\(name)-\(suffix).png"), front: front, allowOtherForegroundChanges: true)
            }
        }
    }

    private static func select(_ page: AnyView, name: String, dark: Bool) {
        presentation.title = name == "clone" ? "克隆虚拟机" : name == "profile" ? "编辑启动配置" : "新建虚拟机"
        presentation.view = AnyView(page.environment(\.locale, Locale(identifier: "zh-Hans"))
            .environment(\.colorScheme, dark ? .dark : .light))
        presentation.id = UUID()
    }

    private static func newWindowItem() async throws -> NSMenuItem {
        for _ in 0..<25 {
            if let item = NSApp.mainMenu?.items.compactMap(\.submenu).flatMap(\.items)
                .first(where: { $0.keyEquivalent == "n" && $0.keyEquivalentModifierMask.contains(.command) && !$0.isHidden }) {
                return item
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw error("本进程菜单中没有新建虚拟机入口")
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

    static func capture(_ window: NSWindow, to file: URL, front: pid_t, allowOtherForegroundChanges: Bool = false) throws {
        try checkFront(front, allowOtherForegroundChanges: allowOtherForegroundChanges)
        let process = Process()
        process.executableURL = URL(filePath: "/usr/sbin/screencapture")
        process.arguments = ["-x", "-o", "-l", String(window.windowNumber), file.path]
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0, let bitmap = NSBitmapImageRep(data: try Data(contentsOf: file)),
              bitmap.pixelsWide >= Int(window.frame.width), bitmap.pixelsHigh >= Int(window.frame.height) else {
            throw error("未能截取完整的新建向导窗口：\(file.lastPathComponent)")
        }
        let observed = try checkFront(front, allowOtherForegroundChanges: allowOtherForegroundChanges)
        print("\(file.lastPathComponent)：窗口 \(window.windowNumber)，\(bitmap.pixelsWide) × \(bitmap.pixelsHigh) px，前台 PID \(observed)。")
    }

    @discardableResult
    private static func checkFront(_ initial: pid_t, allowOtherForegroundChanges: Bool = false) throws -> pid_t {
        guard let observed = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              !NSApp.isActive, observed != ProcessInfo.processInfo.processIdentifier,
              allowOtherForegroundChanges || observed == initial else {
            throw error("探针成为前台或无法验证前台进程，停止截图")
        }
        if observed != initial { print("前台由 \(initial) 变为 \(observed)，均为其他应用。") }
        return observed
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
