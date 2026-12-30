import AppKit
import Portal
import SwiftUI

private struct StatusGlyph: View {
    let scene: NowPlayingScene
    @Namespace private var artwork

    var body: some View {
        SharedCoverGlyph(scene: scene, handoff: Handoff(), inline: true)
            .frame(width: 17, height: 17)
            .sharedElementSource(id: "cover", in: artwork)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .sharedElementTransition(progress: scene.glyph.lift, in: artwork)
            .onAppear { scene.glyphNamespace = artwork }
    }
}

private struct PanelContent: View {
    let scene: NowPlayingScene

    var body: some View {
        let side = PlayerLayout.coverSize
        Card(scene: scene)
            // Leave the destination at rest while the glass expands behind it.
            .overlay(alignment: .topLeading) {
                if let namespace = scene.glyphNamespace {
                    SharedCoverGlyph(scene: scene, handoff: scene.glyph)
                        .frame(width: side, height: side)
                        .background {
                            if CommandLine.arguments.contains("--check") { GlyphProbe(scene: scene) }
                        }
                        .sharedElementDestination(id: "cover", in: namespace)
                        .padding(.top, PlayerLayout.coverOffset.y - side / 2)
                        .padding(.leading, 14)
                }
            }
    }
}

// Only installed during checks. Measure the real host, including its window handoff.
private struct GlyphProbe: NSViewRepresentable {
    let scene: NowPlayingScene
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        scene.checkedGlyph = view
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
}

