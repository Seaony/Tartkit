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

struct VMTypeIcon: View {
    let os: String
    let size: CGFloat

    static func appearance(for os: String) -> (icon: PhIconName, color: Color) {
        os.lowercased() == "linux"
            ? (.linuxVM, TartkitTheme.locationColor("orange"))
            : (.macVM, TartkitTheme.locationColor("blue"))
    }

    var body: some View {
        let appearance = Self.appearance(for: os)
        PhIcon(appearance.icon, size: size).foregroundStyle(appearance.color)
    }
}

struct WindowHeading: View {
    let icon: PhIconName
    let title: LocalizedStringKey
    var subtitle: String? = nil
    var color: Color = TartkitTheme.accent

    var body: some View {
        HStack(spacing: Space.md) {
            PhIcon(icon, size: 25)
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
    let icon: PhIconName
    let title: LocalizedStringKey
    var subtitle: String? = nil
    var color: Color = TartkitTheme.accent
    var systemIcon: String? = nil

    var body: some View {
        HStack(spacing: Space.md) {
            if let systemIcon { SystemIcon(name: systemIcon, size: 44) }
            else { PhIcon(icon, size: 44).foregroundStyle(color) }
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
}

extension EditorHeading {
    init(os: String?, fallback: PhIconName, title: LocalizedStringKey, subtitle: String?) {
        let appearance = os.map(VMTypeIcon.appearance(for:))
        self.init(icon: appearance?.icon ?? fallback, title: title, subtitle: subtitle,
                  color: appearance?.color ?? TartkitTheme.accent)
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
            PhIcon(.warning, size: Space.lg)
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
