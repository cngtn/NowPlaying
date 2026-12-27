import AppKit
import SwiftUI

struct ArtworkPalette: Equatable, Sendable {
    let primary: Color
    let secondary: Color
    let accent: Color

    static let fallback = ArtworkPalette(
        primary: Color(red: 0.45, green: 0.32, blue: 0.78),
        secondary: Color(red: 0.18, green: 0.44, blue: 0.76),
        accent: Color(red: 0.88, green: 0.46, blue: 0.52)
    )

    static func demo(for index: Int) -> ArtworkPalette {
        switch ((index % 3) + 3) % 3 {
        case 0: // Amber Coast
            return ArtworkPalette(
                primary: Color(red: 0.91, green: 0.42, blue: 0.25),
                secondary: Color(red: 0.62, green: 0.20, blue: 0.30),
                accent: Color(red: 1.00, green: 0.68, blue: 0.41)
            )
        case 1: // Blue Hour
            return ArtworkPalette(
                primary: Color(red: 0.39, green: 0.42, blue: 0.87),
                secondary: Color(red: 0.20, green: 0.23, blue: 0.70),
                accent: Color(red: 0.57, green: 0.53, blue: 0.96)
            )
        default: // High Meadow
            return ArtworkPalette(
                primary: Color(red: 0.31, green: 0.56, blue: 0.33),
                secondary: Color(red: 0.07, green: 0.38, blue: 0.33),
                accent: Color(red: 0.65, green: 0.78, blue: 0.32)
            )
        }
    }

    static func extract(from image: NSImage) -> ArtworkPalette {
        let side = 12
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: side,
            pixelsHigh: side,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: side * 4,
            bitsPerPixel: 32
        ) else {
            return .fallback
        }

        NSGraphicsContext.saveGraphicsState()
        if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = ctx
            ctx.imageInterpolation = .low
            image.draw(
                in: NSRect(x: 0, y: 0, width: side, height: side),
                from: .zero,
                operation: .copy,
                fraction: 1
            )
        }
        NSGraphicsContext.restoreGraphicsState()

        struct Sample {
            let r: Double
            let g: Double
            let b: Double
            let sat: Double
            let lum: Double
            let score: Double
        }

        var samples: [Sample] = []
        samples.reserveCapacity(side * side)

        for y in 0..<side {
            for x in 0..<side {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                let r = Double(c.redComponent)
                let g = Double(c.greenComponent)
                let b = Double(c.blueComponent)
                let maxV = max(r, g, b)
                let minV = min(r, g, b)
                let sat = maxV > 0.001 ? (maxV - minV) / maxV : 0
                let lum = 0.299 * r + 0.587 * g + 0.114 * b
                guard lum > 0.10 && lum < 0.92 else { continue }
                // Prefer vivid mid-bright tones that glow gracefully on dark Liquid Glass
                let score = (sat * 1.45) + (1.0 - abs(lum - 0.52)) * 0.55
                samples.append(Sample(r: r, g: g, b: b, sat: sat, lum: lum, score: score))
            }
        }

        guard !samples.isEmpty else { return .fallback }
        samples.sort { $0.score > $1.score }

        func boost(_ s: Sample) -> Color {
            let avg = (s.r + s.g + s.b) / 3.0
            let satGain = s.sat < 0.25 ? 1.15 : 1.28
            let r = min(1, max(0.08, avg + (s.r - avg) * satGain))
            let g = min(1, max(0.08, avg + (s.g - avg) * satGain))
            let b = min(1, max(0.08, avg + (s.b - avg) * satGain))
            return Color(red: r, green: g, blue: b)
        }

        let first = samples[0]
        let second = samples.first { s in
            let dist = abs(s.r - first.r) + abs(s.g - first.g) + abs(s.b - first.b)
            return dist > 0.42
        } ?? samples[min(samples.count - 1, samples.count / 3)]

        let third = samples.first { s in
            let d1 = abs(s.r - first.r) + abs(s.g - first.g) + abs(s.b - first.b)
            let d2 = abs(s.r - second.r) + abs(s.g - second.g) + abs(s.b - second.b)
            return d1 > 0.35 && d2 > 0.35
        } ?? samples[min(samples.count - 1, (samples.count * 2) / 3)]

        return ArtworkPalette(
            primary: boost(first),
            secondary: boost(second),
            accent: boost(third)
        )
    }
}

