#if DEBUG
import AppKit
import SwiftUI
import TartCore

@MainActor enum CommandLayoutPreview {
    static func verify() throws {
        let id = UUID(uuidString: "00000000-0000-0000-0000-000000aabbcc")!
        let stage = "tartkit-test-mac.tartkit-aabbcc"
        let create = JobRequest(arguments: ["create", "tartkit-test-mac", "--from-ipsw", "latest", "--disk-size", "50"], stagingID: id)
        let local = TartCommandContext(executable: URL(filePath: "/opt/homebrew/bin/tart"), environment: [:])
        let steps = create.commands(in: local)
        let first = ["tart", "create", stage, "--from-ipsw", "latest", "--disk-size", "50"]
        let second = ["tart", "rename", stage, "tartkit-test-mac"]
        let program = "/Volumes/Test Tools/tart"
        let home = "/Volumes/VM Data/Local"
        let disk = "/Volumes/Archive Storage/Test Images/Guest's recovery disk.img"
        let options = ["set", "tartkit-test-mac", "--disk", disk]
        let external = TartCommandContext(executable: URL(filePath: program), environment: [
            "TART_HOME": home, "TART_NO_AUTO_PRUNE": "1", "TART_CLONE_PRUNE_LIMIT": "12"
        ], customExecutable: true)
        let words = ["/usr/bin/env", "TART_HOME=" + home, "TART_NO_AUTO_PRUNE=1", "TART_CLONE_PRUNE_LIMIT=12", program] + options
        let command = external.preview(options)
        try inspect(steps.preview, replay: steps.copy, expected: [first, second], expectScroll: false)
        try inspect(command, replay: external.copyCommand(options), expected: [words.map(CommandPreview.quote)], expectScroll: true)

        let multiline = ["exec", "vm", "/bin/sh", "-lc", "uname -a\nid"]
        try inspect(local.preview(multiline), replay: local.copyCommand(multiline),
                    expected: [["tart"] + multiline.map(CommandPreview.quote)], expectScroll: false)

        let directory = URL(filePath: "/tmp/tartkit-ui-preview/command-wrap")
        for dark in [false, true] {
            let view = VStack(alignment: .leading, spacing: Space.lg) {
                TartkitFormSection(title: "新建虚拟机") {
                    TransferCommandLine(preview: steps.preview, replay: steps.copy)
                }
                OverviewCommandLine(context: external, arguments: options)
            }.padding(Space.lg).frame(width: 380).background(TartkitTheme.background)
            try DevelopmentPreview.saveNative(view, to: directory.appending(path: dark ? "dark.png" : "light.png"), dark: dark)
        }
    }

    private static func inspect(_ command: String, replay: String, expected: [[String]], expectScroll: Bool) throws {
        let source = command as NSString
        let scroll = CommandScrollView()
        scroll.set(command: command, replay: replay)
        var starts = Set<Int>()
        var offset = 0
        for line in expected {
            for word in line {
                starts.insert(offset)
                offset += (word as NSString).length + 1
            }
        }
        guard expected.map({ $0.joined(separator: " ") }).joined(separator: "\n") == command else { throw failure("预览与执行参数不一致") }
        for width: CGFloat in [240, 274, 318] {
            let fit = scroll.size(for: width)
            scroll.frame = CGRect(origin: .zero, size: fit)
            scroll.layoutSubtreeIfNeeded()
            let layout = scroll.editor.layoutManager!
            let container = scroll.editor.textContainer!
            var ranges: [NSRange] = []
            layout.enumerateLineFragments(forGlyphRange: layout.glyphRange(for: container)) { _, _, _, glyphs, _ in
                ranges.append(layout.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil))
            }
            guard !ranges.isEmpty, ranges.allSatisfy({ starts.contains($0.location) }),
                  ranges.map({ source.substring(with: $0) }).joined() == command else { throw failure("命令在参数内部换行") }
            let overflow = scroll.editor.frame.width - scroll.contentView.bounds.width
            guard (overflow > 1) == expectScroll else { throw failure("水平滚动尺寸错误") }
            if expectScroll {
                scroll.contentView.scroll(to: CGPoint(x: overflow, y: 0))
                guard scroll.contentView.bounds.minX > 0 else { throw failure("超长参数的末尾不可达") }
            }
        }

        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        scroll.editor.setSelectedRange(NSRange(location: 0, length: source.length))
        guard scroll.editor.writeSelection(to: board, type: .string), board.string(forType: .string) == replay else {
            throw failure("选中全文时复制内容与实际命令不同")
        }
        board.clearContents()
        let part = source.range(of: command.contains("uname") ? "uname -a\nid" : expectScroll ? "--disk" : "--from-ipsw")
        scroll.editor.setSelectedRange(part)
        guard scroll.editor.writeSelection(to: board, type: .string), board.string(forType: .string) == source.substring(with: part)
        else { throw failure("选中参数的 ASCII 内容发生改变") }
    }

    private static func failure(_ message: String) -> Error { NSError(domain: "CommandLayout", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}
#endif
