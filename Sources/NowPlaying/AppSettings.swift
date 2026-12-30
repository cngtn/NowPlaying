import AppKit
import Foundation

enum PanelAppearance: String, CaseIterable, Identifiable, Sendable {
    case system = "system"
    case light = "light"
    case dark = "dark"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

enum MenuBarIconStyle: String, CaseIterable, Identifiable, Sendable {
    case artwork = "artwork"
    case symbol = "symbol"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .artwork: "Album Artwork"
        case .symbol: "Minimal Music Note"
        }
    }
}

enum MenuBarPillStyle: String, CaseIterable, Identifiable, Sendable {
    case frosted = "frosted"
    case accent = "accent"
    case artwork = "artwork"
    case glass = "glass"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .frosted: "Frosted"
        case .accent: "Accent"
        case .artwork: "Artwork"
        case .glass: "Glass"
        }
    }
}

enum DefaultExpandedTab: String, CaseIterable, Identifiable, Sendable {
    case queue = "queue"
    case lyrics = "lyrics"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .queue: "Queue"
        case .lyrics: "Lyrics"
        }
    }
}

struct MediaBridgeConfig: Sendable, Equatable {
    let syncMusic: Bool
    let syncSpotify: Bool
    let syncBrowsers: Bool
    let syncOtherPlayers: Bool
    let fetchCatalogArtwork: Bool
    let fetchOnlineLyrics: Bool
    let preferredSource: MediaSource?
}

/// Manages a standard per-user LaunchAgent plist in ~/Library/LaunchAgents
/// so Launch at Login works reliably for /Applications/NowPlaying.app.
enum LaunchAtLoginManager {
    static let label = "com.cngtnn.NowPlayingBar"

    static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static var isEnabled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    static var targetExecutablePath: String {
        let installed = "/Applications/NowPlaying.app/Contents/MacOS/NowPlaying"
        if FileManager.default.isExecutableFile(atPath: installed) {
            return installed
        }
        return Bundle.main.executablePath ?? ProcessInfo.processInfo.arguments[0]
    }

    @discardableResult
    static func setEnabled(_ enabled: Bool) -> Bool {
        let fm = FileManager.default
        let url = plistURL
        if enabled {
            let dir = url.deletingLastPathComponent()
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let plist: [String: Any] = [
                "Label": label,
                "ProgramArguments": [targetExecutablePath, "--background"],
                "RunAtLoad": true,
                "KeepAlive": false,
                "ProcessType": "Interactive",
            ]
            guard let data = try? PropertyListSerialization.data(
                fromPropertyList: plist,
                format: .xml,
                options: 0
            ) else {
                return false
            }
            do {
                try data.write(to: url, options: .atomic)
                return true
            } catch {
                return false
            }
        } else {
            runLaunchctl(["bootout", "gui/\(getuid())", url.path])
            try? fm.removeItem(at: url)
            return !fm.fileExists(atPath: url.path)
        }
    }

    private static func runLaunchctl(_ args: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = args
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        try? process.run()
        process.waitUntilExit()
    }
}

@MainActor @Observable final class AppSettings {
    private let defaults = UserDefaults.standard

    var launchAtLogin: Bool {
        didSet {
            guard launchAtLogin != oldValue else { return }
            let ok = LaunchAtLoginManager.setEnabled(launchAtLogin)
            if !ok {
                launchAtLogin = LaunchAtLoginManager.isEnabled
            }
        }
    }

    var openPanelOnLaunch: Bool {
        didSet { defaults.set(openPanelOnLaunch, forKey: Keys.openPanelOnLaunch) }
    }

    var dismissOnOutsideClick: Bool {
        didSet { defaults.set(dismissOnOutsideClick, forKey: Keys.dismissOnOutsideClick) }
    }

    var enableKeyboardShortcuts: Bool {
        didSet { defaults.set(enableKeyboardShortcuts, forKey: Keys.enableKeyboardShortcuts) }
    }

    var startExpanded: Bool {
        didSet { defaults.set(startExpanded, forKey: Keys.startExpanded) }
    }

    var defaultTab: DefaultExpandedTab {
        didSet { defaults.set(defaultTab.rawValue, forKey: Keys.defaultTab) }
    }

    var panelAppearance: PanelAppearance {
        didSet {
            defaults.set(panelAppearance.rawValue, forKey: Keys.panelAppearance)
            onAppearanceChange?()
        }
    }

    var menuBarStyle: MenuBarIconStyle {
        didSet {
            defaults.set(menuBarStyle.rawValue, forKey: Keys.menuBarStyle)
            onAppearanceChange?()
        }
    }

    var menuBarPillStyle: MenuBarPillStyle {
        didSet {
            defaults.set(menuBarPillStyle.rawValue, forKey: Keys.menuBarPillStyle)
            onAppearanceChange?()
        }
    }

    var syncMusic: Bool {
        didSet {
            defaults.set(syncMusic, forKey: Keys.syncMusic)
            onMediaConfigChange?()
        }
    }

    var syncSpotify: Bool {
        didSet {
            defaults.set(syncSpotify, forKey: Keys.syncSpotify)
            onMediaConfigChange?()
        }
    }

    var syncBrowsers: Bool {
        didSet {
            defaults.set(syncBrowsers, forKey: Keys.syncBrowsers)
            onMediaConfigChange?()
        }
    }

