import AppKit
import ApplicationServices
import SwiftUI

@MainActor final class SettingsWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let scene: NowPlayingScene

    init(scene: NowPlayingScene) {
        self.scene = scene
        super.init()
    }

    func show() {
        scene.settings.refreshLaunchAtLoginStatus()
        scene.audioOutputs.refresh()

        if let window {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }

        let view = SettingsRootView(scene: scene)
        let hosting = NSHostingController(rootView: view)
        let win = NSWindow(contentViewController: hosting)
        win.title = "NowPlaying Settings"
        win.styleMask = [.titled, .closable, .miniaturizable]
        win.titlebarAppearsTransparent = false
        win.isReleasedWhenClosed = false
        win.setContentSize(NSSize(width: 480, height: 460))
        win.center()
        win.delegate = self
        self.window = win

        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
    }

    var isVisible: Bool { window?.isVisible == true }

    func contains(_ window: NSWindow?) -> Bool {
        guard let window, let settingsWindow = self.window else { return false }
        return window === settingsWindow || window.sheetParent === settingsWindow
    }
}

private struct SettingsRootView: View {
    let scene: NowPlayingScene
    @State private var cacheCleared = false

    var body: some View {
        TabView {
            generalTab
                .tabItem { Label("General", systemImage: "gearshape") }
            mediaTab
                .tabItem { Label("Media", systemImage: "music.note.list") }
            appearanceTab
                .tabItem { Label("Appearance", systemImage: "paintbrush") }
        }
        .frame(width: 480, height: 460)
    }

    private var generalTab: some View {
        @Bindable var settings = scene.settings
        return Form {
            Section("Startup") {
                Toggle("Launch NowPlaying at Login", isOn: $settings.launchAtLogin)
                Toggle("Open panel when launching manually", isOn: $settings.openPanelOnLaunch)
                Text("Login launch installs a LaunchAgent in ~/Library/LaunchAgents and starts quietly in the menu bar.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Interaction") {
                Toggle("Dismiss panel when clicking outside", isOn: $settings.dismissOnOutsideClick)
                Toggle("Enable keyboard shortcuts while panel is open", isOn: $settings.enableKeyboardShortcuts)
                Text("Space: Play/Pause · ← / →: Prev/Next · ⌘L: Lyrics · ⌘,: Settings · Esc: Dismiss")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("System & Permissions") {
                HStack {
                    Button("Automation…") {
                        openURL("x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")
                    }
                    Button("Accessibility…") {
                        let opts = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
                        _ = AXIsProcessTrustedWithOptions(opts)
                        openURL("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
                    }
                    Button("Menu Bar…") {
                        openURL("x-apple.systempreferences:com.apple.ControlCenter-Settings.extension")
                    }
                    Spacer()
                }
                Text(
                    AXIsProcessTrusted()
                        ? "Accessibility: Granted (system media keys enabled for browsers & other apps)."
                        : "Accessibility: Needed to send Play/Pause/Next/Prev media keys to browsers when JavaScript from Apple Events is off."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                HStack {
                    Text("NowPlaying 1.0 · Powered by Portal")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Quit NowPlaying", role: .destructive) {
                        NSApp.terminate(nil)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var mediaTab: some View {
        @Bindable var settings = scene.settings
        @Bindable var player = scene.player
        return Form {
            Section("Live Status") {
                HStack(spacing: 12) {
                    Cover(
                        index: player.index,
                        size: 40,
                        artwork: player.displayedArtwork
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(player.song.title)
                            .fontWeight(.medium)
                            .lineLimit(1)
                        Text(statusSubtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button("Refresh") {
                        player.refreshLiveNow()
                    }
                }
            }

            Section("Media Sources") {
                Toggle("Sync Apple Music", isOn: $settings.syncMusic)
                Toggle("Sync Spotify", isOn: $settings.syncSpotify)
                Toggle("Sync Web Browsers (Chrome, Canary, Safari, Edge, Brave, Arc)", isOn: $settings.syncBrowsers)
                Toggle("Sync Other Players (Apple TV, VLC, QuickTime)", isOn: $settings.syncOtherPlayers)
                Toggle("Portal Demo Mode (preview tracks)", isOn: $player.forceDemoMode)
                if let browser = player.browserJSNeeded {
                    Text("Tip: In \(browser), turn on View → Developer → Allow JavaScript from Apple Events for exact live playback progress & scrubbing.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("Artwork & Synced Lyrics") {
                Toggle("Fetch catalog album art (iTunes / Deezer fallback)", isOn: $settings.fetchCatalogArtwork)
                Toggle("Fetch time-synced lyrics (LRCLIB)", isOn: $settings.fetchOnlineLyrics)
                HStack {
                    Button("Clear Artwork & Lyrics Cache") {
                        player.clearMediaCache()
                        cacheCleared = true
                        Task {
                            try? await Task.sleep(for: .seconds(2))
                            cacheCleared = false
                        }
                    }
                    if cacheCleared {
                        Label("Cleared", systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.green)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var appearanceTab: some View {
        @Bindable var settings = scene.settings
        let outputs = scene.audioOutputs
        return Form {
            Section("Menu Bar & Panel") {
                Picker("Menu bar icon", selection: $settings.menuBarStyle) {
                    ForEach(MenuBarIconStyle.allCases) { style in
                        Text(style.label).tag(style)
                    }
                }
                Picker("Default expanded tab", selection: $settings.defaultTab) {
                    ForEach(DefaultExpandedTab.allCases) { tab in
                        Text(tab.label).tag(tab)
                    }
                }
                Toggle("Always open expanded (Queue / Lyrics)", isOn: $settings.startExpanded)
            }

            Section("Audio Output Device") {
                if outputs.devices.isEmpty {
                    Text("No CoreAudio output devices detected")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(outputs.devices) { device in
                        Button {
                            outputs.select(device)
                        } label: {
                            HStack {
                                Image(systemName: device.symbolName)
                                    .frame(width: 20)
                                Text(device.name)
                                Spacer()
                                if device.id == outputs.currentDeviceID {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(.tint)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                Button("Open macOS Sound Settings…") {
                    openURL("x-apple.systempreferences:com.apple.Sound-Settings.extension")
                }
            }
        }
        .formStyle(.grouped)
    }

    private var statusSubtitle: String {
        if scene.player.forceDemoMode {
            return "Portal Demo Mode"
        }
        if scene.player.isLiveActive {
            let state = scene.player.playing ? "Playing" : "Paused"
            return "\(scene.player.source.rawValue) · \(state) · \(scene.player.song.artist)"
        }
        return "Idle · Play Music, Spotify, YouTube, or VLC"
    }

    private func openURL(_ raw: String) {
        if let url = URL(string: raw) {
            NSWorkspace.shared.open(url)
        }
    }
}
