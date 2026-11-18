#if DEBUG
import SwiftUI
import TartCore

@MainActor enum StoragePreviews {
    static func render(model: AppModel) throws {
        model.installation = TartInstallation(executable:URL(filePath:"/usr/bin/true"),version:"2.41.1")
        model.images = [VM(name: "ghcr.io/cirruslabs/ubuntu:latest", source: "oci", diskGB: 20, sizeGB: 5)]
        let directory = URL(filePath: "/tmp/tartkit-ui-preview/M5")
        for dark in [false, true] {
            let suffix = dark ? "dark" : "light"
            func save(_ name: String, _ view: some View) throws {
                try DevelopmentPreview.saveNative(view, to: directory.appending(path: "\(name)-\(suffix).png"), dark: dark)
            }
            try save("settings", AppSettings(model:model,path:.constant(""),offline:true))
            try save("storage", StorageView(model: model, usage: .init(vmBytes: 29_000_000_000, cacheBytes: 5_230_000_000))
                .frame(width: 580, height: 520))
            try save("registry", RegistryView(model: model, accounts: [.init(host: "registry.local", username: "dev")])
                .frame(width: 550, height: 250))
            try save("login", RegistryLogin(model: model) {})
            try save("caches", CacheView(model: model, fixture: true).frame(width: 550, height: 240))
            try save("prune", StorageConfirmation(context: model.commandContext, names: ["tartkit-test-archive"]) {})
        }
    }
}
#endif

#if DEBUG
@MainActor enum AlignStoragePreview {
    static func render() throws {
        let root = FileManager.default.temporaryDirectory.appending(component: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let model = AppModel(profileFile: root.appending(path: "profiles.json"))
        model.installation = TartInstallation(executable: URL(filePath: "/usr/bin/true"), version: "2.41.1")
        let owner = VM(name: "tartkit-test-sample")
        let date = Date(timeIntervalSince1970: 1_795_000_000)
        let snapshot = SnapshotName.make(owner: owner.name, date: date)
        let mac = "86:44:0f:12:49:26"
        try model.store?.reconcile(names: [owner.name], macAddresses: [owner.name: mac])
        try model.store?.putSnapshot(.init(name: snapshot, note: "装完 Xcode", createdAt: date, originalMAC: mac), for: owner.name)
        model.images = [VM(name: "ghcr.io/cirruslabs/ubuntu:latest", source: "oci", diskGB: 20, sizeGB: 5)]
        model.snapshots = [VM(name: snapshot)]
        let account = RegistryAccount(host: "registry.local", username: "dev")
        let empty = AppModel(profileFile: root.appending(path: "empty.json"))
        empty.installation = model.installation
        let list = SnapshotsView(model: model, vm: owner, offline: true)
        let repair = SnapshotsView(model: model, vm: owner, offline: true, previewPendingMAC: mac)
        func details(_ view: some View, height: CGFloat) -> AnyView {
            AnyView(view.padding(Space.margin).frame(width: 560, height: height).foregroundStyle(TartkitTheme.primaryText)
                .background(TartkitTheme.background))
        }
        for dark in [false, true] {
            try AlignmentPreview.sheet([
                AnyView(AppSettings(model: model, path: .constant(""), offline: true)),
                AnyView(StorageView(model: model, usage: .init(vmBytes: 29_000_000_000, cacheBytes: 5_230_000_000))
                    .frame(width: 560, height: 790))
            ], name: "settings-storage", dark: dark)
            try AlignmentPreview.sheet([
                AnyView(CacheView(model: model, fixture: true).frame(width: 560, height: 320)),
                AnyView(RegistryView(model: model, accounts: [account]).frame(width: 560, height: 320)),
                AnyView(CacheView(model: empty, fixture: true).frame(width: 560, height: 290)),
                AnyView(RegistryView(model: empty, accounts: []).frame(width: 560, height: 290)),
            ], name: "cache-registry", dark: dark)
            try AlignmentPreview.sheet([
                AnyView(RegistryLogin(model: model) {}),
                AnyView(StorageConfirmation(context: model.commandContext, names: ["tartkit-test-archive"]) {}),
            ], name: "registry-prune", dark: dark)
            try AlignmentPreview.sheet([details(list, height: 210), details(repair, height: 355),
                details(SnapshotsView(model: empty, vm: owner, offline: true), height: 145)], name: "snapshots", dark: dark)
            try AlignmentPreview.sheet(list.alignmentSheets(name: snapshot, date: date), name: "snapshot-actions", dark: dark)
        }
    }
}
#endif