@MainActor @Observable final class Player {
    struct Song {
        let id: String
        let title: String
        let artist: String
        let duration: Int
        let lines: [LyricLine]
    }

    let demoSongs = [
        Song(
            id: "demo:0",
            title: "Amber Coast",
            artist: "Evening Swim",
            duration: 218,
            lines: [
                LyricLine(id: 0, time: 3.5, text: "A little farther down the shore", endTime: 7.4),
                LyricLine(id: 1, time: 7.5, text: "We let the golden daylight run", endTime: 11.4),
                LyricLine(id: 2, time: 11.5, text: "You traced a path along the sand", endTime: 15.6),
                LyricLine(id: 3, time: 15.8, text: "A quiet road back to the sun", endTime: 20.0),
                LyricLine(id: 4, time: 26.5, text: "Salt air rising off the tide", endTime: 30.8),
                LyricLine(id: 5, time: 31.0, text: "Warm reflections on the glass", endTime: 35.4),
                LyricLine(id: 6, time: 35.6, text: "Every wave pulls back the noise", endTime: 40.0),
                LyricLine(id: 7, time: 40.2, text: "Holding moments while they last", endTime: 45.2),
                LyricLine(id: 8, time: 45.5, text: "Stay until the harbor glows", endTime: 50.4),
                LyricLine(id: 9, time: 50.6, text: "Amber fading into night", endTime: 56.0),
            ]
        ),
        Song(
            id: "demo:1",
            title: "Blue Hour",
            artist: "North Station",
            duration: 195,
            lines: [
                LyricLine(id: 0, time: 3.2, text: "The last train rolls beneath the bridge", endTime: 7.4),
                LyricLine(id: 1, time: 7.6, text: "The evening sky turns cobalt blue", endTime: 11.8),
                LyricLine(id: 2, time: 12.0, text: "A thousand softly glowing panes", endTime: 16.4),
                LyricLine(id: 3, time: 16.6, text: "And one I know belongs to you", endTime: 21.2),
                LyricLine(id: 4, time: 27.5, text: "Footsteps echo down the platform", endTime: 31.8),
                LyricLine(id: 5, time: 32.0, text: "Silver rain on quiet rails", endTime: 36.2),
                LyricLine(id: 6, time: 36.5, text: "Every signal fades to violet", endTime: 41.0),
                LyricLine(id: 7, time: 41.2, text: "As the twilight gently sails", endTime: 46.5),
            ]
        ),
        Song(
            id: "demo:2",
            title: "High Meadow",
            artist: "Field Notes",
            duration: 246,
            lines: [
                LyricLine(id: 0, time: 3.4, text: "Across the hill the grasses bend", endTime: 7.8),
                LyricLine(id: 1, time: 8.0, text: "A silver ripple in the green", endTime: 12.2),
                LyricLine(id: 2, time: 12.4, text: "We stay until the swallows turn", endTime: 16.8),
                LyricLine(id: 3, time: 17.0, text: "And lose the quiet path between", endTime: 21.8),
                LyricLine(id: 4, time: 28.0, text: "Shadows stretch along the ridge", endTime: 32.5),
                LyricLine(id: 5, time: 32.8, text: "Wind is humming through the pines", endTime: 37.2),
                LyricLine(id: 6, time: 37.5, text: "Nothing left to hurry toward", endTime: 42.0),
                LyricLine(id: 7, time: 42.2, text: "Only open sky and time", endTime: 47.5),
            ]
        ),
    ]

    // Live vs demo state
    private let bridge = MediaBridge()
    @ObservationIgnored var mediaConfigProvider: () -> MediaBridgeConfig = {
        MediaBridgeConfig(
            syncMusic: true,
            syncSpotify: true,
            syncBrowsers: true,
            syncOtherPlayers: true,
            fetchCatalogArtwork: true,
            fetchOnlineLyrics: true,
            preferredSource: nil
        )
    }
    private(set) var liveEnabled = false
    private(set) var source: MediaSource = .none
    private(set) var availableSources: [MediaSource] = []
    private(set) var browserJSNeeded: String?
    var forceDemoMode = false {
        didSet {
            if !forceDemoMode && liveEnabled {
                refreshLiveNow()
            } else if forceDemoMode {
                artworkRevision += 1
            }
        }
    }

