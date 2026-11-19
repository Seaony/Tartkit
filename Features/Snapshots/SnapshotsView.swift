import SwiftUI
import TartCore

struct SnapshotName {
    let owner: String
    let date: Date

    private static var formatter: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter
    }

    static func make(owner: String, date: Date) -> String {
        owner + ".snap-" + formatter.string(from: date)
    }

    static func owner(of name: String, preferences: [String: VMPreferences]) -> String? {
        guard let parsed = SnapshotName(name) else { return nil }
        // 改名后，快照仍保留旧名字，归属以随原机迁移的记录为准。
        return preferences.first { $0.value.snapshots.contains { $0.name == name } }?.key ?? parsed.owner
    }

    static func inventory(_ local: [VM], preferences: [String: VMPreferences]) -> (machines: [VM], snapshots: [VM]) {
        let names = Set(local.map(\.name))
        var machines: [VM] = [], snapshots: [VM] = []
        for vm in local {
            if let owner = owner(of: vm.name, preferences: preferences), names.contains(owner) {
                snapshots.append(vm)
            } else {
                // 原机消失后仍显示这份克隆，用户可以重命名或克隆到新机器。
                machines.append(vm)
            }
        }
        return (machines, snapshots)
    }

    @MainActor
    static func registerDiscovered(_ snapshots: [VM], in store: ProfileStore) throws {
        let known = Set(store.vms.values.flatMap { $0.snapshots.map(\.name) })
        for vm in snapshots where !known.contains(vm.name) {
            guard let parsed = SnapshotName(vm.name), store.vms[parsed.owner] != nil else { continue }
            try store.putSnapshot(.init(name: vm.name, createdAt: parsed.date, originalMAC: nil), for: parsed.owner)
        }
    }

    init?(_ name: String) {
        guard let separator = name.range(of: ".snap-", options: .backwards),
              separator.lowerBound != name.startIndex else { return nil }
        let timestamp = String(name[separator.upperBound...])
        let formatter = Self.formatter
        guard timestamp.utf8.count == 15, let date = formatter.date(from: timestamp),
              formatter.string(from: date) == timestamp else { return nil }
        self.owner = String(name[..<separator.lowerBound])
        self.date = date
    }
}

private struct SnapshotMessage: LocalizedError {
    let message: String
    var errorDescription: String? { message }

    init(_ key: String, underlying: Error? = nil) {
        let title = NSLocalizedString(key, comment: "")
        message = underlying.map { title + "\n" + $0.localizedDescription } ?? title
    }
}

@MainActor
struct SnapshotOperations {
    let vm: String
    let client: any TartClient
    let store: ProfileStore
    let home: URL
    var defaults: UserDefaults = .standard

    private func repairKey() throws -> String {
        // 目录随重命名移动，重新创建的同名机器会得到另一条记录。
        let directory = home.appending(path: "vms").appending(component: vm)
        let attributes = try FileManager.default.attributesOfItem(atPath: directory.path)
        guard let volume = attributes[.systemNumber] as? NSNumber,
              let inode = attributes[.systemFileNumber] as? NSNumber else {
            throw CocoaError(.fileReadUnknown)
        }
        return "snapshotRestoreMAC/\(volume)/\(inode)"
    }

    var pendingMAC: String? {
        guard let key = try? repairKey() else { return nil }
        return defaults.string(forKey: key)
    }

    private func stopped(_ name: String) async throws -> VMDetail {
        let detail = try await client.get(name)
        guard detail.state == .stopped else { throw SnapshotMessage("请先关闭虚拟机，再操作快照。") }
        return detail
    }

    @discardableResult
    func run(in model: AppModel, _ operation: @escaping @MainActor (Self) async throws -> Void) -> Task<Void, Never>? {
        guard model.busy.insert(vm).inserted else { return nil }
        model.settlingTransfers += 1
        return Task { @MainActor in
            defer {
                model.settlingTransfers -= 1
                if model.store === store { model.busy.remove(vm) }
            }
            guard model.store === store else { return }
            do { try await operation(self) }
            catch { if model.store === store { model.errorMessage = error.localizedDescription } }
            if model.store === store {
                model.details[vm] = nil
                await model.refresh()
            }
        }
    }

