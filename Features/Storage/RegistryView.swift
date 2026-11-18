import Security
import SwiftUI
import TartCore

struct RegistryAccount: Identifiable {
    let host: String
    let username: String
    var id: String { host }

    static func list() throws -> [Self] {
        let query: [CFString: Any] = [
            kSecClass: kSecClassInternetPassword, kSecAttrProtocol: kSecAttrProtocolHTTPS,
            kSecAttrLabel: "Tart Credentials", kSecMatchLimit: kSecMatchLimitAll, kSecReturnAttributes: true
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return [] }
        guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
        return (result as? [[CFString: Any]] ?? []).compactMap { item in
            guard let host = item[kSecAttrServer] as? String, let username = item[kSecAttrAccount] as? String else { return nil }
            return Self(host: host, username: username)
        }.sorted { $0.host.localizedStandardCompare($1.host) == .orderedAscending }
    }
}

struct RegistryView: View {
    let model: AppModel
    @State private var accounts: [RegistryAccount]
    @State private var adding = false
    @State private var removing: String?
    @State private var error: String?
    private let fixture: Bool
    private let embeddedInSettings: Bool

    init(model: AppModel, accounts: [RegistryAccount]? = nil, embeddedInSettings: Bool = false) {
        self.embeddedInSettings = embeddedInSettings
        self.model = model
        fixture = accounts != nil
        _accounts = State(initialValue: accounts ?? [])
    }

    var body: some View {
        VStack(spacing: 0) {
            if !embeddedInSettings { WindowHeading(icon: .registry, title: "仓库", color: TartkitTheme.locationColor("blue")) }
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    HStack {
                        Text("已登录仓库").font(.system(size: 12, weight: .semibold)).foregroundStyle(TartkitTheme.secondaryText)
                        Spacer()
                        Button("添加仓库…") { adding = true }.buttonStyle(FlatButtonStyle(prominent: true))
                            .disabled(model.client == nil)
                    }
                    TartkitFormSection {
                        if accounts.isEmpty {
                            Text("还没有登录镜像仓库。").foregroundStyle(TartkitTheme.secondaryText)
                        }
                        ForEach(accounts) { account in
                            HStack(spacing: Space.md) {
                                PhIcon(.registry, size: 22).foregroundStyle(TartkitTheme.locationColor("blue"))
                                VStack(alignment: .leading, spacing: Space.xs) {
                                    Text(verbatim: account.host).font(.headline).textSelection(.enabled)
                                    Text(verbatim: account.username).font(.callout).foregroundStyle(TartkitTheme.secondaryText)
                                    CommandText(model.commandContext.preview(["logout", account.host]),
                                                replay: model.commandContext.copyCommand(["logout", account.host]))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                Spacer(minLength: 0)
                                PanelIconButton(icon: .copy, title: "复制命令") {
                                    AppConnections.copy(model.commandContext.copyCommand(["logout", account.host]))
                                }
                                Button("退出登录") { logout(account) }
                                    .disabled(removing != nil || model.client == nil)
                            }
                        }
                    }
                    if let error { Text(verbatim: error).foregroundStyle(TartkitTheme.error).textSelection(.enabled) }
                }.padding(Space.margin)
            }
        }
        .buttonStyle(FlatButtonStyle())
        .foregroundStyle(TartkitTheme.primaryText)
        .background(TartkitTheme.background)
        .onAppear { if !fixture { refresh() } }
        .sheet(isPresented: $adding) { RegistryLogin(model: model) { refresh() } }
    }

    private func refresh() {
        do { accounts = try RegistryAccount.list(); error = nil }
        catch { self.error = error.localizedDescription }
    }

    private func logout(_ account: RegistryAccount) {
        guard let client = model.client else { return }
        removing = account.host
        Task {
            defer { removing = nil }
            do { try await client.logout(account.host); refresh() }
            catch { self.error = error.localizedDescription }
        }
    }
}

struct RegistryLogin: View {
    let model: AppModel
    var onSuccess: () -> Void
    @State private var host = ""
    @State private var username = ""
    @State private var password = ""
    @State private var insecure = false
    @State private var noValidate = false
    @State private var submitting = false
    @State private var error: String?
    @Environment(\.dismiss) private var dismiss

    private var args: [String] {
        ["login", host, "--username", username, "--password-stdin"] +
        (insecure ? ["--insecure"] : []) + (noValidate ? ["--no-validate"] : [])
    }

    var body: some View {
        VStack(spacing: 0) {
            WindowHeading(icon: .registry, title: "添加仓库", color: TartkitTheme.locationColor("blue"))
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xl) {
                    TartkitFormSection(title: "仓库凭据") {
                        field("仓库主机") { TextField("仓库主机", text: $host, prompt: Text("例如 ghcr.io")) }
                        field("用户名") { TextField("", text: $username).accessibilityLabel("用户名") }
                        field("密码") { SecureField("", text: $password).accessibilityLabel("密码") }
                    }
                    TartkitFormSection(title: "连接选项") {
                        Toggle("使用 HTTP 连接", isOn: $insecure)
                        Toggle("跳过凭据校验", isOn: $noValidate)
                    }.toggleStyle(TartkitFormSwitchStyle())
                    OverviewCommandLine(context: model.commandContext, arguments: args)
                }.padding(Space.margin)
            }.frame(maxHeight: 500).fixedSize(horizontal: false, vertical: true)
            TartkitActionBar {
                if let error { Text(verbatim: error).font(.caption).foregroundStyle(TartkitTheme.error).textSelection(.enabled) }
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("登录") { login() }.keyboardShortcut(.defaultAction)
                    .buttonStyle(FlatButtonStyle(prominent: true))
                    .disabled(host.isEmpty || username.isEmpty || password.isEmpty || submitting || model.client == nil)
            }
        }.frame(width: 500).foregroundStyle(TartkitTheme.primaryText).background(TartkitTheme.background)
    }

    private func field(_ title: LocalizedStringKey, @ViewBuilder input: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(title).font(.system(size: 13))
            input().labelsHidden().tartkitField()
        }
    }

    private func login() {
        guard let client = model.client else { return }
        submitting = true
        Task {
            defer { submitting = false }
            do {
                _ = try await client.execute(args, input: Data((password + "\n").utf8), timeout: .seconds(30))
                password = ""
                onSuccess()
                dismiss()
            } catch { self.error = error.localizedDescription }
        }
    }
}
