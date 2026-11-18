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
