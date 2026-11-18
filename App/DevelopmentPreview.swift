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
        try save(Image(nsImage: nativeBitmap(content, dark: dark)), to: url, dark: dark)
    }
    static func nativeBitmap(_ content: some View, dark: Bool) throws -> NSImage {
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
        return bitmap
    }

    static func renderM1() throws {
        let directory = URL(filePath: "/tmp/tartkit-ui-preview/M1")
        for state in ["empty", "stopped", "mixed", "starting", "failed", "pressure"] {
            let model = AppModel(profileFile: directory.appending(path: "fixture-profiles.json"))
            model.installation = TartInstallation(executable: URL(filePath: "/usr/bin/true"), version: "2.41.1")
            model.locating = false
            model.hostCPU = 16
            model.hostMemory = 128 * 1024
            if state != "empty" {
                let names = ["codeedge-sequoia", "codeedge-test", "ubuntu-dev"]
                let states: [VMState] = state == "mixed" ? [.running, .suspended, .stopped] : state == "pressure" ? [.running,.running,.running] : [.stopped]
                for (index, status) in states.enumerated() {
                    let name = names[index]
                    model.machines.append(VM(name: name, state: status))
                    model.details[name] = VMDetail(os: index == 2 ? "linux" : "darwin", cpu: 4, memoryMB: (state == "pressure" ? [40,32,32][index] : 8) * 1024, diskGB: 50, sizeGB: 29, diskFormat: "raw", display: "1440x900pt", macAddress: "", state: status)
                    if status == .running { model.ips[name] = "192.168.64.\(index+3)" }
                }
                if state == "starting" { model.busy.insert(names[0]) }
                if state == "failed" { model.failures[names[0]] = "Error: image is in use" }
            }
            for dark in [false,true] {
                try saveNative(PanelView(model: model, closesOnOpen: false, offline: true, layoutOverride: state == "mixed" || state == "pressure"),
                         to: directory.appending(path: "\(state)-\(dark ? "dark" : "light").png"), dark: dark)
            }
        }
        try renderM1Motion(to: directory)
    }

    static func renderM0() async throws {
        let directory = URL(filePath: "/tmp/tartkit-ui-preview/M0")
        let model = AppModel()
        for (label, path) in [("detected", ""), ("missing", "/nonexistent/tartkit-test/tart")] {
            await model.locate(path)
            print("\(label) \(model.installation?.version ?? "missing")")
            for dark in [false, true] {
                try saveNative(PanelView(model: model, closesOnOpen: false, offline: true), to: directory.appending(path: "\(label)-\(dark ? "dark" : "light").png"), dark: dark)
            }
        }
        for dark in [false, true] {
            try saveNative(SettingsContent(path: .constant("")), to: directory.appending(path: "settings-\(dark ? "dark" : "light").png"), dark: dark)
        }
    }
}
#endif
