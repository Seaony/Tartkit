import SwiftUI
import TartCore
import Virtualization

struct ProfilePages: View {
    static let tabs = ["display", "boot", "network", "sharing", "disks", "devices", "advanced"]
    static let settingsTabs = ["hardware"] + tabs

    @Binding var tab: String
    @Binding var profile: Profile
    @Binding var password: String
    let context: ValidationContext?
    var persistsProfile = true
    var preview: Bool = false
    var hardware: AnyView?
    @State private var interfaces: [String] = []
    @State private var hasSoftnet = false

    static func tabTitle(_ tab: String) -> String {
        switch tab {
        case "hardware": String(localized: "硬件")
        case "display": String(localized: "画面")
        case "boot": String(localized: "启动方式")
        case "network": String(localized: "网络")
        case "sharing": String(localized: "共享")
        case "disks": String(localized: "磁盘")
        case "devices": String(localized: "设备")
        default: String(localized: "高级")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            ChoiceButtons(options: hardware == nil ? Self.tabs : Self.settingsTabs,
                          selection: $tab, title: Self.tabTitle, equalWidth: true)
            if tab == "hardware" {
                hardware
            } else if let context {
                if ["display", "boot", "network"].contains(tab) {
                    BasicProfileTab(tab: tab, profile: $profile, interfaces: preview ? ["en0", "en1"] : interfaces,
                                    hasSoftnet: hasSoftnet, resuming: context.resuming)
                } else {
                    AdvancedProfileTab(tab: tab, profile: $profile, password: $password, context: context,
                                       persistsProfile: persistsProfile)
                }
            }
        }
        .toggleStyle(TartkitFormSwitchStyle())
        .task(id: tab) {
            guard !preview, tab == "network" else { return }
            // 和 tart 使用同一份宿主机网卡列表，新建前也能读取。
            interfaces = VZBridgedNetworkInterface.networkInterfaces.map(\.identifier)
            hasSoftnet = ["/opt/homebrew/bin/softnet", "/usr/local/bin/softnet", NSHomeDirectory() + "/.local/bin/softnet"]
                .contains { FileManager.default.isExecutableFile(atPath: $0) }
        }
    }
}

struct ProfileEditor: View {
    @Bindable var model: AppModel
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var profile = Profile()
    @State private var password = ""
    @State private var tab = "display"
    @State private var context: ValidationContext?
    @State private var error: String?
    @State private var hardware: HardwareDraft?
    @State private var hardwareError: String?
    @State private var savedSSHUser = "admin"
    @State private var pendingSSHUser: String?
    @State private var saving = false
    @State private var confirmingHardware = false
    private let isPreview: Bool

    init(model: AppModel, previewProfile: Profile? = nil, previewContext: ValidationContext? = nil,
         previewTab: String = "display", previewHardware: HardwareDraft? = nil) {
        self.model = model
        _profile = State(initialValue: previewProfile ?? Profile())
        _context = State(initialValue: previewContext)
        _tab = State(initialValue: previewTab)
        _hardware = State(initialValue: previewHardware)
        _savedSSHUser = State(initialValue: previewHardware?.sshUser ?? "admin")
        isPreview = previewContext != nil
    }

    private var vm: VM? { model.machines.first { $0.name == model.editorVM } }
    private var issues: [ProfileIssue] {
        context.map { ProfileValidator.validate(profile, context: $0, password: password) } ?? []
    }

    private var hasHardwareChanges: Bool {
        guard let hardware else { return false }
        return hardware != HardwareDraft(detail: hardware.detail, config: hardware.config, sshUser: savedSSHUser)
    }

