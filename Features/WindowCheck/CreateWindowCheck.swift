#if DEBUG
import AppKit
import SwiftUI
import TartCore

@MainActor
enum CreateWindowCheck {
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
        let screen = ProcessInfo.processInfo.environment["TARTKIT_CHECK_SCREEN"]
        if screen == "menu-icons" {
            try await checkMenuIcons()
            return
        }
        guard let front = NSWorkspace.shared.frontmostApplication?.processIdentifier,
              front != ProcessInfo.processInfo.processIdentifier else { throw error("无法核对当前前台进程") }
        guard CGPreflightScreenCaptureAccess() else { throw error("没有截屏权限，未请求系统授权") }
        let followup = screen == "profile-form-fix2"
        let hardwareAlignmentCheck = screen == "fix5-hardware-alignment"
        let settingsCheck = screen == "fix5-settings" || hardwareAlignmentCheck
        let formCheck = screen == "create-launch" || screen?.hasPrefix("profile-") == true
        let output = ProcessInfo.processInfo.environment["TARTKIT_CHECK_OUTPUT"]
        let directory = URL(filePath: output ?? (formCheck || settingsCheck ? "/tmp/tartkit-ui-preview/profile-form" : "/tmp/tartkit-ui-preview/create-v3"),
                            directoryHint: .isDirectory)
        let firmwares = try firmwareFixture()
        let model = AppModel(profileFile: directory.appending(path: "fixture-profiles.json"))
        model.installation = TartInstallation(executable: URL(filePath: "/usr/bin/true"), version: "2.41.1")
        model.locating = false
        let vm = VM(name: "codeedge-sequoia")
        model.machines = [vm, VM(name: "macos-sequoia-base")]
        let profile = Profile()
        model.editProfile(vm.name, temporary: false)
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
        if formCheck {
            pages = [
                ("create-launch", AnyView(CreateWizard(model: model, preview: .macOS, previewFirmwares: firmwares))),
                ("clone", AnyView(TransferView(model: model, previewDraft: clone, advanced: true))),
            ]
            pages += ProfilePages.tabs.map { tab in
                var fixture = profile
                var host = context
                var selectedModel = model
                switch tab {
                case "display" where followup:
                    fixture.display = .vnc
                case "network":
                    fixture.network.mode = .bridged
                    fixture.network.interface = "en0"
                case "sharing":
                    if followup {
                        let linuxModel = AppModel(profileFile: directory.appending(path: "linux-fixture-profiles.json"))
                        linuxModel.installation = model.installation
                        linuxModel.machines = [VM(name: "linux-test")]
                        linuxModel.editProfile("linux-test", temporary: false)
                        selectedModel = linuxModel
                        host.os = "linux"
                        fixture.rosettaTag = "rosetta"
                    }
                    var directory = Profile.Directory()
                    directory.name = "Projects"
                    directory.path = "/Users/Shared/Projects"
                    fixture.dirs = [directory]
                case "disks":
                    var disk = Profile.Disk()
                    disk.path = followup ? "nbd://localhost:10809/install" : "/Users/Shared/install-arm64.iso"
                    disk.readOnly = true
                    if followup {
                        disk.kind = .nbd
                        fixture.rootDisk.sync = "fsync"
                        fixture.rootDisk.caching = "automatic"
                    }
                    fixture.disks = [disk]
                case "advanced" where followup:
                    fixture.serial.mode = .automatic
                case "advanced":
                    host.canProvision = true
                    var account = Profile.Provisioning()
                    account.username = "tart"
                    fixture.provisioning = account
                default: break
                }
                return ("profile-\(tab)", AnyView(ProfileEditor(model: selectedModel, previewProfile: fixture,
                                                                previewContext: host, previewTab: tab)))
            }
        }
        if settingsCheck {
            pages = try settingsPages(directory: directory, context: context, installation: model.installation)
            if hardwareAlignmentCheck { pages.removeAll { $0.0 != "profile-hardware-stopped" } }
        } else if followup {
            pages.removeAll { $0.0 == "clone" }
        } else if let name = screen, name != "profile-form" {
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
                if settingsCheck { try checkSettingsControls(window, page: name) }
                print("\(name) 内容尺寸 \(size)。")
                try capture(window, to: directory.appending(path: "\(name)-\(suffix).png"), front: front, allowOtherForegroundChanges: true)
            }
        }
    }

    private static func checkSettingsControls(_ window: NSWindow, page: String) throws {
        guard let content = window.contentView else { throw error("虚拟机设置缺少窗口内容") }
        var pending = [content]
        var steppers: [NSStepper] = []
        var capacityFields: [NSTextField] = []
        while let view = pending.popLast() {
            pending.append(contentsOf: view.subviews)
            if let stepper = view as? NSStepper { steppers.append(stepper) }
            if let field = view as? NSTextField, field.isEditable, ["8", "50"].contains(field.stringValue) {
                capacityFields.append(field)
            }
        }
        if page == "profile-temporary" {
            guard steppers.isEmpty, capacityFields.isEmpty else { throw error("临时启动窗口出现了硬件控件") }
            print("临时启动窗口没有 CPU、内存或磁盘容量编辑控件。")
            return
        }
        let editable = page == "profile-hardware-stopped"
        guard steppers.count == 1, steppers.allSatisfy({ $0.isEnabled == editable }),
              Set(capacityFields.map(\.stringValue)) == ["8", "50"],
              capacityFields.allSatisfy({ $0.isEnabled == editable }) else {
            throw error("硬件页的 CPU、内存或磁盘容量控件状态不符：\(page)")
        }
        print("硬件页 CPU、内存和磁盘容量的原生控件\(editable ? "可编辑" : "已禁用")。")
    }

    private static func settingsPages(directory: URL, context: ValidationContext,
                                      installation: TartInstallation?) throws -> [(String, AnyView)] {
        let configuration = try JSONDecoder().decode(VMConfig.self,
            from: Data(#"{"cpuCountMin":2,"memorySizeMin":4294967296,"os":"darwin"}"#.utf8))
        let scenarios: [(name: String, state: VMState, temporary: Bool)] = [
            ("profile-hardware-stopped", .stopped, false),
            ("profile-hardware-running", .running, false),
            ("profile-temporary", .stopped, true),
        ]
        return scenarios.map { scenario in
            let model = AppModel(profileFile: directory.appending(path: "fixture-\(scenario.name).json"))
            let vm = VM(name: "codeedge-sequoia", state: scenario.state)
            let detail = VMDetail(os: "darwin", cpu: 4, memoryMB: 8192, diskGB: 50, sizeGB: 29,
                diskFormat: "raw", display: "1440x900pt", macAddress: context.macAddress, state: scenario.state)
            let initialTab = scenario.temporary ? "display" : "hardware"
            model.installation = installation
            model.locating = false
            model.machines = [vm]
            model.details[vm.name] = detail
            model.editProfile(vm.name, temporary: scenario.temporary, initialTab: initialTab)
            let hardware = scenario.temporary ? nil : HardwareDraft(detail: detail, config: configuration, sshUser: "admin")
            let view = ProfileEditor(model: model, previewProfile: Profile(), previewContext: context,
                                     previewTab: initialTab, previewHardware: hardware)
            return (scenario.name, AnyView(view))
        }
    }

    private static func checkMenuIcons() async throws {
        let newVM = try await newWindowItem()
        let items = NSApp.mainMenu?.items.compactMap(\.submenu).flatMap(\.items) ?? []
        let shortcutItems = ["o", "r", "."].compactMap { shortcut in
            items.first { $0.keyEquivalent == shortcut && $0.keyEquivalentModifierMask.contains(.command) && !$0.isHidden }
        }
        let menuSize = NSSize(width: 13, height: 13)
        let menuItems = [newVM] + shortcutItems
        guard menuItems.count == 4, menuItems.allSatisfy({ item in
            item.image?.isTemplate == true && item.image?.size == menuSize
        }) else {
            throw error("原生菜单的虚拟机操作应使用 13 × 13 pt 的模板图标")
        }
        let assetSize = NSSize(width: 24, height: 24)
        let icons: [SolarIconName] = [.plus, .appWindow, .play, .stop, .tuning]
        guard icons.allSatisfy({ NSImage(named: $0.rawValue)?.size == assetSize }) else {
            throw error("菜单缩放改变了按钮使用的 24 × 24 pt 图标资源")
        }

        try checkPanelMenuStates()
        try checkManagerMenuStates()
        let scratch = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let model = AppModel(profileFile: scratch.appending(path: "profiles.json"))
        model.machines = [VM(name: "running", state: .running), VM(name: "stopped"), VM(name: "suspended", state: .suspended)]
        guard !model.requestManagerNameEdit("running", renaming: true), model.pendingManagerNameEdit == nil,
              model.requestManagerNameEdit("stopped", renaming: false), model.selected == "stopped",
              model.pendingManagerNameEdit == ManagerNameEditRequest(name: "stopped", renaming: false),
              model.requestManagerNameEdit("suspended", renaming: true),
              model.pendingManagerNameEdit == ManagerNameEditRequest(name: "suspended", renaming: true) else {
            throw error("面板改名或删除请求未保护运行中的虚拟机或未选中确认目标")
        }
        print("4 个原生菜单项均使用 13 × 13 pt 模板图标，共用资源保持 24 × 24 pt。运行中的虚拟机不能发起改名或删除。")
    }

    private static func checkPanelMenuStates() throws {
        let fixtures: [(VMState, Bool, Bool, Bool, [[PanelVMAction]])] = [
            (.stopped, false, false, false, [[.start, .temporary], [.manager, .settings, .rename], [.delete]]),
            (.running, false, true, true, [[.stop, .forceStop, .suspend], [.copyIP, .ssh, .screenSharing], [.manager, .settings]]),
            (.running, false, false, false, [[.stop, .forceStop], [.manager, .settings]]),
            (.suspended, false, true, true, [[.resume], [.manager, .settings, .rename], [.delete]]),
            (.running, true, true, true, [[.copyIP, .ssh, .screenSharing], [.manager, .settings]]),
            (.stopped, true, false, false, [[.manager, .settings]]),
            (.suspended, true, false, false, [[.manager, .settings]]),
        ]
        for (state, busy, hasAddress, canSuspend, expected) in fixtures {
            guard PanelVMAction.groups(state: state, busy: busy, hasAddress: hasAddress, canSuspend: canSuspend) == expected else {
                throw error("面板菜单项或分组顺序不符：\(state.rawValue)，忙碌 \(busy)，有 IP \(hasAddress)，可挂起 \(canSuspend)")
            }
        }
        print("面板右键菜单通过 7 组顺序断言，覆盖停止、运行、挂起、忙碌和 IP/挂起能力。")
    }

    private static func checkManagerMenuStates() throws {
        let files: [(VMState, Bool, Bool, [ManagerView.MoreFileAction])] = [
            (.running, false, false, [.clone, .export, .reveal]),
            (.running, false, true, [.reveal]),
            (.stopped, false, true, [.clone, .export, .push, .rename, .reveal, .delete]),
            (.suspended, false, false, [.clone, .export, .push, .rename, .reveal, .delete]),
            (.suspended, false, true, [.push, .rename, .reveal, .delete]),
            (.stopped, true, false, [.reveal]),
        ]
        for (state, busy, stacked, expected) in files {
            guard ManagerView.moreFileActions(state: state, busy: busy, stacked: stacked) == expected else {
                throw error("管理菜单的文件操作不符：\(state.rawValue)，忙碌 \(busy)，堆叠盘 \(stacked)")
            }
        }
        let connections: [(Bool, Bool, Bool, Bool, [OverviewActions.Action])] = [
            (false, true, true, true, []),
            (true, true, false, true, [.ssh, .screenSharing, .installAgent]),
            (true, false, false, true, [.installAgent]),
            (true, false, true, true, [.guestCommand, .guestShell]),
            (true, true, true, false, [.ssh, .screenSharing]),
        ]
        for (running, ip, agent, tart, expected) in connections {
            guard OverviewActions.availableActions(running: running, hasIP: ip, hasGuestAgent: agent,
                                                   hasInstallation: tart) == expected else {
                throw error("管理菜单的连接操作不符：运行 \(running)，有 IP \(ip)，有代理 \(agent)，已安装 tart \(tart)")
            }
        }
        print("管理菜单通过 6 组文件操作和 5 组连接操作断言。")
    }

    private static func select(_ page: AnyView, name: String, dark: Bool) {
        switch name {
        case "clone": presentation.title = "克隆虚拟机"
        case "profile-temporary": presentation.title = "用临时设置启动"
        case let name where name.hasPrefix("profile"): presentation.title = "虚拟机设置"
        default: presentation.title = "新建虚拟机"
        }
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
