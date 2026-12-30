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
        win.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        win.titlebarAppearsTransparent = true
        win.titleVisibility = .hidden
        win.titlebarSeparatorStyle = .none
        win.isMovableByWindowBackground = true
        win.appearance = scene.settings.panelAppearance.nsAppearance
        win.isReleasedWhenClosed = false
        win.setContentSize(NSSize(width: 520, height: 576))
        win.center()
        win.delegate = self
        self.window = win

        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
    }

    func applyAppearance(_ appearance: PanelAppearance) {
        window?.appearance = appearance.nsAppearance
    }

    var isVisible: Bool { window?.isVisible == true }

    func contains(_ window: NSWindow?) -> Bool {
        guard let window, let settingsWindow = self.window else { return false }
        return window === settingsWindow || window.sheetParent === settingsWindow
    }
}

// MARK: - Settings Tabs

private enum SettingsTab: Int, CaseIterable, Identifiable {
    case general = 0
    case media = 1
    case appearance = 2

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .general: "General"
        case .media: "Media"
        case .appearance: "Appearance"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .media: "music.note.list"
        case .appearance: "paintbrush"
        }
    }
}

// MARK: - Apple HIG Liquid Glass Components

private struct SettingsLiquidTabBar: View {
    @Binding var selection: SettingsTab
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var glassNamespace
    @State private var hoveredTab: SettingsTab?
    @State private var isDragging = false
    @State private var dragTarget: SettingsTab?

    private static let tabWidth: CGFloat = 104
    private static let barHeight: CGFloat = 34
    private static let inset: CGFloat = 3

    private var totalWidth: CGFloat {
        Self.tabWidth * CGFloat(SettingsTab.allCases.count) + Self.inset * 2
    }

    private var activeTab: SettingsTab {
        dragTarget ?? selection
    }

    var body: some View {
        GlassEffectContainer(spacing: 0) {
            HStack(spacing: 0) {
                ForEach(SettingsTab.allCases) { tab in
                    tabView(tab)
                }
            }
            .padding(Self.inset)
        }
        .frame(width: totalWidth, height: Self.barHeight)
        .background {
            let isDark = scheme == .dark
            Capsule()
                .fill(isDark ? Color.black.opacity(0.24) : Color.black.opacity(0.075))
                .overlay {
                    Capsule()
                        .fill(Color.white.opacity(isDark ? 0.05 : 0.22))
                }
                .overlay {
                    Capsule()
                        .strokeBorder(
                            LinearGradient(
                                colors: isDark
                                    ? [.white.opacity(0.18), .white.opacity(0.05)]
                                    : [.black.opacity(0.10), .white.opacity(0.45)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.5
                        )
                }
        }
        .contentShape(Capsule())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let candidate = tabAt(x: value.location.x)
                    if abs(value.translation.width) > 4 {
                        if !isDragging {
                            withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.78)) {
                                isDragging = true
                            }
                        }
                        if dragTarget != candidate {
                            withAnimation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.78)) {
                                dragTarget = candidate
                            }
                        }
                    }
                }
                .onEnded { value in
                    let target = dragTarget ?? tabAt(x: value.location.x)
                    withAnimation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.80)) {
                        isDragging = false
                        dragTarget = nil
                        if selection != target {
                            selection = target
                        }
                    }
                }
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Settings sections")
    }

    private func tabAt(x: CGFloat) -> SettingsTab {
        let localX = max(0, min(totalWidth - Self.inset * 2 - 1, x - Self.inset))
        let idx = min(SettingsTab.allCases.count - 1, max(0, Int(localX / Self.tabWidth)))
        return SettingsTab.allCases[idx]
    }

    @ViewBuilder
    private func tabView(_ tab: SettingsTab) -> some View {
        let isDark = scheme == .dark
        let ink = isDark ? Color.white : Color.black
        let isSelected = activeTab == tab
        let isHovered = hoveredTab == tab
        let fgOpacity = isSelected ? (isDark ? 1.0 : 0.92) : (isHovered ? 0.84 : (isDark ? 0.62 : 0.56))

        let label = HStack(spacing: 5) {
            Image(systemName: tab.symbol)
                .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
            Text(tab.title)
                .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
        }
        .foregroundStyle(ink.opacity(fgOpacity))
        .frame(width: Self.tabWidth, height: Self.barHeight - Self.inset * 2)
        .contentShape(Capsule())

        Group {
            if isSelected {
                label
                    .glassEffect(
                        .regular
                            .tint(.white.opacity(isDark ? (isDragging ? 0.22 : 0.14) : (isDragging ? 0.72 : 0.55)))
                            .interactive(),
                        in: .capsule
                    )
                    .glassEffectID("settingsTabLens", in: glassNamespace)
                    .scaleEffect(isDragging && !reduceMotion ? 1.04 : 1.0)
            } else {
                label
            }
        }
        .onHover { hovering in
            if hovering {
                hoveredTab = tab
            } else if hoveredTab == tab {
                hoveredTab = nil
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: fgOpacity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction {
            withAnimation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.80)) {
                selection = tab
            }
        }
    }
}