    func create(name: String, note: String, date: Date) async throws {
        let source = try await stopped(vm)
        _ = try await client.execute(["clone", vm, name])
        do {
            try store.putSnapshot(.init(name: name, note: note, createdAt: date, originalMAC: source.macAddress), for: vm)
        } catch {
            throw SnapshotMessage("快照已创建，备注和原 MAC 未保存。可重新编辑备注。", underlying: error)
        }
    }

    private func record(for name: String) throws -> SnapshotRecord {
        guard SnapshotName.owner(of: name, preferences: store.vms) == vm, let parsed = SnapshotName(name)
        else { throw SnapshotMessage("找不到这台虚拟机的快照。") }
        return store.vms[vm]?.snapshots.first { $0.name == name } ??
            SnapshotRecord(name: name, createdAt: parsed.date, originalMAC: nil)
    }

    func restore(_ name: String) async throws {
        let record = try record(for: name)
        _ = try await stopped(name)
        let target = try await stopped(vm)
        let original = record.originalMAC ?? target.macAddress
        let previousKey = try repairKey()
        do {
            _ = try await client.execute(["clone", name, vm, "--overwrite"])
        } catch {
            // tart 替换成功后还会清理缓存，收尾也可能报错。
            if let newKey = try? repairKey(), newKey != previousKey {
                defaults.set(original, forKey: newKey)
                throw SnapshotMessage("恢复命令报错，目标磁盘已更换。请核对磁盘并重试恢复 MAC。", underlying: error)
            }
            throw error
        }
        do {
            let key = try repairKey()
            defaults.set(original, forKey: key)
            try await retryMAC()
        } catch {
            throw SnapshotMessage("磁盘已恢复，原 MAC 尚未恢复。请重试恢复 MAC。", underlying: error)
        }
    }

    func retryMAC() async throws {
        _ = try await stopped(vm)
        let key = try repairKey()
        guard let original = defaults.string(forKey: key) else { return }
        try await client.set(vm, arguments: ["--mac", original])
        defaults.removeObject(forKey: key)
    }

    func delete(_ name: String) async throws {
        _ = try record(for: name)
        _ = try await stopped(name)
        try await client.delete([name])
        do {
            try store.removeSnapshot(name, for: vm)
        } catch {
            throw SnapshotMessage("快照已删除，但未能清除本地备注。", underlying: error)
        }
    }

    func saveNote(_ note: String, name: String) async throws {
        var record = try record(for: name)
        record.note = note
        try store.putSnapshot(record, for: vm)
    }
}

struct SnapshotsView: View {
    let model: AppModel
    let vm: VM

    var offline = false
    var previewPendingMAC: String?
    @State private var action: Action?
    @State private var note = ""
    @FocusState private var noteFocused: Bool


    private enum Action: Identifiable {
        case create(String, Date), restore(String), delete(String), note(String)

        var id: String {
            switch self {
            case .create(let name, _), .restore(let name), .delete(let name), .note(let name): name
            }
        }

        var role: ButtonRole? {
            switch self {
            case .restore, .delete: .destructive
            case .create, .note: nil
            }
        }

        var icon: SolarIconName {
            switch self {
            case .create, .restore: .snapshots
            case .delete: .trash
            case .note: .edit
            }
        }

        var title: LocalizedStringKey {
            switch self {
            case .create: "新建快照"
            case .restore: "恢复快照"
            case .delete: "删除快照"
            case .note: "编辑备注"
            }
        }
    }

    private var operations: SnapshotOperations? {
        guard let client = model.client, let store = model.store else { return nil }
        return .init(vm: vm.name, client: client, store: store, home: model.home)
    }

    private var metadata: [String: SnapshotRecord] {
        Dictionary(uniqueKeysWithValues: (model.store?.vms[vm.name]?.snapshots ?? []).map { ($0.name, $0) })
    }