    var syncOtherPlayers: Bool {
        didSet {
            defaults.set(syncOtherPlayers, forKey: Keys.syncOtherPlayers)
            onMediaConfigChange?()
        }
    }

    var fetchCatalogArtwork: Bool {
        didSet {
            defaults.set(fetchCatalogArtwork, forKey: Keys.fetchCatalogArtwork)
            onMediaConfigChange?()
        }
    }

    var fetchOnlineLyrics: Bool {
        didSet {
            defaults.set(fetchOnlineLyrics, forKey: Keys.fetchOnlineLyrics)
            onMediaConfigChange?()
        }
    }

    var preferredSource: MediaSource? {
        didSet {
            defaults.set(preferredSource?.rawValue ?? "", forKey: Keys.preferredSource)
            onSourcePreferenceChange?()
        }
    }

    @ObservationIgnored var onMediaConfigChange: (() -> Void)?
    @ObservationIgnored var onSourcePreferenceChange: (() -> Void)?
    @ObservationIgnored var onAppearanceChange: (() -> Void)?

    var mediaConfig: MediaBridgeConfig {
        MediaBridgeConfig(
            syncMusic: syncMusic,
            syncSpotify: syncSpotify,
            syncBrowsers: syncBrowsers,
            syncOtherPlayers: syncOtherPlayers,
            fetchCatalogArtwork: fetchCatalogArtwork,
            fetchOnlineLyrics: fetchOnlineLyrics,
            preferredSource: preferredSource
        )
    }

    private enum Keys {
        static let openPanelOnLaunch = "settings.openPanelOnLaunch"
        static let dismissOnOutsideClick = "settings.dismissOnOutsideClick"
        static let enableKeyboardShortcuts = "settings.enableKeyboardShortcuts"
        static let startExpanded = "settings.startExpanded"
        static let defaultTab = "settings.defaultTab"
        static let panelAppearance = "settings.panelAppearance"
        static let menuBarStyle = "settings.menuBarStyle"
        static let menuBarPillStyle = "settings.menuBarPillStyleV2"
        static let syncMusic = "settings.syncMusic"
        static let syncSpotify = "settings.syncSpotify"
        static let syncBrowsers = "settings.syncBrowsers"
        static let syncOtherPlayers = "settings.syncOtherPlayers"
        static let fetchCatalogArtwork = "settings.fetchCatalogArtwork"
        static let fetchOnlineLyrics = "settings.fetchOnlineLyrics"
        static let preferredSource = "settings.preferredSource"
    }

    init() {
        defaults.register(defaults: [
            Keys.openPanelOnLaunch: true,
            Keys.dismissOnOutsideClick: true,
            Keys.enableKeyboardShortcuts: true,
            Keys.startExpanded: false,
            Keys.defaultTab: DefaultExpandedTab.queue.rawValue,
            Keys.panelAppearance: PanelAppearance.system.rawValue,
            Keys.menuBarStyle: MenuBarIconStyle.artwork.rawValue,
            Keys.menuBarPillStyle: MenuBarPillStyle.frosted.rawValue,
            Keys.syncMusic: true,
            Keys.syncSpotify: true,
            Keys.syncBrowsers: true,
            Keys.syncOtherPlayers: true,
            Keys.fetchCatalogArtwork: true,
            Keys.fetchOnlineLyrics: true,
            Keys.preferredSource: "",
        ])

        launchAtLogin = LaunchAtLoginManager.isEnabled
        openPanelOnLaunch = defaults.bool(forKey: Keys.openPanelOnLaunch)
        dismissOnOutsideClick = defaults.bool(forKey: Keys.dismissOnOutsideClick)
        enableKeyboardShortcuts = defaults.bool(forKey: Keys.enableKeyboardShortcuts)
        startExpanded = defaults.bool(forKey: Keys.startExpanded)
        defaultTab = DefaultExpandedTab(rawValue: defaults.string(forKey: Keys.defaultTab) ?? "") ?? .queue
        panelAppearance = PanelAppearance(rawValue: defaults.string(forKey: Keys.panelAppearance) ?? "") ?? .system
        menuBarStyle = MenuBarIconStyle(rawValue: defaults.string(forKey: Keys.menuBarStyle) ?? "") ?? .artwork
        menuBarPillStyle = MenuBarPillStyle(rawValue: defaults.string(forKey: Keys.menuBarPillStyle) ?? "") ?? .frosted
        syncMusic = defaults.bool(forKey: Keys.syncMusic)
        syncSpotify = defaults.bool(forKey: Keys.syncSpotify)
        syncBrowsers = defaults.bool(forKey: Keys.syncBrowsers)
        syncOtherPlayers = defaults.bool(forKey: Keys.syncOtherPlayers)
        fetchCatalogArtwork = defaults.bool(forKey: Keys.fetchCatalogArtwork)
        fetchOnlineLyrics = defaults.bool(forKey: Keys.fetchOnlineLyrics)
        let prefRaw = defaults.string(forKey: Keys.preferredSource) ?? ""
        preferredSource = MediaSource(rawValue: prefRaw).flatMap { $0 == .none ? nil : $0 }
    }

    func refreshLaunchAtLoginStatus() {
        let actual = LaunchAtLoginManager.isEnabled
        if launchAtLogin != actual {
            launchAtLogin = actual
        }
    }
}
