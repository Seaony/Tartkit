#if DEBUG
import AppKit
import SwiftUI
import TartCore

// 给 README 产品图截真实面板：用演示用的虚拟机列表，按 2 倍分辨率输出深浅两张 PNG。
// 语言跟随启动参数 -AppleLanguages，合成见 tools/product-shot.swift。
@MainActor
enum ProductShot {
    static func render() throws {
        let output = URL(filePath: ProcessInfo.processInfo.environment["TARTKIT_PRODUCT_OUTPUT"] ?? "/tmp/tartkit-product")
        try? FileManager.default.removeItem(at: output.appending(path: "fixture-profiles.json"))
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let model = AppModel(profileFile: output.appending(path: "fixture-profiles.json"))
        model.installation = TartInstallation(executable: URL(filePath: "/usr/bin/true"), version: "2.41.1")
        model.locating = false
        let machines: [(name: String, os: String, icon: String, state: VMState)] = [
            ("tahoe-dev", "darwin", "SystemIcon-macos26", .running),
            ("ubuntu-server", "linux", "SystemIcon-ubuntu", .running),
            ("sequoia-ci", "darwin", "SystemIcon-macos15", .suspended),
            ("golden-gate", "darwin", "SystemIcon-macos27", .stopped),
            ("fedora", "linux", "SystemIcon-fedora", .stopped),
            ("debian-build", "linux", "SystemIcon-debian", .stopped),
        ]
        for (index, machine) in machines.enumerated() {
            model.machines.append(VM(name: machine.name, state: machine.state))
            model.details[machine.name] = VMDetail(os: machine.os, cpu: 4, memoryMB: 8 * 1024, diskGB: 50, sizeGB: 24,
                                                   diskFormat: "raw", display: "1440x900pt", macAddress: "", state: machine.state)
            if machine.state == .running { model.ips[machine.name] = "192.168.64.\(index + 3)" }
            try model.store?.saveCreatedProfile(Profile(), for: machine.name, password: nil, systemIcon: machine.icon)
        }
        let language = Locale.preferredLanguages.first?.hasPrefix("en") == true ? "en" : "zh"
        for dark in [false, true] {
            let panel = PanelView(model: model, closesOnOpen: false, offline: true, layoutOverride: false)
                .frame(width: 380)
                .background(TartkitTheme.background)
                .environment(\.locale, Locale(identifier: language == "en" ? "en" : "zh-Hans"))
                .environment(\.colorScheme, dark ? .dark : .light)
            let view = NSHostingView(rootView: panel)
            let window = NSWindow(contentRect: .zero, styleMask: [.borderless], backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.contentView = view
            window.setContentSize(view.fittingSize)
            view.layoutSubtreeIfNeeded()
            window.displayIfNeeded()
            let size = view.bounds.size
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
            else { throw CocoaError(.fileWriteUnknown) }
            rep.size = size
            view.cacheDisplay(in: view.bounds, to: rep)
            guard let data = rep.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
            try data.write(to: output.appending(path: "panel-\(dark ? "dark" : "light")-\(language).png"))
        }
    }
}
#endif
