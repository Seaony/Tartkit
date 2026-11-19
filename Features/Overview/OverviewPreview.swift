#if DEBUG
import SwiftUI
import TartCore

@MainActor enum OverviewPreview {
    static func render(to directory: URL) throws {
        let model = AppModel(profileFile: directory.appending(path: "preview-profiles.json"))
        let vm = VM(name: "codeedge-sequoia", diskGB: 50, sizeGB: 29)
        let detail = VMDetail(os: "darwin", cpu: 4, memoryMB: 8192, diskGB: 50, sizeGB: 29.264,
                              diskFormat: "raw", display: "1440x900pt", macAddress: "86:44:0f:12:49:26", state: .stopped)
        let json = #"{"cpuCountMin":2,"memorySizeMin":4294967296,"displayRefit":true}"#
        let config = try JSONDecoder().decode(VMConfig.self, from: Data(json.utf8))
        let hardware = HardwareDraft(detail: detail, config: config, sshUser: "admin")
        var randomDraft = hardware
        randomDraft.randomMAC = true
        model.details[vm.name] = detail
        for dark in [false, true] {
            let suffix = dark ? "dark" : "light"
            try DevelopmentPreview.saveNative(OverviewView(model: model, vm: vm, configuration: config)
                .padding(Space.xl).frame(width: 520).background(TartkitTheme.background),
                to: directory.appending(path: "overview-\(suffix).png"), dark: dark)
            for (name, draft) in [("hardware", hardware), ("hardware-random", randomDraft)] {
                try DevelopmentPreview.saveNative(
                    HardwareSettingsPage(model: model, vm: vm, draft: .constant(draft), editable: true)
                        .padding(28).frame(width: 576).background(TartkitTheme.background),
                    to: directory.appending(path: "\(name)-\(suffix).png"), dark: dark)
            }
            try DevelopmentPreview.saveNative(HardwareChangeConfirmation(replacesDisk: true, resetsSerial: true) {},
                to: directory.appending(path: "hardware-confirm-\(suffix).png"), dark: dark)
            try DevelopmentPreview.saveNative(ResolverView(model: model, vm: vm, resolver: .constant("dhcp"),
                                                         wait: .constant(0), address: .constant(nil)),
                to: directory.appending(path: "resolver-\(suffix).png"), dark: dark)
            try DevelopmentPreview.saveNative(GuestCommandView(model: model, vm: vm),
                to: directory.appending(path: "command-\(suffix).png"), dark: dark)
        }
    }
}
#endif
