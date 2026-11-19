import SwiftUI

enum SolarIconName: String {
    case warning = "solar-danger-triangle-linear"
    case cube = "solar-box-linear"
    case grid = "solar-widget-linear"
    case list = "solar-hamburger-menu-linear"
    case plus = "solar-add-linear"
    case gear = "solar-settings-linear"
    case infoCircle = "solar-info-circle-linear"
    case sun = "solar-sun-linear"
    case moon = "solar-moon-linear"
    case refresh = "solar-refresh-linear"
    case power = "solar-power-linear"
    case play = "solar-play-linear"
    case tuning = "solar-tuning-2-linear"
    case stop = "solar-stop-linear"
    case copy = "solar-copy-linear"
    case download = "solar-download-minimalistic-linear"
    case upload = "solar-upload-minimalistic-linear"
    case folder = "solar-folder-open-linear"
    case terminal = "solar-programming-linear"
    case more = "solar-menu-dots-linear"
    case pause = "solar-pause-linear"
    case monitor = "solar-monitor-linear"
    case storage = "solar-server-linear"
    case registry = "solar-cloud-linear"
    case jobs = "solar-list-check-linear"
    case snapshots = "solar-layers-linear"
    case log = "solar-document-text-linear"
    case edit = "solar-pen-linear"
    case trash = "solar-trash-bin-trash-linear"
    case chevron = "solar-alt-arrow-down-linear"
    case check = "solar-check-linear"
    case close = "solar-close-linear"
    case search = "solar-magnifier-linear"
    case clear = "solar-close-circle-linear"
    case forceStop = "solar-stop-circle-linear"
    case screencast = "solar-screencast-linear"
    case appWindow = "solar-window-frame-linear"
    case rename = "solar-pen-2-linear"
}

// 系统图标由 design/icons 导出，自带浅色和深色。
struct SystemIcon: View {
    let name: String
    let size: CGFloat

    static func fallback(for os: String?) -> String {
        os?.lowercased() == "linux" ? "SystemIcon-linux" : "SystemIcon-macos"
    }

    var body: some View {
        Image(decorative: name)
            .renderingMode(.original)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
    }
}

struct SolarIcon: View {
    let name: SolarIconName
    let size: CGFloat

    init(_ name: SolarIconName, size: CGFloat = 16) {
        self.name = name
        self.size = size
    }

    var body: some View {
        Image(decorative: name.rawValue)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
    }
}
