import SwiftUI
import TartCore

struct ProfilesView: View {
    var model: AppModel
    var vm: VM
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            ForEach(model.store?.vms[vm.name]?.profiles ?? []) { profile in
                HStack {
                    Button { edit(profile) } label: { Text(profile.userFacingName).frame(maxWidth:.infinity, alignment:.leading) }.buttonStyle(.plain)
                    if model.profile(for:vm.name).id == profile.id { Text("默认").font(.caption).foregroundStyle(.secondary) }
                    Menu {
                        Button("编辑…") { edit(profile) }
                        Button("复制配置") {
                            model.perform { _ = try model.store?.duplicate(profile.id, for:vm.name, name:profile.userFacingName + String(localized:" 副本")) }
                        }
                        Button("设为默认") { model.perform { try model.store?.setDefault(profile.id,for:vm.name) } }
                        Button("删除配置",role:.destructive) { model.perform { try model.store?.deleteProfile(profile.id,for:vm.name) } }
                            .disabled((model.store?.vms[vm.name]?.profiles.count ?? 0) <= 1)
                    } label: { PhIcon(.more) }.menuIndicator(.hidden).fixedSize()
                }.padding(Space.sm).background(TartkitTheme.surface,in:.rect(cornerRadius: Radius.row))
            }
            Button("新增配置…") { edit(nil) }.buttonStyle(FlatButtonStyle())
        }
    }
    func edit(_ profile: Profile?) {
        model.editProfile(vm.name, profile: profile, temporary:false)
        openWindow(id:"profile")
    }
}

struct ProfileEditor: View {
    @Bindable var model: AppModel
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var profile = Profile()
    @State private var password = ""
    @State private var tab = "display"
    @State private var context: ValidationContext?
    @State private var interfaces: [String] = []
    @State private var error: String?
    @State private var launched = false
    @State private var hasSoftnet = false
    private let isPreview: Bool
    init(model: AppModel, previewProfile: Profile? = nil, previewContext: ValidationContext? = nil) {
        self.model = model
        _profile = State(initialValue: previewProfile ?? Profile())
        _context = State(initialValue: previewContext)
        isPreview = previewContext != nil
    }
    var vm: VM? { model.machines.first { $0.name == model.editorVM } }
    var issues: [ProfileIssue] { context.map { ProfileValidator.validate(profile, context:$0,password:password) } ?? [] }
    let tabs = [("display","画面"),("boot","启动方式"),("network","网络"),("sharing","共享"),("disks","磁盘"),("devices","设备"),("advanced","高级")]

    var body: some View {
        VStack(alignment:.leading,spacing:Space.md) {
            if let vm {
                Text(vm.name).font(.headline)
                LabeledContent("配置名称") { TextField("配置名称",text:Binding(get:{ profile.userFacingName },set:{ profile.name = $0 })).labelsHidden().textFieldStyle(.roundedBorder) }
                Picker("",selection:$tab) {
                    ForEach(tabs,id:\.0) { t in Text(LocalizedStringKey(t.1)).tag(t.0) }
                }.labelsHidden().pickerStyle(.segmented)
                if let issue = issues.first {
                    Text(LocalizedStringKey(issue.rawValue)).foregroundStyle(TartkitTheme.error)
                        .accessibilityLabel(Text(LocalizedStringKey(issue.rawValue)))
                }
                if let error { Text(verbatim:error).foregroundStyle(TartkitTheme.error).textSelection(.enabled) }
                ScrollView {
                    if let context {
                        if ["display","boot","network"].contains(tab) {
                            BasicProfileTab(tab:tab,profile:$profile,interfaces:interfaces,hasSoftnet:hasSoftnet,resuming:context.resuming).padding(Space.margin)
                        } else {
                            AdvancedProfileTab(tab:tab,profile:$profile,password:$password,context:context)
                        }
                    }
                }.frame(maxWidth:.infinity,maxHeight:.infinity)
                CommandBar(context: model.commandContext, arguments:profile.runArguments(vm:vm.name,password:password.isEmpty ? nil : "••••",resuming:vm.state == .suspended))
                HStack {
                    Spacer()
                    Button(launched ? "关闭" : "取消") { dismissWindow(id:"profile") }.keyboardShortcut(.cancelAction)
                    Button(launched ? "存为新配置" : model.temporaryProfile ? "启动" : "保存") {
                        Task {
                            do {
                                guard let store = model.store else { throw CocoaError(.fileWriteUnknown) }
                                if model.temporaryProfile && !launched {
                                    if await model.start(vm, profile:profile, password:password) {
                                        launched = true
                                        profile.provisioning = nil
                                        password = ""
                                    } else {
                                        error = model.failures[vm.name] ?? String(localized:"虚拟机未启动，请查看当前状态")
                                    }
                                } else {
                                    if launched { profile.id = UUID() }
                                    try store.save(profile, for:vm.name,password:profile.provisioning != nil ? password : nil)
                                    dismissWindow(id:"profile")
                                }
                            } catch { self.error = error.localizedDescription }
                        }
                    }.keyboardShortcut(.defaultAction)
                        .disabled(context == nil || !issues.isEmpty || profile.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || model.busy.contains(vm.name))
                }
            } else { Text("选择虚拟机") }
        }
        .padding(Space.margin).frame(minWidth:600,minHeight:480)
        .background(TartkitTheme.background)
        .task(id:model.editorRequest) {
            guard !isPreview, let vm else { return }
            launched = false
            context = nil
            password = ""
            error = nil
            tab = "display"
            profile = model.editorProfile ?? Profile()
            if model.editorProfile == nil { profile.name = String(localized:"新配置") }
            do {
                let loadedContext = try model.validationContext(for:vm)
                password = try profile.provisioning == nil ? "" : ProvisioningKeychain.password(for:profile.id) ?? ""
                context = loadedContext
                hasSoftnet = ["/opt/homebrew/bin/softnet","/usr/local/bin/softnet",NSHomeDirectory()+"/.local/bin/softnet"].contains { FileManager.default.isExecutableFile(atPath:$0) }
            } catch { self.error = error.localizedDescription }
        }
        .task(id:tab) {
            guard !isPreview, tab == "network", let client = model.client, let vm else { return }
            // tart 以退出码 64 返回可用网卡清单。
            do { _ = try await client.execute(["run",vm.name,"--net-bridged=list","--no-graphics"]) }
            catch let failure as TartCommandError {
                guard let marker = failure.output.range(of:"available interfaces: ") else { error = failure.output; return }
                let line = String(failure.output[marker.upperBound...].prefix { !$0.isNewline })
                do {
                    let array = try JSONDecoder().decode([String].self,from: Data(line.utf8))
                    interfaces = array.compactMap { $0.split(separator:" ").first.map(String.init) }
                } catch { self.error = failure.output }
            } catch { self.error = error.localizedDescription }
        }
    }
}