@main @MainActor final class NowPlayingApp: NSObject, NSApplicationDelegate {
    static func main() {
        if CommandLine.arguments.contains("--probe-live") {
            let outputs = AudioOutputManager()
            var finished = false
            Task {
                let bridge = MediaBridge()
                var snap = await bridge.fetchSnapshot()
                if let first = snap, first.lyrics.isEmpty {
                    try? await Task.sleep(for: .milliseconds(1800))
                    snap = await bridge.fetchSnapshot()
                }
                if let snap {
                    let synced = snap.lyrics.first?.time != nil
                    let sources = snap.availableSources.map(\.rawValue).joined(separator: ",")
                    print("LIVE source=\(snap.source.rawValue) available=[\(sources)] playing=\(snap.isPlaying) title=\(snap.title) artist=\(snap.artist) album=\(snap.album) duration=\(Int(snap.duration))s elapsed=\(Int(snap.elapsed))s fav=\(snap.isFavorited) artworkBytes=\(snap.artworkData?.count ?? 0) queueCount=\(snap.queue.count) lyricsLines=\(snap.lyrics.count) syncedLyrics=\(synced) jsHint=\(snap.browserJSNeeded ?? "none")")
                } else {
                    print("LIVE source=none lastError=\(bridge.lastError ?? "none")")
                }
                finished = true
            }
            let deadline = Date().addingTimeInterval(12)
            while !finished && Date() < deadline {
                RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05))
            }
            if !finished {
                print("LIVE timedOut=true (likely awaiting macOS Automation permission prompt)")
            }
            print("AUDIO current=\(outputs.currentDeviceName) symbol=\(outputs.currentSymbolName) devices=\(outputs.devices.map(\.name))")
            return
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let controller = NowPlayingApp()
        app.delegate = controller
        withExtendedLifetime(controller) { app.run() }
    }

    let scene = NowPlayingScene()
    lazy var item = NSStatusBar.system.statusItem(withLength: 28)
    lazy var presentation = PanelPresentation { [scene] in PanelContent(scene: scene) }
    lazy var settingsWindow = SettingsWindowController(scene: scene)
    var panel: NSPanel { presentation.window }
    lazy var highlight = StatusItemSelection(item: item)
    let pillBackdrop = StatusPillBackdrop()
    var clock: Timer?
    var motion = Motion()
    // Outside dismissal scales the current layout, including an expanded queue/lyrics pane.
    var returningExpansion: Double?
    var handoff = Handoff()
    var presentedScreen: NSScreen?
    var anchor = CGRect.zero
    var area = CGRect.zero
    var source: CGPoint { CGPoint(x: anchor.midX, y: anchor.midY) }
    var top: CGFloat { area.maxY }
    var maxHeight: CGFloat { min(640, max(186, area.height)) }
    var wheelTime = 0.0
    var releaseTimer: Timer?
    var local: Any?
    var global: Any?
    var checking = false
    var icon = NSImage()
    var chevrons: [NSImage] = []
    var buttonFrame = -1
    var lastArtworkRevision = -1

    func applicationDidFinishLaunching(_ notification: Notification) {
        checking = CommandLine.arguments.contains("--check")
        // Keep the shadow behind the menu bar so adjacent items still receive clicks.
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue - 1)
        panel.collectionBehavior.insert(.canJoinAllSpaces)
        applyAppearance()

        scene.expand = { [weak self] in
            guard let self else { return }
            settle(scene.expansion > 0.5 ? 1 : 2)
        }
        scene.dismiss = { [weak self] in
            self?.dismiss()
        }
        scene.openSettings = { [weak self] in
            guard let self else { return }
            settingsWindow.show()
        }
        scene.player.mediaConfigProvider = { [weak self] in
            self?.scene.settings.mediaConfig ?? MediaBridgeConfig(
                syncMusic: true,
                syncSpotify: true,
                syncBrowsers: true,
                syncOtherPlayers: true,
                fetchCatalogArtwork: true,
                fetchOnlineLyrics: true,
                preferredSource: nil
            )
        }
        scene.settings.onMediaConfigChange = { [weak self] in
            self?.scene.player.clearMediaCache()
        }
        scene.settings.onSourcePreferenceChange = { [weak self] in
            self?.scene.player.refreshLiveNow()
        }
        scene.settings.onAppearanceChange = { [weak self] in
            guard let self else { return }
            applyAppearance()
            refreshIcon()
            applyButtonFrame(buttonFrame)
            syncHighlightVisuals(progress: scene.reveal)
        }
        if !checking {
            scene.player.lyrics = scene.settings.defaultTab == .lyrics
        }

        refreshIcon()
        if !checking {
            scene.player.startLiveSync()
        }
        clock = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateTime() }
        }

        // Keep the status item width constant as its glyph transitions into the chevron.
        let symbol = NSImage(systemSymbolName: "chevron.up", accessibilityDescription: nil)!
            .withSymbolConfiguration(.init(pointSize: 11, weight: .semibold))!
        chevrons = (0...24).map { index in
            let opacity = CGFloat(index) / 24
            let frame = NSImage(size: icon.size, flipped: false) { bounds in
                let rect = CGRect(
                    x: (bounds.width - symbol.size.width) / 2,
                    y: (bounds.height - symbol.size.height) / 2,
                    width: symbol.size.width,
                    height: symbol.size.height
                )
                symbol.draw(in: rect, from: .zero, operation: .sourceOver, fraction: opacity)
                return true
            }
            frame.isTemplate = true
            return frame
        }

        // Expanded interface sessions force a binary highlight. Own activation
        // so partial pulls and reversals never compete with the system capsule.
        if let button = item.button {
            button.target = self
            button.action = #selector(togglePanel)
            button.sendAction(on: .leftMouseDown)
        }
        let artwork = NSHostingView(rootView: StatusGlyph(scene: scene))
        artwork.sizingOptions = []
        highlight.installContent(artwork)
        updateAnchor()
        highlight.onMove = { [weak self] in
            guard let self else { return }
            updateAnchor()
            if panel.isVisible { render() }
        }
        highlight.sync()

        local = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .scrollWheel, .leftMouseDown, .rightMouseDown]) {
            [weak self] event in self?.handle(event) == true ? nil : event
        }
        if !checking {
            global = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
                [weak self] _ in
                guard let self else { return }
                guard self.scene.settings.dismissOnOutsideClick else { return }
                // A status click can arrive globally before its local action.
                if self.item.button?.window?.frame.contains(NSEvent.mouseLocation) == true { return }
                self.dismiss()
            }
        }
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(reposition),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(systemColorsDidChange),
            name: NSColor.systemColorsDidChangeNotification,
            object: nil
        )
        NSWorkspace.shared.notificationCenter.addObserver(
            self,
            selector: #selector(activeSpaceDidChange),
            name: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil
        )
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(systemThemeDidChange),
            name: Notification.Name("AppleInterfaceThemeChangedNotification"),
            object: nil
        )
        if checking {
            Task { await self.check() }
        } else if !CommandLine.arguments.contains("--background"), scene.settings.openPanelOnLaunch {
            // Open the panel briefly after launch so opening NowPlaying.app from
            // Applications/Spotlight gives immediate visual confirmation.
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(350))
                self?.present()
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !presentation.isPresented { present() }
        return true
    }

    func updateTime() {
        highlight.sync()
        let now = Date()
        scene.player.tick(now)
        if lastArtworkRevision != scene.player.artworkRevision {
            refreshIcon()
            if panel.isVisible { syncHighlightVisuals(progress: scene.reveal) }
        }
    }

    func applyAppearance() {
        let appearance = scene.settings.panelAppearance
        panel.appearance = appearance.nsAppearance
        settingsWindow.applyAppearance(appearance)
    }

    @objc func systemColorsDidChange() {
        syncHighlightVisuals(progress: scene.reveal)
    }

    @objc func activeSpaceDidChange() {
        syncHighlightVisuals(progress: scene.reveal)
    }

    @objc func systemThemeDidChange() {
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(80))
            guard let self else { return }
            applyAppearance()
            updateAnchor()
            refreshIcon()
            syncHighlightVisuals(progress: scene.reveal)
        }
    }

    var isMultiDisplaySeparateSpaces: Bool {
        NSScreen.screensHaveSeparateSpaces && NSScreen.screens.count > 1
    }

    var usesCustomPillOverlay: Bool {
        switch scene.settings.menuBarPillStyle {
        case .frosted:
            // Replace Portal 7.3.0's opaque gray multi-display capsule with a live frosted
            // NSVisualEffectView pill while chevron.up is active; keep native 15% pill on 1 display
            // and during fade-in/out when chevron == 0 to prevent double-artwork ghosting.
            return isMultiDisplaySeparateSpaces && buttonFrame > 0
        case .accent, .artwork:
            return true
        case .glass:
            return false
        }
    }

    var pillIsVisible: Bool { usesCustomPillOverlay ? pillBackdrop.isVisible : highlight.isVisible }
    var pillOpacity: CGFloat { usesCustomPillOverlay ? pillBackdrop.opacity : highlight.opacity }

    func syncHighlightVisuals(progress: Double) {
        if usesCustomPillOverlay {
            // Turn off Portal's opaque gray selection window so NSVisualEffectView blurs the
            // real live wallpaper behind the menu bar instead of Portal's flat gray capsule.
            highlight.progress = 0
            pillBackdrop.update(
                button: item.button,
                style: scene.settings.menuBarPillStyle,
                progress: progress,
                artworkPalette: scene.player.currentPalette,
                isLiveActive: scene.player.isLiveActive
            )
        } else {
            pillBackdrop.hide()
            highlight.progress = progress
        }
    }

    func applyButtonFrame(_ frameIndex: Int) {
        if scene.settings.menuBarPillStyle == .glass {
            highlight.setIndicatorImage(nil)
            let image = frameIndex < 0 ? icon : chevrons[frameIndex]
            highlight.setImage(image, contentOnly: frameIndex < 0)
        } else {
            highlight.setImage(icon, contentOnly: true)
            highlight.setIndicatorImage(frameIndex <= 0 ? nil : chevrons[frameIndex])
        }
    }

    func refreshIcon() {
        lastArtworkRevision = scene.player.artworkRevision
        let view = SharedCoverGlyph(scene: scene, handoff: Handoff(), inline: true)
            .frame(width: 20, height: 19)
            .environment(\.colorScheme, scene.menuBarDark ? .dark : .light)
        let renderer = ImageRenderer(content: view)
        renderer.scale = item.button?.window?.backingScaleFactor ?? 1
        icon = renderer.nsImage!
        icon.isTemplate = !checking && scene.settings.menuBarStyle == .symbol
        if scene.settings.menuBarPillStyle != .glass || buttonFrame < 0 {
            highlight.setImage(icon, contentOnly: true)
        }
        let song = scene.player.song
        let sourceTag = scene.player.isLiveActive ? " (\(scene.player.source.rawValue))" : ""
        item.button?.toolTip = "Now Playing\(sourceTag) · \(song.title) — \(song.artist) · Option-click to quit"
        highlight.sync()
        item.button?.setAccessibilityLabel("Now Playing · \(song.title)")
    }

    @objc func togglePanel() {
        if NSEvent.modifierFlags.contains(.option) { NSApp.terminate(nil); return }
        highlight.sync()
        if presentation.isPresented && presentedScreen == item.button?.window?.screen { dismiss() }
        else { present() }
    }

    func updateAnchor() {
        guard let button = item.button, let window = button.window, let screen = window.screen else { return }
        let rect = window.convertToScreen(button.convert(button.bounds, to: nil))
        anchor = highlight.frame ?? rect
        let visible = screen.visibleFrame
        let edge = min(visible.maxY, screen.frame.maxY - NSStatusBar.system.thickness) - 5
        area = CGRect(
            x: visible.minX + 8,
            y: visible.minY + 12,
            width: visible.width - 16,
            height: edge - visible.minY - 12
        )
        let dark = button.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let appearanceChanged = scene.menuBarDark != dark
        scene.menuBarDark = dark
        let tint = dark ? NSColor.white : NSColor.black
        scene.sourceTint = Color(nsColor: tint.withAlphaComponent(0.92))
        if appearanceChanged { refreshIcon() }
    }

    func present() {
        presentedScreen = item.button?.window?.screen
        updateAnchor()
        scene.player.startPreview()
        if !panel.isVisible {
            returningExpansion = nil
        }
        render()
        let initialTarget: Double = (!checking && scene.settings.startExpanded) ? 2 : 1
        settle(initialTarget)
    }

    @objc func reposition() {
        highlight.sync()
        if panel.isVisible { dismiss() }
    }

    func dismiss() {
        guard panel.isVisible else { return }
        settle(0)
    }

    func settle(_ target: Double) {
        releaseTimer?.invalidate()
        if target == 0 && motion.value > 1 {
            returningExpansion = scene.expansion
            motion.value = 1
            motion.velocity = 0
        }
        if motion.tracking || handoff.flight.tracking {
            handoff.flight.velocity = motion.velocity
        }
        handoff.animate(to: min(1, target), panelValue: motion.value)
        motion.animate(to: target)
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            handoff = Handoff(flight: Motion(value: min(1, target), target: min(1, target)))
            motion.value = target
            motion.velocity = 0
        }
        presentation.setPresented(target != 0, makeKey: !checking) { [weak self] dt in
            guard let self else { return true }
            motion.tick(dt)
            handoff.tick(dt, panel: motion)
            render()
            return motion.settled && handoff.flight.settled
        } completion: { [weak self] in
            guard let self else { return }
            if motion.target == 0 {
                handoff = Handoff()
                returningExpansion = nil
            } else if let expanded = returningExpansion {
                returningExpansion = nil
                motion.value = 1 + expanded
                settle(expanded >= 0.5 ? 2 : 1)
            }
        }
    }

    func render() {
        let p = min(1, max(0, motion.value))
        scene.reveal = p
        scene.expansion = returningExpansion ?? min(1, max(0, motion.value - 1))
        scene.travel = max(1, min(maxHeight, scene.expanded) - scene.compact)
        if motion.tracking {
            handoff = Handoff(flight: Motion(value: p, target: min(1, motion.target), tracking: true))
        }
        let frameIndex = handoff.atSource ? -1 : Int((handoff.chevron * 24).rounded())
        if buttonFrame != frameIndex {
            buttonFrame = frameIndex
            applyButtonFrame(frameIndex)
            if frameIndex < 0 { refreshIcon() }
        }
        syncHighlightVisuals(progress: p)
        let height = ceil(scene.height)
        let x = min(max(source.x - scene.cardWidth / 2, area.minX), area.maxX - scene.cardWidth)
        let card = CGRect(x: round(x), y: top - height, width: scene.cardWidth, height: height)
        scene.glyph = handoff
        presentation.layout(card)
    }

    func handle(_ event: NSEvent) -> Bool {
        if highlight.contains(event) { return false }
        if event.type == .keyDown && event.modifierFlags.contains(.command) && event.charactersIgnoringModifiers == "q" {
            NSApp.terminate(nil)
            return true
        }
        if event.type == .keyDown && event.modifierFlags.contains(.command) && event.charactersIgnoringModifiers == "," {
            settingsWindow.show()
            return true
        }
        if settingsWindow.contains(event.window) {
            return false
        }
        guard panel.isVisible else { return false }
        if event.type == .keyDown {
            guard checking || scene.settings.enableKeyboardShortcuts else { return false }
            if event.keyCode == 53 { dismiss(); return true }
            if event.keyCode == 49 { scene.player.toggle(); return true }
            if event.keyCode == 123 { scene.player.previousTrack(); return true }
            if event.keyCode == 124 { scene.player.nextTrack(); return true }
            if event.keyCode == 48 && scene.player.activeSessions.count > 1 {
                scene.cycleSource(forward: !event.modifierFlags.contains(.shift))
                return true
            }
            if event.modifierFlags.contains(.command) && event.charactersIgnoringModifiers == "l" {
                scene.player.lyrics.toggle()
                if scene.expansion < 0.5 { settle(2) }
                return true
            }
            return false
        }
        guard event.window === panel else {
            if event.window !== item.button?.window && event.type != .scrollWheel &&
                (checking || scene.settings.dismissOnOutsideClick) {
                dismiss()
            }
            return false
        }
        let point = panel.convertPoint(toScreen: event.locationInWindow)
        if event.type != .scrollWheel {
            if !presentation.cardFrame.contains(point) {
                if checking || scene.settings.dismissOnOutsideClick { dismiss() }
                return true
            }
            return false
        }
        let delta = event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : 16)
        // When fully expanded, let scrolling inside the lyrics/queue content pane
        // browse tracks or lyrics (with full momentum), while scrolling on the top
        // compact header or while mid-pull continues driving Portal's pull gesture.
        let inExpandedContent = scene.expansion >= 0.99
            && !motion.tracking
            && presentation.cardFrame.contains(point)
            && point.y < presentation.cardFrame.maxY - (PlayerLayout.compactHeight + 42)
        if inExpandedContent {
            if scene.player.lyrics {
                if let handler = scene.handleLyricsScroll,
                   handler(delta, event.phase, event.momentumPhase) {
                    return true
                }
            } else {
                return false
            }
        }
        if !event.momentumPhase.isEmpty {
            return true
        }
        if event.phase.contains(.cancelled) { settle(motion.target); return true }
        if event.phase.contains(.ended) {
            if event.timestamp - wheelTime > 0.09 { motion.velocity = 0 }
            release()
            return true
        }
        if delta != 0 && abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX) {
            pull(delta, time: event.timestamp)
            releaseTimer?.invalidate()
            if event.phase.isEmpty {
                releaseTimer = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: false) { [weak self] _ in
                    MainActor.assumeIsolated { self?.release() }
                }
            }
        }
        return true
    }

    func pull(_ delta: Double, time: Double) {
        if abs(delta) > 0.001 {
            motion.pull(delta, travel: max(1, scene.travel), dt: min(0.04, time - wheelTime))
            render()
        }
        wheelTime = time
    }

    func release() {
        guard motion.tracking else { return }
        motion.release()
        if motion.target == 0 { dismiss() } else { settle(motion.target) }
    }

    // MARK: - Self-verification checks (--check)

    func waitForRest() async {
        for _ in 0..<150 {
            try? await Task.sleep(for: .milliseconds(20))
            if !presentation.isAnimating { return }
        }
        preconditionFailure("Panel stopped animating before reaching its destination")
    }

    func checkGlyph() async {
        try? await Task.sleep(for: .milliseconds(80))
        guard let glyph = scene.checkedGlyph, glyph.window === panel else {
            preconditionFailure("Shared glyph did not settle inline")
        }
        guard let screen = item.button?.window?.screen else {
            preconditionFailure("Missing status display")
        }
        precondition(panel.screen == screen && screen.visibleFrame.contains(presentation.cardFrame))
        print("Now Playing", screen.localizedName, panel.backingScaleFactor)
        let landing = panel.convertToScreen(glyph.convert(glyph.bounds, to: nil))
        let offset = PlayerLayout.coverOffset.x
        precondition(abs(landing.midX - panel.frame.midX - offset) < 1)
        precondition(abs(landing.midY - top + PlayerLayout.coverOffset.y) < 1)
        pull(-90, time: 0.01)
        try? await Task.sleep(for: .milliseconds(100))
        guard let surface = glyph.window, surface !== panel, surface.ignoresMouseEvents else {
            preconditionFailure("Missing shared element during gesture")
        }
        precondition(surface.screen == screen)
        let halfway = surface.convertToScreen(glyph.convert(glyph.bounds, to: nil))
        precondition(abs(halfway.midY - (landing.midY + source.y) / 2) < 1)
        pull(90, time: 0.02)
        release()
        await waitForRest()
        precondition(glyph.window === panel && scene.checkedGlyph === glyph && !surface.isVisible)
    }

    func check() async {
        try? await Task.sleep(for: .milliseconds(900))
        // 1. Verify Handoff spring & chevron curves.
        var sample = Handoff()
        var opening = Motion(target: 1)
        sample.animate(to: 1, panelValue: 0)
        for _ in 0..<8 {
            opening.tick(0.01)
            sample.tick(0.01, panel: opening)
            precondition(sample.lift == opening.value)
        }
        precondition(!sample.atSource && sample.chevron == 0)
        opening.tick(0.08)
        sample.tick(0.08, panel: opening)
        precondition(sample.chevron > 0 && sample.chevron < 1)
        sample.flight = Motion(value: 1, target: 1)
        sample.animate(to: 0, panelValue: 1)
        sample.tick(0.06, panel: opening)
        precondition((0.45...0.6).contains(sample.chevron) && sample.lift > 0.8)
        sample.tick(0.09, panel: opening)
        precondition(!sample.atSource && sample.chevron == 0)
        sample.tick(0.25, panel: opening)
        precondition(!sample.atSource && sample.lift < 0.008)
        sample.tick(0.2, panel: opening)
        precondition(sample.atSource)

        // 2. Present panel and verify selection highlight + menu bar hit-testing.
        present()
        precondition(buttonFrame == -1 && scene.glyph.atSource)
        await waitForRest()
        precondition(panel.isVisible && motion.value == 1)
        if scene.settings.menuBarPillStyle != .glass && NSScreen.screensHaveSeparateSpaces && NSScreen.screens.count > 1 {
            precondition(item.button?.image === icon, "Inactive menu bars must retain the artwork")
        }
        precondition(presentation.cardFrame.height == scene.compact)
        precondition(buttonFrame == 24 && chevrons.allSatisfy { $0.size == icon.size })
        precondition(pillIsVisible && pillOpacity == 1)
        if usesCustomPillOverlay { precondition(!highlight.isVisible) }
        precondition(highlight.frame == item.button?.window?.frame)
        for column in -2...2 {
            for row in -1...1 {
                let point = CGPoint(
                    x: anchor.midX + CGFloat(column) * anchor.width,
                    y: anchor.midY + CGFloat(row) * anchor.height / 3
                )
                precondition(
                    NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0) != panel.windowNumber,
                    "The panel intercepted a menu bar click"
                )
            }
        }

        // 3. Verify Portal shared-element cover landing & interactive cross-window flight.
        let compact = panel.frame
        await checkGlyph()

        // 4. Toggle dismiss & reopen, verify highlight opacity tracks pull progress.
        togglePanel()
        await waitForRest()
        precondition(!panel.isVisible && !pillIsVisible && !highlight.isVisible)
        precondition(scene.glyph.atSource && buttonFrame == -1)

        togglePanel()
        await waitForRest()
        precondition(panel.isVisible && pillIsVisible)
        for (i, delta) in [-90.0, 45, -90, 135].enumerated() {
            pull(delta, time: 0.1 * Double(i + 1))
            precondition(abs(pillOpacity - scene.reveal) < 0.001)
        }
        release()
        await waitForRest()
        precondition(pillIsVisible && pillOpacity == 1)

        // 5. Verify anchored pull-to-expand, reversal, and outside-click dismissal.
        pull(110, time: 1)
        precondition(panel.frame.maxY == compact.maxY && panel.frame.height > compact.height)
        precondition(pillOpacity == 1)
        pull(400, time: 1.1)
        release()
        await waitForRest()
        precondition(motion.value == 2 && scene.expansion == 1 && scene.glyph.lift == 1)
        pull(-scene.travel, time: 2)
        release()
        await waitForRest()
        precondition(panel.frame.size == compact.size)

        // Interrupted dismissal reversal.
        pull(-130, time: 3)
        release()
        try? await Task.sleep(for: .milliseconds(80))
        present()
        await waitForRest()
        precondition(panel.isVisible && motion.value == 1, "reversal: \(motion) visible \(panel.isVisible)")

        // 6. Verify player scrubbing, expansion, and outside dismissal.
        let player = scene.player
        player.configureCheckTrack(duration: 120)
        player.playing = true
        player.scrubbing = true
        player.seek(to: 60)
        player.tick(player.lastTick.addingTimeInterval(2))
        precondition(player.elapsed == 60)
        player.scrubbing = false
        player.tick(player.lastTick.addingTimeInterval(15))
        precondition(abs(player.elapsed - 75) < 0.01)

        scene.expand()
        await waitForRest()
        precondition(scene.expansion == 1 && scene.glyph.lift == 1 && scene.glyphNamespace != nil)

        let outside = NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: CGPoint(x: 2, y: 2),
            modifierFlags: [],
            timestamp: 4,
            windowNumber: panel.windowNumber,
            context: nil,
            eventNumber: 1,
            clickCount: 1,
            pressure: 1
        )!
        precondition(handle(outside))
        await waitForRest()
        precondition(!panel.isVisible && !pillIsVisible && !highlight.isVisible && buttonFrame == -1 && !icon.isTemplate)

        print("Passed interactive selection, Portal shared-element cover flight, Now Playing queue/scrubbing, expansion, reversal, and dismissal checks")
        NSApp.terminate(nil)
    }
}
