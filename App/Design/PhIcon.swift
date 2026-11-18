import SwiftUI

enum PhIconName: String {
    case macVM = "ph-desktop-duotone"
    case linuxVM = "ph-linux-logo-duotone"
    case warning = "ph-warning-fill"
    case cube = "ph-cube"
    case grid = "ph-squares-four"
    case list = "ph-list"
    case plus = "ph-plus"
    case gear = "ph-gear-six"
    case power = "ph-power"
    case macOS = "ph-apple-logo"
    case linux = "ph-linux-logo"
    case play = "ph-play"
    case stop = "ph-stop"
    case copy = "ph-copy"
    case download = "ph-download-simple"
    case upload = "ph-upload-simple"
    case folder = "ph-folder-open"
    case terminal = "ph-terminal-window"
    case more = "ph-dots-three"
    case pause = "ph-pause"
    case monitor = "ph-monitor"
    case storage = "ph-hard-drives"
    case registry = "ph-cloud"
    case jobs = "ph-queue"
    case snapshots = "ph-stack"
    case log = "ph-file-text"
    case edit = "ph-pencil-simple"
    case trash = "ph-trash"
    case chevron = "ph-caret-down"
    case check = "ph-check"
    case close = "ph-x"
}

struct PhIcon: View {
    let name: PhIconName
    let size: CGFloat

    init(_ name: PhIconName, size: CGFloat = 16) {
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