    var isLiveActive: Bool { liveEnabled && !forceDemoMode && source != .none }
    var hasLivePlaylistQueue: Bool { !liveQueue.isEmpty }

    // Demo playback fields (kept compatible with Portal --check verification)
    private(set) var previousIndex = 0
    private(set) var forward = true
    private(set) var index = 0
    private(set) var previousStep = 0
    private(set) var nextStep = 0
    var elapsed = 2.0
    var playing = false
    var lyrics = false
    var favorites: Set<Int> = []
    var scrubbing = false
    var lastTick = Date()
    private var started = false

    // Live track fields
    private(set) var liveTrackID = ""
    private(set) var liveSong = Song(id: "idle", title: "Not Playing", artist: "Play Music or Spotify", duration: 1, lines: [])
    private(set) var liveDuration = 1.0
    private(set) var liveFavorited = false
    private(set) var liveQueue: [LiveQueueEntry] = []
    private(set) var recentHistory: [LiveQueueEntry] = []
    private(set) var artworkByTrackID: [String: NSImage] = [:]
    private(set) var paletteByTrackID: [String: ArtworkPalette] = [:]
    private(set) var currentArtwork: NSImage?
    private(set) var previousArtwork: NSImage?
    private(set) var flipToken = 0
    private(set) var artworkRevision = 0

    private var pollInFlight = false
    private var lastPoll = Date.distantPast
    private var lastCommandAt = Date.distantPast
    private var pendingDirection: Bool?
    private var notificationObservers: [NSObjectProtocol] = []

    var songs: [Song] { demoSongs }

    var song: Song {
        isLiveActive ? liveSong : demoSongs[index]
    }

    var duration: Double {
        isLiveActive ? max(1, liveDuration) : Double(demoSongs[index].duration)
    }

    var isCurrentFavorited: Bool {
        isLiveActive ? liveFavorited : favorites.contains(index)
    }

    var displayedArtwork: NSImage? {
        isLiveActive ? currentArtwork : nil
    }

    var currentPalette: ArtworkPalette {
        if isLiveActive {
            if let cached = paletteByTrackID[liveTrackID] {
                return cached
            }
            return .fallback
        }
        return .demo(for: index)
    }

    var displayedPreviousArtwork: NSImage? {
        isLiveActive ? previousArtwork : nil
    }

    var displayedQueue: [LiveQueueEntry] {
        if !liveQueue.isEmpty { return liveQueue }
        return recentHistory
    }

    func artwork(for trackID: String) -> NSImage? {
        artworkByTrackID[trackID]
    }

    var hasSyncedLyrics: Bool {
        song.lines.first?.time != nil
    }

    func livePlaybackTime(at date: Date) -> Double {
        guard playing, !scrubbing else { return elapsed }
        let dt = max(0, min(1.5, date.timeIntervalSince(lastTick)))
        return min(duration, elapsed + dt)
    }

    func activeLyricIndex(at time: Double) -> Int? {
        let lines = song.lines
        guard !lines.isEmpty else { return nil }
        if let firstTime = lines.first?.time {
            // Slight 0.14s visual anticipation so the spring cascade lands right on the downbeat.
            let t = time + 0.14
            if firstTime >= 2.2 && t < firstTime {
                return nil
            }
            var active: Int?
            for (idx, line) in lines.enumerated() {
                if let lineTime = line.time, lineTime <= t {
                    active = idx
                } else if line.time != nil {
                    break
                }
            }
            return active ?? 0
        }
        return nil
    }

    func activeLyricIndex() -> Int? {
        activeLyricIndex(at: elapsed)
    }

    // MARK: - Live system media sync

