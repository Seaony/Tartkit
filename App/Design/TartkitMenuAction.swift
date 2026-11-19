import AppKit
import SwiftUI

struct TartkitMenuLabel: View {
    let title: Text
    let icon: SolarIconName

    init(_ title: LocalizedStringKey, icon: SolarIconName) {
        self.title = Text(title)
        self.icon = icon
    }

    init(verbatim title: String, icon: SolarIconName) {
        self.title = Text(verbatim: title)
        self.icon = icon
    }

    var body: some View {
        Label {
            title
        } icon: {
            menuImage
        }
        .labelStyle(.titleAndIcon)
    }

    private var menuImage: Image {
        guard let image = NSImage(named: icon.rawValue)?.copy() as? NSImage else {
            return Image(icon.rawValue).renderingMode(.template)
        }
        // 菜单按 NSImage 的尺寸排版，复制后缩小以保留按钮使用的原图。
        image.size = NSSize(width: 13, height: 13)
        image.isTemplate = true
        return Image(nsImage: image).renderingMode(.template)
    }
}

struct TartkitMenuAction: View {
    private let label: TartkitMenuLabel
    private let role: ButtonRole?
    private let action: () -> Void

    init(_ title: LocalizedStringKey, icon: SolarIconName, role: ButtonRole? = nil, action: @escaping () -> Void) {
        label = TartkitMenuLabel(title, icon: icon)
        self.role = role
        self.action = action
    }

    init(verbatim title: String, icon: SolarIconName, action: @escaping () -> Void) {
        label = TartkitMenuLabel(verbatim: title, icon: icon)
        role = nil
        self.action = action
    }

    var body: some View {
        Button(role: role, action: action) { label }
    }
}