    private var visibleSnapshots: [VM] {
        model.snapshots.filter { SnapshotName.owner(of: $0.name, preferences: model.store?.vms ?? [:]) == vm.name }
            .sorted { $0.name > $1.name }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            HStack {
                Text("快照").font(.system(size: 12, weight: .semibold)).foregroundStyle(TartkitTheme.secondaryText)
                Spacer()
                Button("新建快照…") {
                    let date = Date()
                    note = ""
                    action = .create(SnapshotName.make(owner: vm.name, date: date), date)
                }.buttonStyle(FlatButtonStyle(prominent: true))
                .disabled(vm.state != .stopped)
            }
            if vm.state != .stopped { hint("请先关闭虚拟机，再创建或恢复快照。") }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Space.md) {
                    if let address = offline ? previewPendingMAC : operations?.pendingMAC {
                        TartkitFormSection(title: "恢复 MAC") {
                            HStack(spacing: Space.sm) {
                                SolarIcon(.warning).foregroundStyle(TartkitTheme.warning)
                                Text("磁盘已恢复，原 MAC 尚未恢复。")
                                Spacer(minLength: 0)
                                Button("重试恢复 MAC") { run { try await $0.retryMAC() } }
                                    .disabled(vm.state != .stopped)
                            }
                        }
                        CommandBar(context: model.commandContext, arguments: ["set", vm.name, "--mac", address])
                    }
                    if visibleSnapshots.isEmpty {
                        TartkitFormSection { Text("没有快照").foregroundStyle(TartkitTheme.secondaryText) }
                    } else {
                        ForEach(visibleSnapshots) { snapshot in snapshotCard(snapshot) }
                    }
                }
            }.scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .buttonStyle(FlatButtonStyle())
        .disabled(operations == nil || model.busy.contains(vm.name))
        .sheet(item: $action) { selected in sheet(selected) }
    }

    private func snapshotCard(_ snapshot: VM) -> some View {
        let record = metadata[snapshot.name]
        return TartkitFormSection {
            HStack(alignment: .top, spacing: Space.md) {
                SolarIcon(.snapshots, size: 20).foregroundStyle(TartkitTheme.locationColor("purple"))
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: Space.xs) {
                    if let date = record?.createdAt ?? SnapshotName(snapshot.name)?.date {
                        Text(date, format: .dateTime.year().month(.abbreviated).day().hour().minute().second())
                            .font(.headline)
                    }
                    Text(verbatim: snapshot.name).font(.caption.monospaced()).textSelection(.enabled)
                        .foregroundStyle(TartkitTheme.secondaryText)
                    if let note = record?.note, !note.isEmpty { Text(verbatim: note).textSelection(.enabled) }
                }
            }
            HStack(spacing: Space.sm) {
                Button("恢复…") { action = .restore(snapshot.name) }
                    .disabled(vm.state != .stopped || snapshot.state != .stopped)
                Button("编辑备注…") { note = record?.note ?? ""; action = .note(snapshot.name) }
                Spacer()
                Button("删除…", role: .destructive) { action = .delete(snapshot.name) }
                    .disabled(snapshot.state != .stopped)
            }
        }
    }

    private func sheet(_ selected: Action) -> some View {
        VStack(spacing: 0) {
            EditorHeading(icon: selected.icon, title: selected.title,
                          subtitle: sheetSubtitle(selected),
                          color: selected.role == .destructive ? TartkitTheme.error : TartkitTheme.locationColor("purple"))
            EditorFormBody {
                TartkitFormSection(title: "快照") {
                    Text(verbatim: selected.id).font(.callout.monospaced()).textSelection(.enabled)
                    switch selected {
                    case .create, .note:
                        TartkitFormRow("备注（可选）") {
                            TextField("", text: $note, axis: .vertical)
                                .accessibilityLabel("备注（可选）").labelsHidden().textFieldStyle(.plain).lineLimit(2...4).focused($noteFocused)
                                .padding(.horizontal, 10).padding(.vertical, Space.sm)
                                .background(TartkitTheme.field, in: .rect(cornerRadius: Radius.control))
                                .overlay {
                                    RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
                                        .strokeBorder(noteFocused ? TartkitTheme.focus : TartkitTheme.border, lineWidth: noteFocused ? 2 : 0.5)
                                }
                        }
                    case .restore:
                        if metadata[selected.id]?.originalMAC == nil { hint("此快照没有原 MAC 记录，将保留虚拟机当前的 MAC。") }
                    case .delete: EmptyView()
                    }
                }
                let commands = arguments(for: selected)
                if !commands.isEmpty { StorageCommandList(context: model.commandContext, operations: commands) }
            }
            EditorActionBar(onCancel: { action = nil }) {
                Spacer()
                Button(role: selected.role) {
                    action = nil
                    let savedNote = note
                    run { operations in
                        switch selected {
                        case .create(let name, let date): try await operations.create(name: name, note: savedNote, date: date)
                        case .restore(let name): try await operations.restore(name)
                        case .delete(let name): try await operations.delete(name)
                        case .note(let name): try await operations.saveNote(savedNote, name: name)
                        }
                    }
                } label: {
                    Label {
                        if case .note = selected { Text("保存") } else { Text(selected.title) }
                    } icon: { SolarIcon(selected.role == .destructive ? .warning : .check, size: 14) }
                }
                .buttonStyle(FlatButtonStyle(prominent: true))
                .keyboardShortcut(.defaultAction)
            }
        }
        .frame(width: 500).frame(maxHeight: 680).fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(TartkitTheme.primaryText)
        .background(TartkitTheme.background)
    }

    private func sheetSubtitle(_ selected: Action) -> String? {
        switch selected {
        case .restore: String(localized: "恢复会覆盖当前虚拟机的磁盘和设置。")
        case .delete: String(localized: "删除后无法再用此快照恢复。")
        case .create, .note: nil
        }
    }

    private func arguments(for selected: Action) -> [[String]] {
        switch selected {
        case .create(let name, _): return [["clone", vm.name, name]]
        case .restore(let name):
            var commands = [["clone", name, vm.name, "--overwrite"]]
            if let address = metadata[name]?.originalMAC ?? model.details[vm.name]?.macAddress {
                commands.append(["set", vm.name, "--mac", address])
            }
            return commands
        case .delete(let name): return [["delete", name]]
        case .note: return []
        }
    }

    private func run(_ operation: @escaping @MainActor (SnapshotOperations) async throws -> Void) {
        operations?.run(in: model, operation)
    }

    private func hint(_ key: LocalizedStringKey) -> some View {
        Text(key).font(.callout).foregroundStyle(TartkitTheme.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
    }
}