    func startLiveSync() {
        guard !liveEnabled else { return }
        liveEnabled = true
        let dnc = DistributedNotificationCenter.default()
        for name in [
            Notification.Name("com.apple.Music.playerInfo"),
            Notification.Name("com.spotify.client.PlaybackStateChanged"),
            Notification.Name("com.apple.iTunes.playerInfo"),
        ] {
            let obs = dnc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refreshLiveNow() }
            }
            notificationObservers.append(obs)
        }
        refreshLiveNow()
    }

    func refreshLiveNow() {
        guard liveEnabled, !forceDemoMode else { return }
        guard !pollInFlight else { return }
        pollInFlight = true
        lastPoll = Date()
        let config = mediaConfigProvider()
        Task { [weak self] in
            guard let self else { return }
            let snapshot = await bridge.fetchSnapshot(config: config)
            pollInFlight = false
            apply(snapshot)
        }
    }

    func clearMediaCache() {
        artworkByTrackID.removeAll()
        paletteByTrackID.removeAll()
        currentArtwork = nil
        previousArtwork = nil
        artworkRevision += 1
        Task { [weak self] in
            guard let self else { return }
            await bridge.clearCache()
            refreshLiveNow()
        }
    }

    private func cacheArtwork(_ image: NSImage, for trackID: String) {
        if artworkByTrackID.count >= 50, let oldest = artworkByTrackID.keys.first {
            artworkByTrackID.removeValue(forKey: oldest)
            paletteByTrackID.removeValue(forKey: oldest)
        }
        artworkByTrackID[trackID] = image
        if paletteByTrackID[trackID] == nil {
            paletteByTrackID[trackID] = ArtworkPalette.extract(from: image)
        }
    }

    private func apply(_ snapshot: MediaSnapshot?) {
        guard !forceDemoMode else { return }
        guard let snapshot else {
            availableSources = []
            browserJSNeeded = nil
            if source != .none {
                source = .none
                playing = false
                artworkRevision += 1
            }
            return
        }

        availableSources = snapshot.availableSources
        browserJSNeeded = snapshot.browserJSNeeded

        let decodedArtwork = snapshot.artworkData.flatMap { NSImage(data: $0) }
        if let decodedArtwork {
            cacheArtwork(decodedArtwork, for: snapshot.trackID)
        }

        let trackChanged = snapshot.trackID != liveTrackID || source != snapshot.source
        if trackChanged {
            previousArtwork = currentArtwork
            previousIndex = index
            forward = pendingDirection ?? true
            pendingDirection = nil
            liveTrackID = snapshot.trackID
            currentArtwork = decodedArtwork ?? artworkByTrackID[snapshot.trackID]
            flipToken += 1
            artworkRevision += 1

            let entry = LiveQueueEntry(
                id: snapshot.trackID,
                title: snapshot.title,
                artist: snapshot.artist,
                duration: Int(snapshot.duration.rounded()),
                playlistIndex: nil
            )
            recentHistory.removeAll { $0.id == entry.id }
            recentHistory.insert(entry, at: 0)
            if recentHistory.count > 12 { recentHistory.removeLast(recentHistory.count - 12) }
        } else if currentArtwork == nil, let decodedArtwork {
            currentArtwork = decodedArtwork
            artworkRevision += 1
        }

        source = snapshot.source
        liveSong = Song(
            id: snapshot.trackID,
            title: snapshot.title,
            artist: snapshot.artist.isEmpty ? snapshot.album : snapshot.artist,
            duration: max(1, Int(snapshot.duration.rounded())),
            lines: snapshot.lyrics
        )
        liveDuration = max(1, snapshot.duration)
        liveQueue = snapshot.queue

        // Don't overwrite optimistic local toggle right after a user tap.
        // For browser Tier-B tabs (JS disabled), keep the user's local play/pause toggle
        // until the track changes instead of resetting it to playing every poll.
        let sinceCommand = Date().timeIntervalSince(lastCommandAt)
        if sinceCommand > 0.65 {
            if snapshot.isPlayingKnown {
                playing = snapshot.isPlaying
            } else if trackChanged {
                playing = true
            }
            liveFavorited = snapshot.isFavorited
        }
        if !scrubbing && sinceCommand > 0.65 && (snapshot.isPlayingKnown || trackChanged) {
            let drift = Date().timeIntervalSince(snapshot.capturedAt)
            let compensated = snapshot.isPlaying ? snapshot.elapsed + max(0, drift) : snapshot.elapsed
            elapsed = min(liveDuration, max(0, compensated))
            lastTick = Date()
        }
    }

    // MARK: - Playback actions

    func startPreview() {
        if isLiveActive {
            refreshLiveNow()
            return
        }
        guard !started else { return }
        started = true
        toggle()
    }

    func select(_ next: Int) {
        previousIndex = index
        forward = next > index
        index = (next + demoSongs.count) % demoSongs.count
        elapsed = 0
        lastTick = Date()
        flipToken += 1
        artworkRevision += 1
    }

    func selectLiveQueueEntry(_ entry: LiveQueueEntry) {
        guard isLiveActive, let playlistIndex = entry.playlistIndex else { return }
        lastCommandAt = Date()
        pendingDirection = true
        let activeSource = source
        Task { [weak self] in
            guard let self else { return }
            await bridge.send(.playPlaylistIndex(activeSource, playlistIndex))
            try? await Task.sleep(for: .milliseconds(160))
            refreshLiveNow()
        }
    }

    func previousTrack() {
        previousStep += 1
        if isLiveActive {
            lastCommandAt = Date()
            pendingDirection = false
            let activeSource = source
            Task { [weak self] in
                guard let self else { return }
                await bridge.send(.previousTrack(activeSource))
                try? await Task.sleep(for: .milliseconds(160))
                refreshLiveNow()
            }
        } else {
            select(index - 1)
        }
    }

    func nextTrack() {
        nextStep += 1
        if isLiveActive {
            lastCommandAt = Date()
            pendingDirection = true
            let activeSource = source
            Task { [weak self] in
                guard let self else { return }
                await bridge.send(.nextTrack(activeSource))
                try? await Task.sleep(for: .milliseconds(160))
                refreshLiveNow()
            }
        } else {
            select(index + 1)
        }
    }

    func seek(to seconds: Double) {
        elapsed = min(duration, max(0, seconds))
        lastTick = Date()
    }

    func commitSeek() {
        guard isLiveActive else { return }
        lastCommandAt = Date()
        let activeSource = source
        let target = elapsed
        Task { [weak self] in
            guard let self else { return }
            await bridge.send(.seek(activeSource, target))
            try? await Task.sleep(for: .milliseconds(150))
            refreshLiveNow()
        }
    }

    func toggle() {
        lastTick = Date()
        playing.toggle()
        if isLiveActive {
            lastCommandAt = Date()
            let activeSource = source
            Task { [weak self] in
                guard let self else { return }
                await bridge.send(.playPause(activeSource))
                try? await Task.sleep(for: .milliseconds(200))
                refreshLiveNow()
            }
        }
    }

    func toggleFavorite() -> Bool {
        if isLiveActive {
            liveFavorited.toggle()
            lastCommandAt = Date()
            let newValue = liveFavorited
            let activeSource = source
            Task { [weak self] in
                guard let self else { return }
                await bridge.send(.setFavorite(activeSource, newValue))
                try? await Task.sleep(for: .milliseconds(200))
                refreshLiveNow()
            }
            return newValue
        } else {
            if favorites.contains(index) {
                favorites.remove(index)
                return false
            } else {
                favorites.insert(index)
                return true
            }
        }
    }

    func tick(_ now: Date) {
        if liveEnabled && !forceDemoMode {
            let interval: TimeInterval = isLiveActive ? 1.5 : 2.5
            if now.timeIntervalSince(lastPoll) >= interval {
                refreshLiveNow()
            }
        }

        guard playing, !scrubbing else { return }
        elapsed += max(0, now.timeIntervalSince(lastTick))
        lastTick = now

        if isLiveActive {
            if elapsed >= duration {
                elapsed = duration
                refreshLiveNow()
            }
        } else {
            let cycle = demoSongs.reduce(0) { $0 + $1.duration }
            elapsed.formTruncatingRemainder(dividingBy: Double(cycle))
            while elapsed >= duration {
                elapsed -= duration
                previousIndex = index
                forward = true
                index = (index + 1) % demoSongs.count
                flipToken += 1
                artworkRevision += 1
            }
        }
    }
}

