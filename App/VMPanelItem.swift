import SwiftUI
import TartCore

struct VMPanelItem: View {
    let name: String
    let os: String
    let state: VMState
    let busy: Bool
    let failure: String?
    let profile: String
    let ip: String?
    let resources: String?
    let grid: Bool
    let selected: Bool
    var keyboardFocused = false
    var rowFocus: FocusState<String?>.Binding?
    var showsDivider = false
    let primary: () -> Void
    let control: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    private var stateTitle: LocalizedStringKey {
        if busy { return state == .running ? "处理中" : "正在启动" }
        if failure != nil { return "启动失败" }
        switch state {
        case .running: return "运行中"
        case .suspended: return "已挂起"
        case .stopped: return "已停止"
        }
    }

    private var controlTitle: LocalizedStringKey {
        switch state {
        case .running: return "停止"
        case .suspended: return "恢复"
        case .stopped: return "启动"
        }
    }

    private var status: VMBadgeState {
        if busy { return .busy }
        if failure != nil { return .failed }
        switch state {
        case .running: return .running
        case .suspended: return .suspended
        case .stopped: return .stopped
        }
    }

    var body: some View {
        Group {
            if grid {
                Button(action: primary) {
                    VStack(spacing: 0) {
                        systemIcon
                        title.padding(.top, Space.sm)
                        Spacer(minLength: 2)
                        statusLine
                    }
                    .padding(.horizontal, 10).padding(.vertical, 9)
                    .frame(maxWidth: .infinity, minHeight: 88, maxHeight: .infinity)
                }
                .buttonStyle(VMCardStyle(selected: selected, focused: keyboardFocused))
                .modifier(VMPrimaryFocus(name: name, focus: rowFocus))
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityLabel(Text(verbatim: name)).accessibilityValue(Text(stateTitle))
                .help(Text(verbatim: hoverText))
            } else {
                listRow
            }
        }
        .disabled(busy)
    }

    private var hoverText: String {
        if let first = failure?.split(whereSeparator: \.isNewline).first { return name + "\n" + first }
        return name
    }

    private var title: some View {
        Text(verbatim: name)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(TartkitTheme.primaryText)
            .lineLimit(grid ? 2 : 1).truncationMode(.middle)
            .multilineTextAlignment(grid ? .center : .leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var listRow: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
        let fill = selected ? TartkitTheme.selection : hovering && !busy ? TartkitTheme.hover : TartkitTheme.surface
        return HStack(spacing: 0) {
            Button(action: primary) {
                HStack(spacing: 10) {
                    systemIcon
                    VStack(alignment: .leading, spacing: 2) {
                        title
                        statusLine
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if state == .running, let ip {
                        Text(verbatim: ip).font(.system(size: 10)).monospacedDigit()
                            .foregroundStyle(TartkitTheme.secondaryText)
                    }
                }
                .padding(Space.sm).contentShape(Rectangle())
            }
            .buttonStyle(VMItemButtonStyle())
            .modifier(VMPrimaryFocus(name: name, focus: rowFocus))
            .accessibilityAddTraits(selected ? .isSelected : [])
            .pointerStyle(busy ? nil : .link)
            .accessibilityLabel(Text(verbatim: name)).accessibilityValue(Text(stateTitle))
            .help(Text(verbatim: hoverText))

            Button(action: control) {
                PhIcon(state == .running ? .stop : .play, size: 14).opacity(busy ? 0 : 1)
            }
                .buttonStyle(FlatIconButtonStyle())
                .padding(.trailing, Space.xs)
                .accessibilityLabel(Text(controlTitle)).help(Text(controlTitle))
        }
        .environment(\.vmCardFill, fill)
        .background(fill, in: shape)
        .overlay(alignment: .top) {
            if showsDivider && !selected && !hovering {
                Rectangle().fill(TartkitTheme.border).frame(height: 0.5)
                    .padding(.leading, 52).padding(.trailing, Space.sm)
            }
        }
        .overlay { if keyboardFocused { shape.strokeBorder(TartkitTheme.focus, lineWidth: 2).allowsHitTesting(false) } }
        .animation(Motion.hover(reduceMotion: reduceMotion), value: hovering)
        .onHover { hovering = $0 }
    }

    private var systemIcon: some View {
        VMTypeIcon(os: os, size: 34)
            .overlay(alignment: .bottomTrailing) {
                Group {
                    if status == .busy {
                        VMBusyBadge()
                    } else {
                        VMBadge(state: status)
                            .animation(reduceMotion ? nil : VMPanelMotion.animation, value: status)
                    }
                }
                .frame(width: 11, height: 11)
                .background { VMBadgeRing() }
                .offset(x: 2, y: 2)
            }
    }

    private var statusLine: some View {
        let profileName = profile == "日常" ? Text("日常") : Text(verbatim: profile)
        let stateAndProfile = Text("\(Text(stateTitle)) · \(profileName)")
        return Group {
            if !grid, state == .running, let resources {
                Text("\(stateAndProfile) · \(resources)").monospacedDigit()
            } else {
                stateAndProfile
            }
        }
        .font(.system(size: 9))
        .foregroundStyle(TartkitTheme.secondaryText)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}

// 焦点只绑在卡片或列表行的主按钮，行尾操作独立参与系统的 Tab 顺序。
private struct VMPrimaryFocus: ViewModifier {
    let name: String
    let focus: FocusState<String?>.Binding?

    func body(content: Content) -> some View {
        if let focus {
            content.focusable().focusEffectDisabled().focused(focus, equals: name)
        } else {
            content
        }
    }
}

// 忙碌时交给系统禁用交互，名称和状态仍保持正常对比度。
private struct VMItemButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.8 : 1)
    }
}