private struct GlassSettingsSection<Content: View>: View {
    let title: String
    let footer: String?
    @ViewBuilder let content: Content
    @Environment(\.colorScheme) private var scheme

    init(_ title: String, footer: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.footer = footer
        self.content = content()
    }

    var body: some View {
        let isDark = scheme == .dark
        let ink = isDark ? Color.white : Color.black
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(ink.opacity(isDark ? 0.54 : 0.58))
                .padding(.leading, 12)

            VStack(spacing: 0) {
                content
            }
            .background {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isDark ? Color.white.opacity(0.055) : Color.white.opacity(0.55))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: isDark
                                        ? [.white.opacity(0.15), .white.opacity(0.04)]
                                        : [.black.opacity(0.09), .black.opacity(0.04)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.5
                            )
                    }
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            if let footer {
                Text(footer)
                    .font(.system(size: 11))
                    .foregroundStyle(ink.opacity(isDark ? 0.42 : 0.52))
                    .padding(.horizontal, 12)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct GlassDivider: View {
    var inset: CGFloat = 14
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Rectangle()
            .fill(scheme == .dark ? Color.white.opacity(0.075) : Color.black.opacity(0.08))
            .frame(height: 0.5)
            .padding(.leading, inset)
    }
}

private struct GlassToggleRow: View {
    let title: String
    var subtitle: String? = nil
    var icon: String? = nil
    var iconTint: Color = .primary
    @Binding var isOn: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let isDark = scheme == .dark
        let ink = isDark ? Color.white : Color.black
        HStack(spacing: 11) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(iconTint)
                    .frame(width: 26, height: 26)
                    .background(ink.opacity(isDark ? 0.08 : 0.06), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(ink.opacity(0.92))
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(ink.opacity(isDark ? 0.46 : 0.56))
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 12)
            Toggle("", isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}

private struct GlassActionPill: View {
    let title: String
    var icon: String? = nil
    var tint: Color? = nil
    var foreground: Color? = nil
    let action: () -> Void

    @Environment(\.colorScheme) private var scheme
    @State private var isHovered = false

