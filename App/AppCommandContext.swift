import Foundation
import Observation
import TartCore

@MainActor @Observable
private final class CommandPreferences {
    static let shared = CommandPreferences()
    private(set) var values: [String: String]
    private var observer: NSObjectProtocol?

    private static func readSettings() -> [String: String] {
        let defaults = UserDefaults.standard
        return ["tartPath", "tartHome", "disablePrune", "pruneLimit"].reduce(into: [:]) { result, key in
            result[key] = defaults.string(forKey: key)
        }
    }

    private init() {
        values = Self.readSettings()
        observer = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: nil) {
            [weak self] _ in
            // 通知可在后台同步发出，不让发送方等主队列。
            Task { @MainActor in
                guard let self else { return }
                let updated = Self.readSettings()
                if self.values != updated { self.values = updated }
            }
        }
    }
}

extension AppModel {
    var commandContext: TartCommandContext {
        // 用户可在另一个窗口改路径；让已打开的命令预览也随设置刷新。
        _ = CommandPreferences.shared.values
        let customPath = UserDefaults.standard.string(forKey: "tartPath") ?? ""
        let executable = installation?.executable ?? (customPath.isEmpty ? nil : URL(filePath: (customPath as NSString).expandingTildeInPath))
        return TartCommandContext(executable: executable, environment: environment, customExecutable: !customPath.isEmpty)
    }
}
