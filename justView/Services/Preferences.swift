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

enum FolderBrowsingMode: String, CaseIterable, Sendable {
    case automatic, photos, videos, all

    var title: String {
        switch self {
        case .automatic: "Automatic"
        case .photos: "Photos Only"
        case .videos: "Videos Only"
        case .all: "Photos and Videos"
        }
    }

    func includes(_ url: URL, openedVideo: Bool) -> Bool {
        switch self {
        case .automatic: SupportedTypeRegistry.isVideo(url: url) == openedVideo
        case .photos: !SupportedTypeRegistry.isVideo(url: url)
        case .videos: SupportedTypeRegistry.isVideo(url: url)
        case .all: true
        }
    }
}

enum VideoEndMode: String, CaseIterable {
    case stop, repeatOne, next

    var title: String {
        switch self {
        case .stop: "Stop at End"
        case .repeatOne: "Repeat Video"
        case .next: "Play Next Video"
        }
    }

    var symbol: String {
        switch self {
        case .stop: "stop.fill"
        case .repeatOne: "repeat.1"
        case .next: "forward.end.fill"
        }
    }
}

extension Notification.Name {
    static let folderBrowsingModeChanged = Notification.Name("justView.folderBrowsingModeChanged")
    static let videoEndModeChanged = Notification.Name("justView.videoEndModeChanged")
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

    var folderBrowsingMode: FolderBrowsingMode {
        get { FolderBrowsingMode(rawValue: defaults.string(forKey: Keys.folderBrowsingMode) ?? "") ?? .automatic }
        set {
            guard folderBrowsingMode != newValue else { return }
            defaults.set(newValue.rawValue, forKey: Keys.folderBrowsingMode)
            NotificationCenter.default.post(name: .folderBrowsingModeChanged, object: self)
        }
    }

    var videoEndMode: VideoEndMode {
        get { VideoEndMode(rawValue: defaults.string(forKey: Keys.videoEndMode) ?? "") ?? .stop }
        set {
            guard videoEndMode != newValue else { return }
            defaults.set(newValue.rawValue, forKey: Keys.videoEndMode)
            NotificationCenter.default.post(name: .videoEndModeChanged, object: self)
        }
    }

    // Access only when opening a movie. Tests using an injected defaults suite
    // can exercise persistence without reading or writing a viewer's settings.
    private var videoDefaults: UserDefaults? {
        if defaults === UserDefaults.standard && NSClassFromString("XCTestCase") != nil { return nil }
        return defaults
    }

    var videoRate: Float {
        get {
            let value = videoDefaults?.float(forKey: "videoRate") ?? 1
            return (0.5...2).contains(value) ? value : 1
        }
        set { videoDefaults?.set(newValue, forKey: "videoRate") }
    }

    var videoVolume: Float {
        get {
            let value = videoDefaults?.object(forKey: "videoVolume") as? NSNumber
            return max(0, min(1, value?.floatValue ?? 1))
        }
        set { videoDefaults?.set(newValue, forKey: "videoVolume") }
    }

    var videoMuted: Bool {
        get { videoDefaults?.bool(forKey: "videoMuted") ?? false }
        set { videoDefaults?.set(newValue, forKey: "videoMuted") }
    }

    var sparkleAutoCheck: Bool {
        get { defaults.bool(forKey: Keys.sparkleAutoCheck) }
        set { defaults.set(newValue, forKey: Keys.sparkleAutoCheck) }
    }

    private enum Keys {
        static let folderBrowsingMode = "folderBrowsingMode"
        static let appearance = "appearance"
        static let preloadingMode = "preloadingMode"
        static let nameSortOrder = "nameSortOrder"
        static let videoEndMode = "videoEndMode"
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
