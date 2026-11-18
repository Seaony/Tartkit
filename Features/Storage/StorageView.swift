import SwiftUI
import TartCore
import UniformTypeIdentifiers

struct StorageView: View {
    let model: AppModel
    private let fixture: Bool
    @AppStorage("tartHome") private var location = ""
    @AppStorage("disablePrune") private var disablePrune = false
    @AppStorage("pruneLimit") private var pruneLimit = 100
    @State private var usage: StorageUsage?
    @State private var choosingFolder = false
    @State private var entries = "caches"
    @State private var rule = PruneRule.age
    @State private var days = 30
    @State private var budget = 50
    @State private var busy = false
    @State private var notice: String?
    @State private var proposal: PruneProposal?

    init(model: AppModel, usage: StorageUsage? = nil) {
        self.model = model
        self.fixture = usage != nil
        _usage = State(initialValue: usage)
    }

    private static let gigabytes: ByteCountFormatter = {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .decimal
        formatter.allowedUnits = .useGB
        formatter.allowsNonnumericFormatting = false
        formatter.zeroPadsFractionDigits = true
        return formatter
    }()

    private var value: Int { rule == .age ? days : budget }
    private var arguments: [String] { ["prune", "--entries", entries, rule.flag, String(value)] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.xl) {
                Text("存储").font(.title2.bold())
                HStack(spacing: Space.section) {
                    meter("虚拟机", bytes: usage?.vmBytes)
                    meter("镜像与 IPSW 缓存", bytes: usage?.cacheBytes)
                }
                Divider()
                VStack(alignment: .leading, spacing: Space.sm) {
                    Text("存储位置").font(.headline)
                    HStack {
                        Text(verbatim: (model.home.path as NSString).abbreviatingWithTildeInPath).textSelection(.enabled)
                            .lineLimit(2).truncationMode(.middle)
                        Spacer()
                        if !location.isEmpty { Button("恢复默认") { location = "" } }
                        Button("选择文件夹…") { choosingFolder = true }
                    }
                    Text("切换后显示新位置的内容，现有文件保留在原位置。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: Space.sm) {
                    Toggle("拉取和克隆时自动清理旧缓存", isOn: Binding(get: { !disablePrune }, set: { disablePrune = !$0 }))
                    if !disablePrune {
                        HStack {
                            Text("克隆自动清理上限")
                            TextField("上限", value: $pruneLimit, format: .number.grouping(.never))
                                .labelsHidden().frame(width: 68)
                            Text(verbatim: "GB")
                        }
                        .onChange(of: pruneLimit) { _, value in if value < 0 { pruneLimit = 0 } }
                    }
                }
                Divider()
                VStack(alignment: .leading, spacing: Space.md) {
                    Text("手动清理").font(.headline)
                    Picker("清理范围", selection: $entries) {
                        Text("缓存").tag("caches")
                        Text("不常用虚拟机").tag("vms")
                    }.pickerStyle(.segmented)
                    HStack {
                        Picker("依据", selection: $rule) {
                            Text("未使用天数").tag(PruneRule.age)
                            Text("空间上限").tag(PruneRule.budget)
                        }.labelsHidden().fixedSize()
                        if rule == .age {
                            TextField("天数", value: $days, format: .number.grouping(.never)).frame(width: 68)
                            Text(days == 1 ? "天（单数）" : "天")
                        } else {
                            TextField("空间上限", value: $budget, format: .number.grouping(.never)).frame(width: 68)
                            Text(verbatim: "GB")
                        }
                        Spacer()
                    }
                    if entries == "caches" { OverviewCommandLine(context: model.commandContext, arguments: arguments) }
                    if let notice { Text(verbatim: notice).font(.callout).textSelection(.enabled) }
                    Button(role: entries == "caches" ? .destructive : nil) {
                        runPrune()
                    } label: {
                        Text(entries == "caches" ? LocalizedStringKey("清理缓存") : LocalizedStringKey("查看清理名单…"))
                    }.buttonStyle(FlatButtonStyle(prominent: entries == "caches"))
                    .disabled(busy || value < 0 || value > Int.max / (1024 * 1024 * 1024) || model.client == nil)
                }
            }
            .padding(Space.margin)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(TartkitTheme.background)
        .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
            do { location = try result.get().path }
            catch let error as CocoaError where error.code == .userCancelled {}
            catch { notice = error.localizedDescription }
        }
        .onChange(of: entries) { notice = nil }
        .onChange(of: rule) { notice = nil }
        .task(id: location) {
            guard !fixture else { return }
            model.synchronizeHome()
            notice = nil
            await model.refresh()
            await readUsage()
        }
        .sheet(item: $proposal) { item in
            StorageConfirmation(context: item.context, names: item.names) {
                proposal = nil
                apply(item)
            }
        }
    }

    private func meter(_ title: LocalizedStringKey, bytes: Int64?) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            Text(verbatim: bytes.map { bytes in
                if bytes > 0 && bytes < 5_000_000 {
                    return "< " + Self.gigabytes.string(fromByteCount: 10_000_000)
                }
                return Self.gigabytes.string(fromByteCount: bytes)
            } ?? "—")
                .font(.title3.weight(.medium)).monospacedDigit()
        }
    }

    private func readUsage() async {
        let home = model.home
        do {
            let updated = try await StorageUsage.read(home: home)
            guard home == model.home, !Task.isCancelled else { return }
            usage = updated
        } catch { usage = nil; notice = error.localizedDescription }
    }

    private func runPrune() {
        guard let client = model.client else { return }
        let home = model.home
        let context = model.commandContext
        let rule = self.rule, value = self.value
        busy = true
        notice = nil
        Task {
            defer { busy = false }
            do {
                if entries == "vms" {
                    let names = try await rule.candidates(client: client, home: home, value: value)
                    if names.isEmpty { notice = String(localized: "没有符合条件的虚拟机。") }
                    else { proposal = PruneProposal(names: names, home: home, context: context, rule: rule, value: value) }
                } else {
                    _ = try await client.execute(arguments)
                    notice = String(localized: "缓存清理完毕。")
                    await readUsage()
                    await model.refresh()
                }
            } catch { notice = error.localizedDescription }
        }
    }

    private func apply(_ proposal: PruneProposal) {
        guard let client = model.client, let store = model.store, proposal.home == model.home, proposal.context == model.commandContext else {
            notice = String(localized: "存储位置已变化，请重新查看清理名单。")
            return
        }
        busy = true
        Task {
            defer { busy = false }
            do {
                let now = try await proposal.rule.candidates(client: client, home: proposal.home, value: proposal.value)
                guard Set(now) == Set(proposal.names) else {
                    notice = String(localized: "清理名单已变化，请重新查看。")
                    return
                }
                for name in proposal.names {
                    try await client.delete([name])
                    if let owner = store.vms.first(where: { $0.value.snapshots.contains { $0.name == name } })?.key {
                        try store.removeSnapshot(name, for: owner)
                    } else {
                        try store.removeVM(name)
                    }
                }
                notice = String(localized: "虚拟机清理完毕。")
            } catch { notice = error.localizedDescription }
            await readUsage()
            await model.refresh()
        }
    }
}

private struct PruneProposal: Identifiable {
    let id = UUID()
    let names: [String]
    let home: URL
    let context: TartCommandContext
    let rule: PruneRule
    let value: Int
}

struct StorageConfirmation: View {
    let context: TartCommandContext
    let names: [String]
    var approve: () -> Void
    private var operations: [[String]] { names.map { ["delete", $0] } }
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text("清理虚拟机").font(.title2.bold())
            Text("将永久删除以下虚拟机及其磁盘。")
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xs) {
                    ForEach(names, id: \.self) { Text(verbatim: $0) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.frame(maxHeight: 130)
            HStack {
                Text(verbatim: operations.map(context.preview).joined(separator: "\n")).font(.caption.monospaced()).textSelection(.enabled)
                Spacer()
                PanelIconButton(icon: .copy, title: "复制命令") { AppConnections.copy(operations.map(context.copyCommand).joined(separator: " &&\n")) }
            }
            .padding(Space.md).background(TartkitTheme.field, in: .rect(cornerRadius: Radius.control))
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("清理虚拟机", role: .destructive, action: approve)
                    .buttonStyle(FlatButtonStyle(prominent: true))
            }
        }.padding(Space.margin).frame(width: 470).background(TartkitTheme.background)
    }
}