    @ViewBuilder private func hardwarePage(_ vm: VM) -> some View {
        if let draft = Binding($hardware) {
            HardwareSettingsPage(model: model, vm: vm, draft: draft, editable: vm.state == .stopped)
        } else if let hardwareError {
            Text(verbatim: hardwareError).font(.caption).foregroundStyle(TartkitTheme.error)
                .textSelection(.enabled)
        } else {
            ProgressView().controlSize(.small)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            if let vm {
                EditorHeading(icon: .gear,
                              title: model.temporaryProfile ? "用临时设置启动" : "虚拟机设置", subtitle: vm.name,
                              systemIcon: model.systemIconName(for: vm.name, os: context?.os))
                    .fixedSize(horizontal: false, vertical: true)
                EditorFormBody {
                    if model.temporaryProfile {
                        Text("这些设置只用于这次启动，不会保存。")
                            .font(.callout).foregroundStyle(TartkitTheme.secondaryText)
                    }
                    ProfilePages(tab: $tab, profile: $profile, password: $password, context: context,
                                 persistsProfile: !model.temporaryProfile, preview: isPreview,
                                 hardware: model.temporaryProfile ? nil : AnyView(hardwarePage(vm)))
                    if tab != "hardware" {
                        CommandBar(context: model.commandContext, arguments: profile.runArguments(
                            vm: vm.name, password: password.isEmpty ? nil : "••••", resuming: vm.state == .suspended))
                    }
                }
                EditorActionBar(onCancel: { dismissWindow(id: "profile") }) {
                    if let error {
                        Text(verbatim: error).font(.caption).foregroundStyle(TartkitTheme.error)
                            .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    } else if let issue = issues.first {
                        Text(LocalizedStringKey(issue.rawValue)).font(.caption).foregroundStyle(TartkitTheme.error)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: Space.md)
                    Button {
                        if let hardware, hardware.randomSerial || hardware.replacement != nil {
                            confirmingHardware = true
                        } else {
                            apply(vm)
                        }
                    } label: {
                        Label {
                            Text(model.temporaryProfile ? "启动" : "保存")
                        } icon: {
                            SolarIcon(model.temporaryProfile ? .play : .check, size: 14)
                        }
                    }
                    .buttonStyle(FlatButtonStyle(prominent: true)).keyboardShortcut(.defaultAction)
                    .disabled(context == nil || !issues.isEmpty || model.busy.contains(vm.name)
                              || (hasHardwareChanges && (vm.state != .stopped || hardware?.validation != nil)))
                }
                .fixedSize(horizontal: false, vertical: true)
                .sheet(isPresented: $confirmingHardware) {
                    if let hardware {
                        HardwareChangeConfirmation(replacesDisk: hardware.replacement != nil, resetsSerial: hardware.randomSerial) {
                            confirmingHardware = false
                            apply(vm)
                        }
                    }
                }
            } else {
                Text("选择虚拟机").foregroundStyle(TartkitTheme.secondaryText)
            }
        }
        .foregroundStyle(TartkitTheme.primaryText)
        .tint(TartkitTheme.accent)
        .background(TartkitTheme.background)
        .frame(width: 576)
        .frame(maxHeight: 680)
        .fixedSize(horizontal: false, vertical: true)
        .disabled(saving)
        .interactiveDismissDisabled(saving)
        .task(id: model.editorRequest) {
            guard !isPreview, let vm else { return }
            context = nil
            password = ""
            error = nil
            hardware = nil
            hardwareError = nil
            pendingSSHUser = nil
            saving = false
            confirmingHardware = false
            tab = model.temporaryProfile ? "display" : model.editorInitialTab
            profile = model.profile(for: vm.name)
            do {
                if model.details[vm.name] == nil, let client = model.client {
                    let detail = try await client.get(vm.name)
                    try Task.checkCancellation()
                    model.details[vm.name] = detail
                }
                let loadedContext = try model.validationContext(for: vm)
                password = try profile.provisioning == nil ? "" : ProvisioningKeychain.password(for: profile.id) ?? ""
                context = loadedContext
                if !model.temporaryProfile, let detail = model.details[vm.name] {
                    let config = try VMConfig.read(home: model.home, vm: vm.name)
                    savedSSHUser = model.store?.vms[vm.name]?.sshUser ?? "admin"
                    hardware = HardwareDraft(detail: detail, config: config, sshUser: savedSSHUser)
                }
            } catch is CancellationError {
            } catch {
                self.error = error.localizedDescription
                if hardware == nil { hardwareError = error.localizedDescription }
            }
        }
    }

