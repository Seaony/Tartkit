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
        let shape = RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
        HStack(spacing: 0) {
            Button(action: primary) {
                Group {
                    if grid { card } else { row }
                }
                .padding(grid ? Space.md : Space.sm)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(VMItemButtonStyle())
            .pointerStyle(busy ? nil : .link)
            .onHover { hovering = $0 }
            .accessibilityLabel(Text(verbatim: name))
            .accessibilityValue(Text(stateTitle))
            .help(Text(verbatim: failure?.split(whereSeparator: \.isNewline).first.map(String.init) ?? name))

            if !grid {
                Button(action: control) {
                    PhIcon(state == .running ? .stop : .play, size: 14)
                        .frame(width: 30, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(VMItemButtonStyle())
                .pointerStyle(busy ? nil : .link)
                .padding(.trailing, Space.xs)
                .accessibilityLabel(Text(controlTitle))
                .help(Text(controlTitle))
            }
        }
        .foregroundStyle(TartkitTheme.primaryText)
        .background(hovering && !busy ? TartkitTheme.hover : TartkitTheme.surface, in: shape)
        .overlay { if selected && !busy { shape.strokeBorder(TartkitTheme.focus, lineWidth: 2).allowsHitTesting(false) } }
        .disabled(busy)
    }

    private var systemIcon: some View {
        let icon: PhIconName = switch os.lowercased() {
        case "darwin", "macos": .macOS
        case "linux": .linux
        default: .cube
        }
        return PhIcon(icon, size: grid ? 36 : 26)
            .overlay(alignment: .bottomTrailing) {
                if status == .busy {
                    VMBusyBadge()
                } else {
                    VMBadge(state: status)
                        .animation(reduceMotion ? nil : VMPanelMotion.animation, value: status)
                }
            }
    }

    private var card: some View {
        VStack(spacing: Space.xs) {
            systemIcon.padding(.bottom, Space.xs)
            Text(verbatim: name).font(.body.weight(.medium)).lineLimit(1).truncationMode(.middle)
            statusLine
        }
    }

    private var row: some View {
        HStack(spacing: Space.sm) {
            systemIcon
            if state == .running {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(verbatim: name).font(.body.weight(.medium)).lineLimit(1).truncationMode(.middle)
                    statusLine
                }
                Spacer(minLength: 0)
                if let ip {
                    Text(verbatim: ip).font(.caption).monospacedDigit().foregroundStyle(TartkitTheme.secondaryText)
                }
            } else {
                Text(verbatim: name).font(.body.weight(.medium)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                Text(stateTitle).font(.caption).foregroundStyle(TartkitTheme.secondaryText)
            }
        }
    }

    private var statusLine: some View {
        HStack(spacing: Space.xs) {
            Text(stateTitle).fixedSize()
            Text(verbatim: "·")
            if profile == "日常" { Text("日常") } else { Text(verbatim: profile) }
            if !grid, state == .running, let resources {
                Text(verbatim: "·")
                Text(verbatim: resources).monospacedDigit()
            }
        }
        .font(.caption)
        .foregroundStyle(TartkitTheme.secondaryText)
        .lineLimit(1)
    }
}

// 忙碌时交给系统禁用交互，名称和状态仍保持正常对比度。
private struct VMItemButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.opacity(configuration.isPressed ? 0.8 : 1)
    }
}

private struct VMBusyBadge: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var rotating = false

    var body: some View {
        Circle().trim(from: 0.1, to: 0.8)
            .stroke(TartkitTheme.secondaryText, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            .rotationEffect(.degrees(rotating ? 360 : 0))
            .frame(width: 9, height: 9)
            .padding(1.5)
            .background(TartkitTheme.surface, in: Circle())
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
            .overlay { Circle().strokeBorder(TartkitTheme.surface, lineWidth: 1.5) }
            .frame(width: 10, height: 10)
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
        return CGSize(width: size.width, height: size.height * progress)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews[0].place(at: bounds.origin, anchor: .topLeading, proposal: .init(width: bounds.width, height: nil))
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
        return PhIcon(.macOS, size: 36).overlay(alignment: .bottomTrailing) { badge }
    }
}
#endif