struct Cover: View {
    let index: Int
    let size: Double
    var artwork: NSImage? = nil

    var body: some View {
        Group {
            if let artwork {
                Image(nsImage: artwork)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
            } else {
                Canvas { context, bounds in
                    let colors: [[UInt32]] = [
                        [0x9E344C, 0xFFAD69, 0xFFEDAE, 0xE96C41, 0xB43835, 0x63233A, 0x261B38],
                        [0x201747, 0x9188F5, 0xC2EEFF, 0x636CDD, 0x333BB2, 0x171664, 0x0E1032],
                        [0x03635D, 0xC8E997, 0xFFF5B8, 0xA6C851, 0x509053, 0x136055, 0x103A3D],
                    ]
                    let safeIndex = ((index % colors.count) + colors.count) % colors.count
                    let palette = colors[safeIndex].map {
                        Color(
                            red: Double($0 >> 16) / 255,
                            green: Double(($0 >> 8) & 255) / 255,
                            blue: Double($0 & 255) / 255
                        )
                    }
                    context.scaleBy(x: bounds.width / 100, y: bounds.height / 100)
                    context.fill(
                        Path(CGRect(x: 0, y: 0, width: 100, height: 100)),
                        with: .linearGradient(
                            Gradient(colors: Array(palette.prefix(2))),
                            startPoint: .zero,
                            endPoint: CGPoint(x: 0, y: 56)
                        )
                    )
                    let sun = CGRect(x: [49, 20, 40][safeIndex], y: 14, width: 34, height: 34)
                    context.fill(Path(ellipseIn: sun), with: .color(palette[2]))
                    for layer in 0..<4 {
                        var path = Path()
                        path.move(to: CGPoint(x: 0, y: 100))
                        for x in 0...100 {
                            let phase = Double(x) / 21 + Double(layer * 2 + safeIndex)
                            let y = 49 + Double(layer * 11) + 11 * sin(phase) + 3 * cos(phase * 2.5)
                            path.addLine(to: CGPoint(x: Double(x), y: y))
                        }
                        path.addLine(to: CGPoint(x: 100, y: 100))
                        path.closeSubpath()
                        context.fill(path, with: .color(palette[3 + layer]))
                    }
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.145))
    }
}

struct TrackCover: View {
    let player: Player
    let size: CGFloat
    var animate = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let current = player.index
        let currentArt = player.displayedArtwork
        let previousArt = player.displayedPreviousArtwork
        let shouldFlip = animate && !reduceMotion
        let previous = player.previousIndex
        let direction = player.forward ? -1.0 : 1.0
        Cover(index: current, size: size, artwork: currentArt)
            .keyframeAnimator(initialValue: 180.0, trigger: player.flipToken) { cover, angle in
                if shouldFlip && angle != 180 {
                    let incoming = angle >= 90
                    let rotation = incoming ? angle - 180 : angle
                    Cover(
                        index: incoming ? current : previous,
                        size: size,
                        artwork: incoming ? currentArt : previousArt
                    )
                    .blur(radius: incoming ? max(0, 1 - (angle - 90) / 67) * size * 0.21 : 0)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.145))
                    .rotation3DEffect(.degrees(direction * rotation), axis: (0, 1, 0), perspective: 0.1)
                } else {
                    cover
                }
            } keyframes: { _ in
                MoveKeyframe(0)
                LinearKeyframe(0, duration: 0.015)
                CubicKeyframe(90, duration: 0.18, startVelocity: 0, endVelocity: 785)
                CubicKeyframe(180, duration: 0.20, startVelocity: 785, endVelocity: 175)
                CubicKeyframe(186, duration: 0.075, endVelocity: 0)
                CubicKeyframe(180, duration: 0.14, endVelocity: 0)
            }
    }
}

func clockText(_ seconds: Int) -> String {
    let clamped = max(0, seconds)
    return String(format: "%d:%02d", clamped / 60, clamped % 60)
}
