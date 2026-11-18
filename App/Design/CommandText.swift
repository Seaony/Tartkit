import AppKit
import SwiftUI

/// TextKit 只在参数边界折行，底层字符串仍是可选取、可复制的原始命令。
struct CommandText: NSViewRepresentable {
    let command: String
    var replay: String?

    init(_ command: String, replay: String? = nil) {
        self.command = command
        self.replay = replay
    }

    func makeNSView(context: Context) -> CommandScrollView { CommandScrollView() }

    func updateNSView(_ view: CommandScrollView, context: Context) {
        view.set(command: command, replay: replay ?? command)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: CommandScrollView, context: Context) -> CGSize? {
        nsView.size(for: proposal.width)
    }
}

final class CommandScrollView: NSScrollView, @MainActor NSLayoutManagerDelegate {
    private let manager = NSLayoutManager()
    private let words = CommandTextContainer(size: .zero)
    let editor: CommandSelection
    private let storage = NSTextStorage()
    private let font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    private var minimumLine = CGFloat.zero
    private var naturalWidth: CGFloat = 0

    init() {
        storage.addLayoutManager(manager)
        manager.addTextContainer(words)
        editor = CommandSelection(frame: .zero, textContainer: words)
        super.init(frame: .zero)
        manager.delegate = self
        words.lineFragmentPadding = 0
        editor.textContainerInset = .zero
        editor.isEditable = false
        editor.isSelectable = true
        editor.isRichText = false
        editor.isVerticallyResizable = false
        editor.isHorizontallyResizable = false
        editor.drawsBackground = false
        words.widthTracksTextView = false
        words.heightTracksTextView = false
        documentView = editor
        drawsBackground = false
        borderType = .noBorder
        hasHorizontalScroller = false
        hasVerticalScroller = false
        scrollerStyle = .legacy
        autohidesScrollers = false
    }

    required init?(coder: NSCoder) { nil }

    func set(command: String, replay: String) {
        editor.replay = replay
        guard editor.source != command else { return }
        editor.source = command
        let visual = NSMutableString(string: command)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.labelColor]
        let source = command as NSString
        words.widths = [:]
        // shell 引号内的空格属于参数。范围沿用 TextKit 的 UTF-16 下标。
        var quote: unichar = 0
        var escaped = false
        var start: Int?
        for i in 0...source.length {
            let end = i == source.length
            let c = end ? 0 : source.character(at: i)
            if end || (!escaped && quote == 0 && (c == 32 || c == 9 || c == 10 || c == 13)) {
                if let first = start {
                    let token = visual.substring(with: NSRange(location: first, length: i - first))
                    words.widths[first] = ceil((token as NSString).size(withAttributes: attributes).width) + 2
                    start = nil
                }
                continue
            }
            if start == nil { start = i }
            // 客机命令可能含多行；用同长度的可见标记显示参数内的换行和制表符。
            if c == 10 || c == 13 || c == 9 {
                visual.replaceCharacters(in: NSRange(location: i, length: 1), with: c == 9 ? "⇥" : "↵")
            }
            if escaped { escaped = false }
            else if c == 92 && quote != 39 { escaped = true }
            else if quote != 0 && c == quote { quote = 0 }
            else if quote == 0 && (c == 39 || c == 34) { quote = c }
        }
        minimumLine = words.widths.values.max() ?? 1
        naturalWidth = (visual as String).components(separatedBy: "\n").map { ceil(($0 as NSString).size(withAttributes: attributes).width) + 2 }.max() ?? 1
        storage.setAttributedString(NSAttributedString(string: visual as String, attributes: attributes))
        needsLayout = true
        invalidateIntrinsicContentSize()
    }

    func size(for proposed: CGFloat?) -> CGSize {
        let width = max(1, proposed.flatMap { $0.isFinite ? $0 : nil } ?? naturalWidth)
        let documentWidth = max(width, minimumLine)
        if words.viewport != width || words.size.width != documentWidth {
            words.viewport = width
            words.size = CGSize(width: documentWidth, height: .greatestFiniteMagnitude)
            manager.textContainerChangedGeometry(words)
        }
        manager.ensureLayout(for: words)
        let textHeight = max(ceil(manager.usedRect(for: words).height), ceil(manager.defaultLineHeight(for: font)))
        let bar = documentWidth > width ? NSScroller.scrollerWidth(for: .small, scrollerStyle: .legacy) : 0
        return CGSize(width: width, height: textHeight + bar)
    }

    override func layout() {
        super.layout()
        let fit = size(for: contentView.bounds.width)
        let documentSize = NSSize(width: max(fit.width, minimumLine), height: ceil(manager.usedRect(for: words).height))
        if editor.frame.size != documentSize { editor.setFrameSize(documentSize) }
        let overflow = minimumLine > fit.width
        if hasHorizontalScroller != overflow {
            hasHorizontalScroller = overflow
            horizontalScroller?.controlSize = .small
            tile()
        }
    }

    func layoutManager(_ layoutManager: NSLayoutManager, shouldBreakLineByWordBeforeCharacterAt index: Int) -> Bool {
        words.widths[index] != nil
    }

    func layoutManager(_ layoutManager: NSLayoutManager, shouldBreakLineByHyphenatingBeforeCharacterAt index: Int) -> Bool {
        false
    }
}

private final class CommandTextContainer: NSTextContainer {
    var widths: [Int: CGFloat] = [:]
    var viewport: CGFloat = 1

    override var isSimpleRectangularTextContainer: Bool { false }

    override func lineFragmentRect(forProposedRect proposedRect: NSRect, at characterIndex: Int,
                                  writingDirection baseWritingDirection: NSWritingDirection,
                                  remaining remainingRect: NSRectPointer?) -> NSRect {
        // 只有超长参数所在的行可以横向滚动，其余行继续按窗口宽度排版。
        var rect = proposedRect
        rect.size.width = min(rect.width, max(viewport, widths[characterIndex] ?? 0))
        return super.lineFragmentRect(forProposedRect: rect, at: characterIndex, writingDirection: baseWritingDirection,
                                      remaining: remainingRect)
    }
}

final class CommandSelection: NSTextView {
    var replay = ""
    var source = ""

    override func writeSelection(to pboard: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        guard type == .string else { return super.writeSelection(to: pboard, type: type) }
        let source = self.source as NSString
        if selectedRange() == NSRange(location: 0, length: source.length) {
            return pboard.setString(replay, forType: .string)
        }
        let ranges = selectedRanges.map(\.rangeValue).filter { $0.length > 0 }
        guard !ranges.isEmpty else { return false }
        return pboard.setString(ranges.map(source.substring(with:)).joined(separator: "\n"), forType: .string)
    }
}
