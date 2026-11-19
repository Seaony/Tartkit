import AppKit

enum AppLanguage: String, CaseIterable, Identifiable {
    case system, chinese = "zh-Hans", english = "en"

    private static let storageKey = "AppleLanguages"
    static let atLaunch = saved
    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: String(localized: "跟随系统")
        case .chinese: "简体中文"
        case .english: "English"
        }
    }

    static var saved: AppLanguage {
        // 只读取 Tartkit 的语言偏好，跟随系统时应用域内没有这一项。
        let domain = Bundle.main.bundleIdentifier.flatMap { UserDefaults.standard.persistentDomain(forName: $0) }
        guard let first = (domain?[storageKey] as? [String])?.first else { return .system }
        if first.hasPrefix("zh") { return .chinese }
        if first.hasPrefix("en") { return .english }
        return .system
    }

    func save() {
        if self == .system {
            UserDefaults.standard.removeObject(forKey: Self.storageKey)
        } else {
            UserDefaults.standard.set([rawValue], forKey: Self.storageKey)
        }
    }

    @MainActor static func relaunch() throws {
        // 等当前进程正常退出再打开，避免出现两个菜单栏实例。
        let process = Process()
        process.executableURL = URL(filePath: "/bin/sh")
        process.arguments = [
            "-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; exec /usr/bin/open -g \"$0\"",
            Bundle.main.bundleURL.path, String(ProcessInfo.processInfo.processIdentifier),
        ]
        try process.run()
        NSApplication.shared.terminate(nil)
    }
}
