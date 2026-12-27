import AppKit
import SwiftUI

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
                LyricLine(id: 0, time: nil, text: "A little farther down the shore"),
                LyricLine(id: 1, time: nil, text: "We let the daylight run"),
                LyricLine(id: 2, time: nil, text: "You traced a path along the sand"),
                LyricLine(id: 3, time: nil, text: "A road back to the sun"),
            ]
        ),
        Song(
            id: "demo:1",
            title: "Blue Hour",
            artist: "North Station",
            duration: 195,
            lines: [
                LyricLine(id: 0, time: nil, text: "The last train rolls beneath us"),
                LyricLine(id: 1, time: nil, text: "The sky turns cobalt blue"),
                LyricLine(id: 2, time: nil, text: "A thousand little windows"),
                LyricLine(id: 3, time: nil, text: "And one I know is you"),
            ]
        ),
        Song(
            id: "demo:2",
            title: "High Meadow",
            artist: "Field Notes",
            duration: 246,
            lines: [
                LyricLine(id: 0, time: nil, text: "Across the hill the grasses bend"),
                LyricLine(id: 1, time: nil, text: "A silver ripple in the green"),
                LyricLine(id: 2, time: nil, text: "We stay until the swallows turn"),
                LyricLine(id: 3, time: nil, text: "And lose the path between"),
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

    func activeLyricIndex() -> Int? {
        let lines = song.lines
        guard !lines.isEmpty else { return nil }
        if lines.first?.time != nil {
            let t = elapsed + 0.25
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
        return min(lines.count - 1, max(0, Int(elapsed / max(1, duration) * Double(lines.count))))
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
        }
        artworkByTrackID[trackID] = image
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
