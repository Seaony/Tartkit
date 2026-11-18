#if DEBUG
import AppKit
import SwiftUI
import TartCore

@MainActor
enum DevelopmentPreview {
    static func save(_ content: some View, to url: URL, dark: Bool) throws {
        let renderer = ImageRenderer(content: content
            .environment(\.locale, Locale(identifier: "zh-Hans"))
            .environment(\.colorScheme, dark ? .dark : .light))
        renderer.scale = 2
        guard let cgImage = renderer.cgImage,
              let data = NSBitmapImageRep(cgImage: cgImage).representation(using: .png, properties: [:])
        else { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
    }

    // 原生文本框由 AppKit 绘制，先在离屏视图中排版，再交给 ImageRenderer 输出。
    static func saveNative(_ content: some View, to url: URL, dark: Bool) throws {
        let view = NSHostingView(rootView: content.environment(\.locale, Locale(identifier: "zh-Hans"))
            .environment(\.colorScheme, dark ? .dark : .light))
        let window = NSWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = view
        window.setContentSize(view.fittingSize)
        view.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { throw CocoaError(.fileWriteUnknown) }
        view.cacheDisplay(in: view.bounds, to: rep)
        let bitmap = NSImage(size: view.bounds.size)
        bitmap.addRepresentation(rep)
        try save(Image(nsImage: bitmap), to: url, dark: dark)
    }

    static func renderM0() async throws {
        let directory = URL(filePath: "/tmp/tartkit-ui-preview/M0")
        let model = AppModel()
        for (label, path) in [("detected", ""), ("missing", "/nonexistent/tartkit-test/tart")] {
            await model.locate(path)
            print("\(label) \(model.installation?.version ?? "missing")")
            for dark in [false, true] {
                try save(PanelView(model: model), to: directory.appending(path: "\(label)-\(dark ? "dark" : "light").png"), dark: dark)
            }
        }
        for dark in [false, true] {
            try saveNative(SettingsContent(path: .constant("")), to: directory.appending(path: "settings-\(dark ? "dark" : "light").png"), dark: dark)
        }
    }
}
#endif