#if DEBUG
extension SnapshotsView {
    func alignmentSheets(name: String, date: Date) -> [AnyView] {
        [Action.create(name, date), .note(name), .restore(name), .delete(name)].map { AnyView(sheet($0)) }
    }

    static func renderPreview(to directory: URL) throws {
        let fixture = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: fixture) }
        let model = AppModel(profileFile: fixture.appending(path: "profiles.json"))
        model.installation = TartInstallation(executable: URL(filePath: "/usr/bin/true"), version: "2.41.1")
        let vm = VM(name: "codeedge-sequoia")
        let snapshot = vm.name + ".snap-20261118-071500"
        let date = SnapshotName(snapshot)!.date
        let mac = "86:44:0f:12:49:26"
        try model.store?.reconcile(names: [vm.name], macAddresses: [vm.name: mac])
        try model.store?.putSnapshot(.init(name: snapshot, note: "装完 Xcode", createdAt: date, originalMAC: mac), for: vm.name)
        let states = CommandLine.arguments.contains("--confirmations-only") ? [] : ["empty", "saved", "repair"]
        for state in states {
            model.snapshots = state == "empty" ? [] : [VM(name: snapshot)]
            if state == "saved" {
                model.snapshots.append(contentsOf: ["064000", "061000", "060000"].map {
                    VM(name: vm.name + ".snap-20261118-" + $0)
                })
            }
            let view = SnapshotsView(model: model, vm: vm, offline: true, previewPendingMAC: state == "repair" ? mac : nil)
                .padding(Space.margin).frame(width: 520, height: state == "repair" ? 440 : 330)
                .foregroundStyle(TartkitTheme.primaryText).background(TartkitTheme.background)
            for dark in [false, true] {
                try DevelopmentPreview.saveNative(view, to: directory.appending(path: "snapshots-\(state)-\(dark ? "dark" : "light").png"), dark: dark)
            }
        }
        model.snapshots = [VM(name: snapshot)]
        let preview = SnapshotsView(model: model, vm: vm, offline: true)
        for (label, action) in [("restore", Action.restore(snapshot)), ("delete", Action.delete(snapshot))] {
            for dark in [false, true] {
                try DevelopmentPreview.saveNative(preview.sheet(action),
                    to: directory.appending(path: "confirm-\(label)-\(dark ? "dark" : "light").png"), dark: dark)
            }
        }
    }
}
#endif