    private func apply(_ vm: VM) {
        let request = model.editorRequest
        let temporary = model.temporaryProfile
        let submittedProfile = profile
        let submittedPassword = password
        Task {
            guard request == model.editorRequest else { return }
            error = nil
            if temporary {
                guard await model.start(vm, profile: submittedProfile, password: submittedPassword) else {
                    guard request == model.editorRequest else { return }
                    error = model.failures[vm.name] ?? String(localized: "虚拟机未启动，请查看当前状态")
                    return
                }
            } else if !(await save(vm, request: request, profile: submittedProfile, password: submittedPassword)) {
                return
            }
            if request == model.editorRequest { dismissWindow(id: "profile") }
        }
    }

    private func save(_ vm: VM, request: UUID, profile: Profile, password: String) async -> Bool {
        guard let store = model.store else {
            error = String(localized: "无法保存设置")
            return false
        }
        guard model.busy.insert(vm.name).inserted else { return false }
        saving = true
        defer {
            if model.store === store { model.busy.remove(vm.name) }
            if request == model.editorRequest { saving = false }
        }
        let sshUser = hardware?.sshUser ?? pendingSSHUser
        let sshChange = sshUser == savedSSHUser ? nil : sshUser
        let arguments = hardware?.arguments(name: vm.name) ?? []
        let changesHardware = arguments.count > 2
        if changesHardware, let hardware {
            guard let client = model.client else {
                error = String(localized: "硬件和其他设置均未保存。")
                return false
            }
            var attempted = false
            do {
                let current = try await client.get(vm.name)
                guard model.store === store, request == model.editorRequest else { return false }
                guard current.state == .stopped else {
                    error = String(localized: "虚拟机停止后才能修改硬件。其他设置未保存。")
                    return false
                }
                if let disk = current.diskGB, let requested = Int(hardware.diskGB), requested < disk {
                    error = String(localized: "磁盘容量只能增大，当前为 \(disk) GB。其他设置未保存。")
                    return false
                }
                attempted = true
                pendingSSHUser = sshChange
                try await client.set(vm.name, arguments: Array(arguments.dropFirst(2)))
            } catch {
                if attempted {
                    await reloadHardware(vm, client: client, store: store, request: request, sshUser: hardware.sshUser)
                }
                if request == model.editorRequest {
                    let detail = error.localizedDescription
                    self.error = attempted
                        ? String(localized: "硬件未能完整保存，其他设置未保存。\(detail)")
                        : String(localized: "硬件和其他设置均未保存。\(detail)")
                }
                return false
            }
            await reloadHardware(vm, client: client, store: store, request: request, sshUser: hardware.sshUser)
        }
        guard model.store === store else {
            if request == model.editorRequest {
                error = changesHardware
                    ? String(localized: "硬件已保存。存储位置已更换，其他设置未保存。")
                    : String(localized: "虚拟机的存储位置已更换，无法保存设置。")
            }
            return false
        }
        do {
            try store.save(profile, for: vm.name, password: profile.provisioning == nil ? nil : password, sshUser: sshChange)
            return true
        } catch {
            if request == model.editorRequest {
                let detail = error.localizedDescription
                self.error = changesHardware
                    ? String(localized: "硬件已保存，其他设置未保存。\(detail)")
                    : String(localized: "无法保存设置。\(detail)")
            }
            return false
        }
    }

    private func reloadHardware(_ vm: VM, client: any TartClient, store: ProfileStore, request: UUID, sshUser: String) async {
        guard model.store === store else { return }
        // tart set 可能已改动磁盘。重新取值后才允许再次编辑，避免重试时重复替换。
        if request == model.editorRequest { hardware = nil }
        defer { if model.store === store { model.hardwareSettingsRevision += 1 } }
        do {
            let detail = try await client.get(vm.name)
            guard model.store === store else { return }
            model.details[vm.name] = detail
            if request == model.editorRequest {
                let config = try VMConfig.read(home: model.home, vm: vm.name)
                hardware = HardwareDraft(detail: detail, config: config, sshUser: sshUser)
                hardwareError = nil
            }
        } catch {
            if request == model.editorRequest { hardwareError = error.localizedDescription }
        }
    }
}
