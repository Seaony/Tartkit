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

    init(model: AppModel, accounts: [RegistryAccount]? = nil) {
        self.model = model
        fixture = accounts != nil
        _accounts = State(initialValue: accounts ?? [])
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            HStack {
                Text("仓库").font(.title2.bold())
                Spacer()
                Button("添加仓库…") { adding = true }.buttonStyle(FlatButtonStyle())
                    .disabled(model.client == nil)
            }
            if let error { Text(verbatim: error).textSelection(.enabled) }
            if accounts.isEmpty {
                Text("还没有登录镜像仓库。").foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.md) {
                        ForEach(accounts) { account in
                            HStack(spacing: Space.md) {
                                PhIcon(.registry, size: 24)
                                VStack(alignment: .leading, spacing: Space.xs) {
                                    Text(verbatim: account.host).font(.headline).textSelection(.enabled)
                                    Text(verbatim: account.username).foregroundStyle(.secondary)
                                    Text(verbatim: model.commandContext.preview(["logout", account.host]))
                                        .font(.caption.monospaced()).textSelection(.enabled)
                                }
                                Spacer()
                                PanelIconButton(icon: .copy, title: "复制命令") {
                                    AppConnections.copy(model.commandContext.copyCommand(["logout", account.host]))
                                }
                                Button("退出登录") { logout(account) }
                                    .disabled(removing != nil || model.client == nil)
                            }
                            Divider()
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(Space.margin).background(TartkitTheme.background)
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
        VStack(alignment: .leading, spacing: Space.lg) {
            Text("添加仓库").font(.title2.bold())
            Form {
                TextField("仓库主机", text: $host, prompt: Text(verbatim: "ghcr.io"))
                TextField("用户名", text: $username)
                SecureField("密码", text: $password)
                Toggle("使用 HTTP 连接", isOn: $insecure)
                Toggle("跳过凭据校验", isOn: $noValidate)
            }
            OverviewCommandLine(context: model.commandContext, arguments: args)
            if let error { Text(verbatim: error).textSelection(.enabled) }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("登录") { login() }.keyboardShortcut(.defaultAction)
                    .disabled(host.isEmpty || username.isEmpty || password.isEmpty || submitting || model.client == nil)
            }
        }.padding(Space.margin).frame(width: 460).background(TartkitTheme.background)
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
