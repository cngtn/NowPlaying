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
    private(set) var activeSessions: [MediaSessionSummary] = []
    private(set) var browserJSNeeded: String?
    private(set) var automationDenied = false

    var isLiveActive: Bool { liveEnabled && source != .none }
    var hasLivePlaylistQueue: Bool { !liveQueue.isEmpty }

    private(set) var forward = true
    private(set) var previousStep = 0
    private(set) var nextStep = 0
    var elapsed = 0.0
    var playing = false
    var lyrics = false
    var scrubbing = false
    var lastTick = Date()

    // Live track fields
    private(set) var liveTrackID = ""
    private(set) var liveSong = Song(
        id: "idle",
        title: "Not Playing",
        artist: "Play Music, Spotify, or YouTube",
        duration: 1,
        lines: []
    )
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

    var song: Song {
        if isLiveActive { return liveSong }
        if automationDenied {
            return Song(
                id: "automation-needed",
                title: "Automation Needed",
                artist: "Allow NowPlaying in System Settings → Automation",
                duration: 1,
                lines: []
            )
        }
        return liveSong
    }

    var duration: Double {
        max(1, liveDuration)
    }

    var isCurrentFavorited: Bool {
        isLiveActive ? liveFavorited : false
    }

    var displayedArtwork: NSImage? {
        isLiveActive ? currentArtwork : nil
    }

    var currentPalette: ArtworkPalette {
        if isLiveActive, let cached = paletteByTrackID[liveTrackID] {
            return cached
        }
        return .fallback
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

    func configureCheckTrack(duration: Double) {
        liveDuration = max(1, duration)
        elapsed = 0
        lastTick = Date()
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
        bridge.onEnrichmentReady = { [weak self] in
            Task { @MainActor in self?.refreshLiveNow() }
        }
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
        guard liveEnabled else { return }
        guard !pollInFlight else { return }
        pollInFlight = true
        lastPoll = Date()
        let config = mediaConfigProvider()
        Task { [weak self] in
            guard let self else { return }
            let snapshot = await bridge.fetchSnapshot(config: config)
            pollInFlight = false
            automationDenied = bridge.automationDenied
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
        guard let snapshot else {
            availableSources = []
            activeSessions = []
            browserJSNeeded = nil
            if source != .none {
                source = .none
                playing = false
                liveSong = Song(
                    id: "idle",
                    title: "Not Playing",
                    artist: "Play Music, Spotify, or YouTube",
                    duration: 1,
                    lines: []
                )
                liveDuration = 1
                elapsed = 0
                currentArtwork = nil
                artworkRevision += 1
            }
            return
        }

        availableSources = snapshot.availableSources
        activeSessions = snapshot.sessions
        browserJSNeeded = snapshot.browserJSNeeded

        let decodedArtwork = snapshot.artworkData.flatMap { NSImage(data: $0) }
        if let decodedArtwork {
            cacheArtwork(decodedArtwork, for: snapshot.trackID)
        }

        let trackChanged = snapshot.trackID != liveTrackID || source != snapshot.source
        if trackChanged {
            previousArtwork = currentArtwork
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
        if liveEnabled {
            refreshLiveNow()
        }
    }

    func selectSource(_ target: MediaSource, directionForward: Bool? = nil) {
        guard target != source else { return }
        if let directionForward {
            pendingDirection = directionForward
        } else if let curIdx = activeSessions.firstIndex(where: { $0.source == source }),
                  let nextIdx = activeSessions.firstIndex(where: { $0.source == target }) {
            pendingDirection = nextIdx > curIdx
        } else {
            pendingDirection = true
        }
        // Optimistically update metadata immediately from cached session summary for zero-latency feel.
        if let summary = activeSessions.first(where: { $0.source == target }) {
            previousArtwork = currentArtwork
            forward = pendingDirection ?? true
            source = summary.source
            liveTrackID = summary.trackID
            liveSong = Song(
                id: summary.trackID,
                title: summary.title,
                artist: summary.artist,
                duration: max(1, Int(liveDuration.rounded())),
                lines: []
            )
            currentArtwork = artworkByTrackID[summary.trackID]
            playing = summary.isPlaying
            flipToken += 1
            artworkRevision += 1
        }
        refreshLiveNow()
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
        lastCommandAt = Date()
        pendingDirection = false
        let activeSource = source
        Task { [weak self] in
            guard let self else { return }
            await bridge.send(.previousTrack(activeSource))
            try? await Task.sleep(for: .milliseconds(160))
            refreshLiveNow()
        }
    }

    func nextTrack() {
        nextStep += 1
        lastCommandAt = Date()
        pendingDirection = true
        let activeSource = source
        Task { [weak self] in
            guard let self else { return }
            await bridge.send(.nextTrack(activeSource))
            try? await Task.sleep(for: .milliseconds(160))
            refreshLiveNow()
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
        lastCommandAt = Date()
        let activeSource = source
        Task { [weak self] in
            guard let self else { return }
            await bridge.send(.playPause(activeSource))
            try? await Task.sleep(for: .milliseconds(200))
            refreshLiveNow()
        }
    }

    func toggleFavorite() -> Bool {
        guard isLiveActive else { return false }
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
    }

    func tick(_ now: Date) {
        if liveEnabled {
            let interval: TimeInterval = isLiveActive ? 1.5 : 2.0
            if now.timeIntervalSince(lastPoll) >= interval {
                refreshLiveNow()
            }
        }

        guard playing, !scrubbing else { return }
        elapsed += max(0, now.timeIntervalSince(lastTick))
        lastTick = now

        if elapsed >= duration {
            elapsed = duration
            if liveEnabled { refreshLiveNow() }
        }
    }
}

struct Cover: View {
    let size: Double
    var artwork: NSImage? = nil
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if let artwork {
                Image(nsImage: artwork)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
            } else {
                ZStack {
                    LinearGradient(
                        colors: scheme == .dark
                            ? [Color.white.opacity(0.14), Color.white.opacity(0.05)]
                            : [Color.black.opacity(0.09), Color.black.opacity(0.04)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    Image(systemName: "music.note")
                        .font(.system(size: max(10, size * 0.42), weight: .semibold))
                        .foregroundStyle(scheme == .dark ? Color.white.opacity(0.55) : Color.black.opacity(0.50))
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
        let currentArt = player.displayedArtwork
        let previousArt = player.displayedPreviousArtwork
        let shouldFlip = animate && !reduceMotion
        let direction = player.forward ? -1.0 : 1.0
        Cover(size: size, artwork: currentArt)
            .keyframeAnimator(initialValue: 180.0, trigger: player.flipToken) { cover, angle in
                if shouldFlip && angle != 180 {
                    let incoming = angle >= 90
                    let rotation = incoming ? angle - 180 : angle
                    Cover(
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
