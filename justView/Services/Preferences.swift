import AppKit
import Foundation

enum AppearancePreference: String, CaseIterable {
    case system
    case light
    case dark

    var settingsTitle: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }

    func apply() {
        switch self {
        case .system:
            NSApp.appearance = nil
        case .light:
            NSApp.appearance = NSAppearance(named: .aqua)
        case .dark:
            NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

enum PreloadingMode: String, CaseIterable {
    case disabled
    case adjacent
    case extended

    var settingsTitle: String {
        switch self {
        case .disabled: return "Off"
        case .adjacent: return "Adjacent (±1)"
        case .extended: return "Extended (±4)"
        }
    }

    var neighborRadius: Int {
        switch self {
        case .disabled: return 0
        case .adjacent: return 1
        case .extended: return 4
        }
    }

    var cacheByteLimit: Int {
        switch self {
        case .disabled: return 0
        case .adjacent: return 256 * 1024 * 1024
        case .extended: return 2048 * 1024 * 1024
        }
    }
}

enum NameSortOrder: String, CaseIterable {
    case finder
    case strict

    var settingsTitle: String {
        switch self {
        case .finder: return "Like Finder"
        case .strict: return "Strict name"
        }
    }
}

final class Preferences {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        registerDefaults()
    }

    private func registerDefaults() {
        defaults.register(defaults: [
            Keys.appearance: AppearancePreference.system.rawValue,
            Keys.preloadingMode: PreloadingMode.adjacent.rawValue,
            Keys.nameSortOrder: NameSortOrder.finder.rawValue,
            Keys.sparkleAutoCheck: true,
        ])
    }

    var appearance: AppearancePreference {
        get {
            AppearancePreference(rawValue: defaults.string(forKey: Keys.appearance) ?? "") ?? .system
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.appearance)
        }
    }

    var preloadingMode: PreloadingMode {
        get {
            PreloadingMode(rawValue: defaults.string(forKey: Keys.preloadingMode) ?? "") ?? .adjacent
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.preloadingMode)
        }
    }

    var nameSortOrder: NameSortOrder {
        get {
            NameSortOrder(rawValue: defaults.string(forKey: Keys.nameSortOrder) ?? "") ?? .finder
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.nameSortOrder)
        }
    }

    var sparkleAutoCheck: Bool {
        get { defaults.bool(forKey: Keys.sparkleAutoCheck) }
        set { defaults.set(newValue, forKey: Keys.sparkleAutoCheck) }
    }

    private enum Keys {
        static let appearance = "appearance"
        static let preloadingMode = "preloadingMode"
        static let nameSortOrder = "nameSortOrder"
        static let sparkleAutoCheck = "sparkleAutoCheck"
    }
}

extension NameSortOrder {
    func compare(_ lhs: String, _ rhs: String) -> ComparisonResult {
        switch self {
        case .finder:
            return lhs.localizedStandardCompare(rhs)
        case .strict:
            return lhs.compare(rhs)
        }
    }
}