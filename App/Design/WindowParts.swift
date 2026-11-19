import SwiftUI

struct TartkitAppIcon: View {
    let size: CGFloat
    private static let icon = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)

    var body: some View {
        Image(nsImage: Self.icon)
            .resizable().interpolation(.high).frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

extension AppModel {
    func systemIconName(for vm: String, os: String? = nil) -> String {
        store?.vms[vm]?.systemIcon ?? SystemIcon.fallback(for: os ?? details[vm]?.os)
    }
}

struct WindowHeading: View {
    let icon: SolarIconName
    let title: LocalizedStringKey
    var subtitle: String? = nil
    var color: Color = TartkitTheme.accent

    var body: some View {
        HStack(spacing: Space.md) {
            SolarIcon(icon, size: 25)
                .foregroundStyle(color)
                .frame(width: 44, height: 44)
                .background(color.opacity(0.14), in: .rect(cornerRadius: Radius.card))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(TartkitTheme.primaryText)
                if let subtitle {
                    Text(verbatim: subtitle).font(.system(size: 12)).foregroundStyle(TartkitTheme.secondaryText)
                }
            }
            Spacer(minLength: Space.sm)
        }
        .padding(.horizontal, 24).padding(.vertical, Space.lg)
        TartkitSeparator()
    }
}

struct TartkitActionBar<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            TartkitSeparator()
            HStack(spacing: Space.sm) { content }.padding(Space.lg)
        }
        .buttonStyle(FlatButtonStyle())
    }
}

struct EditorHeading: View {
    let icon: SolarIconName
    let title: LocalizedStringKey
    var subtitle: String? = nil
    var color: Color = TartkitTheme.accent
    var systemIcon: String? = nil

    var body: some View {
        HStack(alignment: .center, spacing: Space.md) {
            Group {
                if let systemIcon { SystemIcon(name: systemIcon, size: 44) }
                else { SolarIcon(icon, size: 44).foregroundStyle(color) }
            }
            .offset(y: artworkOffset)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 14, weight: .semibold))
                if let subtitle {
                    Text(verbatim: subtitle).font(.system(size: 11)).foregroundStyle(TartkitTheme.secondaryText)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 28).padding(.top, Space.sm)
    }
    private var artworkOffset: CGFloat {
        // 按 44 点图形的实色外框补偿透明留白，再与文字实际可见部分对齐。
        let textCenter: CGFloat = subtitle == nil ? 0.5 : 1
        if let systemIcon {
            switch systemIcon {
            case "SystemIcon-ipswURL", "SystemIcon-registry": return textCenter + 0.75
            case "SystemIcon-linuxDisk": return textCenter - 0.25
            default: return textCenter
            }
        }
        switch icon {
        case .download, .upload, .trash: return textCenter + 1.5
        case .edit: return textCenter + 0.75
        case .folder: return textCenter - 0.5
        default: return textCenter
        }
    }
}

struct EditorActionBar<Content: View>: View {
    var onCancel: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            TartkitSeparator().padding(.horizontal, 28)
            HStack(spacing: Space.sm) { content }.padding(Space.xl)
        }
        .labelStyle(.titleAndIcon)
        .buttonStyle(FlatButtonStyle())
        .background {
            Button("关闭", action: onCancel).keyboardShortcut(.cancelAction)
                .hidden().frame(width: 0, height: 0).accessibilityHidden(true)
        }
    }
}

struct TartkitPanelBanner<Content: View>: View {
    let title: LocalizedStringKey
    let message: String
    var warning = false
    var messageIsCommand = false
    @ViewBuilder var content: Content

    var body: some View {
        HStack(alignment: .top, spacing: Space.sm) {
            SolarIcon(.warning, size: Space.lg)
                .foregroundStyle(warning ? TartkitTheme.warning : TartkitTheme.error)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(title).font(.subheadline.weight(.semibold))
                if messageIsCommand { CommandText(message) }
                else { Text(verbatim: message).font(.caption).textSelection(.enabled) }
                content
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(Space.md)
        .background(warning ? TartkitTheme.warningBackground : TartkitTheme.errorBackground,
                    in: .rect(cornerRadius: Radius.row))
    }
}

// 同一份表单随内容收放；超出窗口高度时只滚动中间，不替换正在编辑的控件。
struct EditorFormBody<Content: View>: View {
    var onMeasured: ((CGFloat) -> Void)? = nil
    @ViewBuilder var content: Content
    @State private var measuredHeight: CGFloat?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.lg) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 28).padding(.top, Space.md).padding(.bottom, Space.lg)
                .onGeometryChange(for: CGFloat.self) { $0.size.height.rounded(.up) } action: { height in
                    measuredHeight = height
                    onMeasured?(height)
                }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(idealHeight: measuredHeight, maxHeight: measuredHeight)
    }
}