private struct VMBadgeRing: View {
    @Environment(\.vmCardFill) private var fill
    var body: some View { Circle().fill(fill) }
}

private struct VMBusyBadge: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var rotating = false

    var body: some View {
        Circle().trim(from: 0.1, to: 0.8)
            .stroke(TartkitTheme.secondaryText, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            .rotationEffect(.degrees(rotating ? 360 : 0))
            .frame(width: 9, height: 9)

            .animation(reduceMotion ? nil : .linear(duration: 0.8).repeatForever(autoreverses: false), value: rotating)
            .onAppear { rotating = !reduceMotion }
            .onChange(of: reduceMotion) { _, reduced in rotating = !reduced }
    }
}

private enum VMBadgeState: Equatable { case stopped, running, suspended, failed, busy }

private struct VMBadge: View, Animatable {
    nonisolated var running: Double
    nonisolated var suspended: Double
    nonisolated var failed: Double

    init(state: VMBadgeState) {
        running = state == .running ? 1 : 0
        suspended = state == .suspended ? 1 : 0
        failed = state == .failed ? 1 : 0
    }

    nonisolated var animatableData: AnimatablePair<Double, AnimatablePair<Double, Double>> {
        get { AnimatablePair(running, AnimatablePair(suspended, failed)) }
        set {
            running = newValue.first
            suspended = newValue.second.first
            failed = newValue.second.second
        }
    }

    var body: some View {
        Circle().fill(TartkitTheme.statusGrey)
            .overlay { Circle().fill(TartkitTheme.statusGreen).opacity(running) }
            .overlay { Circle().fill(TartkitTheme.statusAmber).opacity(suspended) }
            .overlay { Circle().fill(TartkitTheme.statusRed).opacity(failed) }
            .frame(width: 8, height: 8)
    }
}

enum VMPanelMotion {
    static let duration = 0.2
    static var animation: Animation { .timingCurve(.easeInOut, duration: duration) }
}

extension AnyTransition {
    static func vmPanelItem(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .modifier(active: VMRowReveal(progress: 0), identity: VMRowReveal(progress: 1))
    }
}

// 让父容器跟着可见行的实际高度伸缩。
private struct VMRowReveal: AnimatableModifier {
    nonisolated var progress: Double

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        VMRowHeight(progress: progress) {
            content.opacity(progress).offset(y: -Space.sm * (1 - progress))
        }
        .clipped()
    }
}

private struct VMRowHeight: Layout {
    let progress: Double

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews[0].sizeThatFits(.init(width: proposal.width, height: nil))
        return CGSize(width: size.width, height: (proposal.height ?? size.height) * progress)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, anchor: .topLeading,
                          proposal: .init(width: bounds.width, height: proposal.height))
    }
}

#if DEBUG
extension DevelopmentPreview {
    static func renderM1Motion(to directory: URL) throws {
        let frames = [0.0, 0.5, 1.0]
        for dark in [false, true] {
            let sheet = HStack(alignment: .top, spacing: Space.md) {
                ForEach(frames, id: \.self) { fraction in
                    let progress = UnitCurve.easeInOut.value(at: fraction)
                    VStack(alignment: .leading, spacing: Space.sm) {
                        Text(verbatim: "\(Int(1000 * VMPanelMotion.duration * fraction)) ms")
                            .font(.caption.monospacedDigit())
                        VStack(spacing: 0) {
                            VMPanelItem(name: "codeedge-sequoia", os: "darwin", state: .stopped, busy: false,
                                        failure: nil, profile: "日常", ip: nil, resources: nil, grid: false,
                                        selected: false, primary: {}, control: {})
                            VMPanelItem(name: "ubuntu-dev", os: "linux", state: .stopped, busy: false,
                                        failure: nil, profile: "日常", ip: nil, resources: nil, grid: false,
                                        selected: false, primary: {}, control: {})
                                .padding(.top, Space.xs)
                                .modifier(VMRowReveal(progress: progress))
                        }
                        .padding(Space.sm)
                        .background(TartkitTheme.background)
                        badgeFrame(progress: progress)
                    }
                    .frame(width: 300)
                }
            }
            .padding(Space.md)
            .background(TartkitTheme.field)
            .foregroundStyle(TartkitTheme.primaryText)
            try save(sheet, to: directory.appending(path: "motion-\(dark ? "dark" : "light").png"), dark: dark)
        }
    }

    private static func badgeFrame(progress: Double) -> some View {
        var badge = VMBadge(state: .stopped)
        badge.animatableData = VMBadge(state: .running).animatableData.scaled(by: progress)
        return VMTypeIcon(os: "darwin", size: 34).overlay(alignment: .bottomTrailing) { badge }
    }
}
#endif