    var body: some View {
        let isDark = scheme == .dark
        let resolvedTint = tint ?? (isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.06))
        let resolvedForeground = foreground ?? (isDark ? Color.white.opacity(0.92) : Color.black.opacity(0.88))
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 11, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 12, weight: .medium))
            }
            .foregroundStyle(resolvedForeground)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .contentShape(Capsule())
            .glassEffect(
                .regular
                    .tint(isHovered ? resolvedTint.opacity(1.4) : resolvedTint)
                    .interactive(),
                in: .capsule
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

private struct GlassInlineSegmented<Option: Hashable & Identifiable>: View {
    let options: [Option]
    let label: (Option) -> String
    @Binding var selection: Option

    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var pillNS

    var body: some View {
        let isDark = scheme == .dark
        let ink = isDark ? Color.white : Color.black
        GlassEffectContainer(spacing: 0) {
            HStack(spacing: 2) {
                ForEach(options) { option in
                    let isSelected = option == selection
                    Button {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.80)) {
                            selection = option
                        }
                    } label: {
                        let text = Text(label(option))
                            .font(.system(size: 11.5, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(ink.opacity(isSelected ? 0.95 : 0.56))
                            .padding(.horizontal, options.count >= 4 ? 8.5 : 10)
                            .padding(.vertical, 4.5)
                            .contentShape(Capsule())

                        if isSelected {
                            text
                                .glassEffect(
                                    .regular
                                        .tint(.white.opacity(isDark ? 0.14 : 0.62))
                                        .interactive(),
                                    in: .capsule
                                )
                                .glassEffectID("inlinePill", in: pillNS)
                        } else {
                            text
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(2.5)
        }
        .background {
            Capsule()
                .fill(isDark ? Color.black.opacity(0.24) : Color.black.opacity(0.075))
                .overlay {
                    Capsule().strokeBorder(isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.10), lineWidth: 0.5)
                }
        }
    }
}

private struct KeycapBadge: View {
    let key: String
    let label: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let isDark = scheme == .dark
        let ink = isDark ? Color.white : Color.black
        HStack(spacing: 5) {
            Text(key)
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundStyle(ink.opacity(0.90))
                .padding(.horizontal, 6)
                .padding(.vertical, 2.5)
                .background(ink.opacity(isDark ? 0.11 : 0.07), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(ink.opacity(0.16), lineWidth: 0.5)
                }
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(ink.opacity(0.56))
        }
    }
}

// MARK: - Root Settings View

private struct SettingsRootView: View {
    let scene: NowPlayingScene
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedTab: SettingsTab = .general
    @State private var cacheCleared = false

    private var isDark: Bool { scheme == .dark }
    private var ink: Color { isDark ? .white : .black }

    var body: some View {
        let palette = scene.player.currentPalette

        VStack(spacing: 0) {
            // Unified transparent titlebar header hosting the Liquid Glass floating tab bar.
            HStack {
                Spacer()
                SettingsLiquidTabBar(selection: $selectedTab)
                Spacer()
            }
            .padding(.top, 12)
            .padding(.bottom, 12)

            ScrollView {
                VStack(spacing: 15) {
                    switch selectedTab {
                    case .general:
                        generalTab
                    case .media:
                        mediaTab
                    case .appearance:
                        appearanceTab
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 2)
                .padding(.bottom, 18)
            }
            .scrollIndicators(.hidden)
            .scrollEdgeEffectStyle(.soft, for: .all)
            .id(selectedTab)
            .transition(.opacity)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: selectedTab)
        }
        .frame(width: 520, height: 576)
        .ignoresSafeArea(edges: .top)
        .containerBackground(for: .window) {
            // Native window background preserves symmetric macOS 26 4-corner masking & specular rim.
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                isDark ? Color.black.opacity(0.28) : Color.white.opacity(0.36)

                Ellipse()
                    .fill(palette.primary.opacity(isDark ? 0.16 : 0.12))
                    .frame(width: 340, height: 180)
                    .offset(x: -90, y: -220)
                    .blur(radius: 64)

                Ellipse()
                    .fill(palette.secondary.opacity(isDark ? 0.14 : 0.10))
                    .frame(width: 320, height: 170)
                    .offset(x: 110, y: -200)
                    .blur(radius: 68)
            }
            .animation(.easeInOut(duration: 0.8), value: palette)
        }
    }

    // MARK: - General Tab

    private var generalTab: some View {
        @Bindable var settings = scene.settings
        let accessibilityGranted = AXIsProcessTrusted()

        return Group {
            GlassSettingsSection(
                "Startup",
                footer: "Login launch installs a per-user LaunchAgent in ~/Library/LaunchAgents and starts quietly in the menu bar."
            ) {
                GlassToggleRow(
                    title: "Launch NowPlaying at Login",
                    icon: "power",
                    iconTint: .mint,
                    isOn: $settings.launchAtLogin
                )
                GlassDivider(inset: 51)
                GlassToggleRow(
                    title: "Open panel when launching manually",
                    icon: "macwindow",
                    iconTint: .cyan,
                    isOn: $settings.openPanelOnLaunch
                )
            }

            GlassSettingsSection("Interaction") {
                GlassToggleRow(
                    title: "Dismiss panel when clicking outside",
                    icon: "cursorarrow.click",
                    iconTint: .indigo,
                    isOn: $settings.dismissOnOutsideClick
                )
                GlassDivider(inset: 51)
                GlassToggleRow(
                    title: "Enable keyboard shortcuts while panel is open",
                    icon: "keyboard",
                    iconTint: .purple,
                    isOn: $settings.enableKeyboardShortcuts
                )
                GlassDivider(inset: 14)
                HStack(spacing: 10) {
                    KeycapBadge(key: "Space", label: "Play")
                    KeycapBadge(key: "← / →", label: "Track")
                    KeycapBadge(key: "Tab", label: "Source")
                    KeycapBadge(key: "⌘L", label: "Lyrics")
                    KeycapBadge(key: "⌘,", label: "Settings")
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            GlassSettingsSection(
                "System & Permissions",
                footer: accessibilityGranted
                    ? "Accessibility is granted — system media keys are enabled for browsers & other players."
                    : "Accessibility allows sending Play/Pause/Next/Previous media keys when browser JS from Apple Events is off."
            ) {
                HStack(spacing: 8) {
                    GlassActionPill(title: "Automation…", icon: "gearshape.2") {
                        openURL("x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")
                    }
                    GlassActionPill(
                        title: "Accessibility…",
                        icon: accessibilityGranted ? "checkmark.shield.fill" : "hand.raised",
                        tint: accessibilityGranted ? .green.opacity(0.20) : .orange.opacity(0.20)
                    ) {
                        let opts = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
                        _ = AXIsProcessTrustedWithOptions(opts)
                        openURL("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
                    }
                    GlassActionPill(title: "Menu Bar…", icon: "menubar.rectangle") {
                        openURL("x-apple.systempreferences:com.apple.ControlCenter-Settings.extension")
                    }
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 11)

                GlassDivider(inset: 14)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("NowPlaying \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.1.0")")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(ink.opacity(0.88))
                        Text("Liquid Glass Menu Bar · Powered by Portal")
                            .font(.system(size: 11))
                            .foregroundStyle(ink.opacity(isDark ? 0.42 : 0.52))
                    }
                    Spacer()
                    GlassActionPill(
                        title: "Quit NowPlaying",
                        icon: "power",
                        tint: .red.opacity(isDark ? 0.24 : 0.14),
                        foreground: isDark ? Color(red: 1.0, green: 0.62, blue: 0.62) : Color(red: 0.78, green: 0.14, blue: 0.14)
                    ) {
                        NSApp.terminate(nil)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
    }

    // MARK: - Media Tab

    private var mediaTab: some View {
        @Bindable var settings = scene.settings
        @Bindable var player = scene.player
        let lyricsCount = player.song.lines.count
        let syncedLyrics = player.hasSyncedLyrics

        return Group {
            GlassSettingsSection("Live Status") {
                HStack(spacing: 12) {
                    Cover(
                        size: 46,
                        artwork: player.displayedArtwork
                    )
                    .shadow(color: .black.opacity(0.32), radius: 6, y: 2)

                    VStack(alignment: .leading, spacing: 3) {
                        Text(player.song.title)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(ink)
                            .lineLimit(1)

                        HStack(spacing: 6) {
                            Circle()
                                .fill(player.playing ? Color.green : ink.opacity(0.35))
                                .frame(width: 6, height: 6)
                            Text(statusSubtitle)
                                .font(.system(size: 11.5))
                                .foregroundStyle(ink.opacity(0.60))
                                .lineLimit(1)
                        }

                        if lyricsCount > 0 {
                            Text(syncedLyrics ? "Synced lyrics · \(lyricsCount) lines" : "Plain lyrics · \(lyricsCount) lines")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(ink.opacity(0.48))
                        }
                    }
                    Spacer(minLength: 8)
                    GlassActionPill(title: "Refresh", icon: "arrow.clockwise") {
                        player.refreshLiveNow()
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)

                if player.activeSessions.count > 1 {
                    GlassDivider(inset: 14)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Active Media Sessions")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(ink.opacity(0.55))
                            Spacer()
                            if scene.settings.preferredSource != nil {
                                Button("Auto") {
                                    scene.settings.preferredSource = nil
                                    player.refreshLiveNow()
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(ink.opacity(0.68))
                            }
                        }
                        ScrollView(.horizontal) {
                            HStack(spacing: 8) {
                                ForEach(player.activeSessions) { session in
                                    let isSelected = session.source == player.source
                                    GlassActionPill(
                                        title: session.source.rawValue,
                                        icon: session.source.symbolName,
                                        tint: isSelected
                                            ? ink.opacity(isDark ? 0.24 : 0.14)
                                            : ink.opacity(isDark ? 0.08 : 0.05),
                                        foreground: ink.opacity(isSelected ? 1.0 : 0.72)
                                    ) {
                                        scene.selectSource(session.source)
                                    }
                                    .help("\(session.title)\(session.artist.isEmpty ? "" : " — \(session.artist)")")
                                }
                            }
                        }
                        .scrollIndicators(.never)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            }

            GlassSettingsSection(
                "Media Sources",
                footer: player.browserJSNeeded.map {
                    "Tip: In \($0), turn on View → Developer → Allow JavaScript from Apple Events for exact live playback timing & scrubbing."
                }
            ) {
                GlassToggleRow(
                    title: "Sync Apple Music",
                    icon: "music.note",
                    iconTint: .pink,
                    isOn: $settings.syncMusic
                )
                GlassDivider(inset: 51)
                GlassToggleRow(
                    title: "Sync Spotify",
                    icon: "waveform.circle",
                    iconTint: .green,
                    isOn: $settings.syncSpotify
                )
                GlassDivider(inset: 51)
                GlassToggleRow(
                    title: "Sync Web Browsers",
                    subtitle: "Chrome, Canary, Safari, Edge, Brave, Arc, Vivaldi, Opera",
                    icon: "globe",
                    iconTint: .cyan,
                    isOn: $settings.syncBrowsers
                )
                GlassDivider(inset: 51)
                GlassToggleRow(
                    title: "Sync Other Players",
                    subtitle: "Apple TV, VLC, QuickTime Player",
                    icon: "play.rectangle",
                    iconTint: .orange,
                    isOn: $settings.syncOtherPlayers
                )
            }

            GlassSettingsSection("Artwork & Synced Lyrics") {
                GlassToggleRow(
                    title: "Fetch catalog album art",
                    subtitle: "iTunes Search (600×600) & Deezer fallback",
                    icon: "photo",
                    iconTint: .blue,
                    isOn: $settings.fetchCatalogArtwork
                )
                GlassDivider(inset: 51)
                GlassToggleRow(
                    title: "Fetch time-synced lyrics",
                    subtitle: "LRCLIB, iTunes canonical matching & NetEase fallback (including browsers)",
                    icon: "quote.bubble",
                    iconTint: .purple,
                    isOn: $settings.fetchOnlineLyrics
                )
                GlassDivider(inset: 14)
                HStack(spacing: 10) {
                    GlassActionPill(title: "Clear Artwork & Lyrics Cache", icon: "trash") {
                        player.clearMediaCache()
                        withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.78)) {
                            cacheCleared = true
                        }
                        Task { @MainActor in
                            try? await Task.sleep(for: .seconds(2))
                            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
                                cacheCleared = false
                            }
                        }
                    }
                    if cacheCleared {
                        Label("Cache cleared", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.green)
                            .transition(.opacity.combined(with: .scale(scale: 0.9)))
                    }
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
    }

    // MARK: - Appearance Tab

    private var appearanceTab: some View {
        @Bindable var settings = scene.settings
        let outputs = scene.audioOutputs

        return Group {
            GlassSettingsSection("Menu Bar & Panel") {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Panel theme")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(ink.opacity(0.92))
                        Text("Follow macOS appearance or pin Light / Dark")
                            .font(.system(size: 11))
                            .foregroundStyle(ink.opacity(isDark ? 0.46 : 0.56))
                    }
                    Spacer(minLength: 10)
                    GlassInlineSegmented(
                        options: PanelAppearance.allCases,
                        label: { $0.label },
                        selection: $settings.panelAppearance
                    )
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

                GlassDivider(inset: 14)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Menu bar icon")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(ink.opacity(0.92))
                        Text("Live artwork or minimal template glyph")
                            .font(.system(size: 11))
                            .foregroundStyle(ink.opacity(isDark ? 0.46 : 0.56))
                    }
                    Spacer(minLength: 10)
                    GlassInlineSegmented(
                        options: MenuBarIconStyle.allCases,
                        label: { $0 == .artwork ? "Artwork" : "Note" },
                        selection: $settings.menuBarStyle
                    )
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

                GlassDivider(inset: 14)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Collapse pill")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(ink.opacity(0.92))
                        Text("Active menu bar highlight tint")
                            .font(.system(size: 11))
                            .foregroundStyle(ink.opacity(isDark ? 0.46 : 0.56))
                    }
                    Spacer(minLength: 10)
                    GlassInlineSegmented(
                        options: MenuBarPillStyle.allCases,
                        label: { $0.label },
                        selection: $settings.menuBarPillStyle
                    )
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

                GlassDivider(inset: 14)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Default expanded tab")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(ink.opacity(0.92))
                        Text("Shown first when expanding the panel")
                            .font(.system(size: 11))
                            .foregroundStyle(ink.opacity(isDark ? 0.46 : 0.56))
                    }
                    Spacer(minLength: 10)
                    GlassInlineSegmented(
                        options: DefaultExpandedTab.allCases,
                        label: { $0.label },
                        selection: $settings.defaultTab
                    )
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

                GlassDivider(inset: 14)

                GlassToggleRow(
                    title: "Always open expanded (Queue / Lyrics)",
                    icon: "rectangle.expand.vertical",
                    iconTint: .teal,
                    isOn: $settings.startExpanded
                )
            }

            GlassSettingsSection("Audio Output Device") {
                if outputs.devices.isEmpty {
                    Text("No CoreAudio output devices detected")
                        .font(.system(size: 12.5))
                        .foregroundStyle(ink.opacity(0.50))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                } else {
                    ForEach(Array(outputs.devices.enumerated()), id: \.element.id) { idx, device in
                        let isActive = device.id == outputs.currentDeviceID
                        Button {
                            outputs.select(device)
                        } label: {
                            HStack(spacing: 11) {
                                Image(systemName: device.symbolName)
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundStyle(isActive ? ink : ink.opacity(0.66))
                                    .frame(width: 26, height: 26)
                                    .background(
                                        isActive ? ink.opacity(isDark ? 0.16 : 0.11) : ink.opacity(0.06),
                                        in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    )
                                Text(device.name)
                                    .font(.system(size: 13, weight: isActive ? .semibold : .regular))
                                    .foregroundStyle(ink.opacity(isActive ? 0.96 : 0.76))
                                    .lineLimit(1)
                                Spacer()
                                if isActive {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 11.5, weight: .bold))
                                        .foregroundStyle(ink)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(ink.opacity(isDark ? 0.14 : 0.10), in: Capsule())
                                }
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if idx < outputs.devices.count - 1 {
                            GlassDivider(inset: 51)
                        }
                    }
                }

                GlassDivider(inset: 14)

                HStack {
                    GlassActionPill(title: "Open macOS Sound Settings…", icon: "speaker.wave.2") {
                        openURL("x-apple.systempreferences:com.apple.Sound-Settings.extension")
                    }
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
    }

    private var statusSubtitle: String {
        if scene.player.automationDenied {
            return "Automation permission needed in System Settings"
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
