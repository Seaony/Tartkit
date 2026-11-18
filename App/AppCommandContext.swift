import Foundation
import Observation
import TartCore

@MainActor @Observable
private final class CommandPreferences {
    static let shared = CommandPreferences()
    private(set) var generation = 0
    private var previous: [String: String]
    private var observer: NSObjectProtocol?

    private static func values() -> [String: String] {
        let defaults = UserDefaults.standard
        return ["tartPath", "tartHome", "disablePrune", "pruneLimit"].reduce(into: [:]) { result, key in
            result[key] = defaults.string(forKey: key)
        }
    }

    private init() {
        previous = Self.values()
        observer = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) {
            [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let updated = Self.values()
                if self.previous != updated {
                    self.previous = updated
                    self.generation += 1
                }
            }
        }
    }
}

extension AppModel {
    var commandContext: TartCommandContext {
        // 用户可在另一个窗口改路径；让已打开的命令预览也随设置刷新。
        _ = CommandPreferences.shared.generation
        let customPath = UserDefaults.standard.string(forKey: "tartPath") ?? ""
        let executable = installation?.executable ?? (customPath.isEmpty ? nil : URL(filePath: (customPath as NSString).expandingTildeInPath))
        return TartCommandContext(executable: executable, environment: environment, customExecutable: !customPath.isEmpty)
    }
}
