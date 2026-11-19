import AppKit

enum AppAppearance: String, CaseIterable {
    case system, light, dark

    static let storageKey = "appearance"

    var title: String {
        switch self {
        case .system: String(localized: "跟随系统")
        case .light: String(localized: "浅色")
        case .dark: String(localized: "深色")
        }
    }

    var icon: SolarIconName {
        switch self {
        case .system: .monitor
        case .light: .sun
        case .dark: .moon
        }
    }

    @MainActor static func applySaved() {
        let saved = UserDefaults.standard.string(forKey: storageKey).flatMap(Self.init(rawValue:)) ?? .system
        saved.apply()
    }

    @MainActor func apply() {
        NSApplication.shared.appearance = switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}
