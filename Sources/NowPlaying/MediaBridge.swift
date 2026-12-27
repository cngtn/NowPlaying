import AppKit
import ApplicationServices
import Foundation
import IOKit
import IOKit.hidsystem

enum MediaSource: String, Sendable, Equatable, Hashable, CaseIterable {
    case music = "Music"
    case spotify = "Spotify"
    case tv = "TV"
    case vlc = "VLC"
    case quickTime = "QuickTime"
    case safari = "Safari"
    case chrome = "Chrome"
    case chromeCanary = "Chrome Canary"
    case edge = "Edge"
    case brave = "Brave"
    case arc = "Arc"
    case vivaldi = "Vivaldi"
    case opera = "Opera"
    case none = "None"

    var isBrowser: Bool {
        switch self {
        case .safari, .chrome, .chromeCanary, .edge, .brave, .arc, .vivaldi, .opera: true
        default: false
        }
    }

    var symbolName: String {
        switch self {
        case .music: "music.note"
        case .spotify: "waveform.circle"
        case .tv: "tv"
        case .vlc, .quickTime: "play.rectangle"
        case .safari, .chrome, .chromeCanary, .edge, .brave, .arc, .vivaldi, .opera: "globe"
        case .none: "speaker.slash"
        }
    }

    var shortName: String {
        switch self {
        case .chromeCanary: "Canary"
        default: rawValue
        }
    }
}

struct MediaSessionSummary: Identifiable, Sendable, Equatable {
    var id: MediaSource { source }
    let source: MediaSource
    let trackID: String
    let title: String
    let artist: String
    let isPlaying: Bool
}

struct LyricWord: Identifiable, Sendable, Equatable {
    let id: Int
    let time: Double
    let text: String
}

struct LyricLine: Identifiable, Sendable, Equatable {
    let id: Int
    let time: Double?
    let endTime: Double?
    let text: String
    let words: [LyricWord]
    let isInstrumental: Bool

    init(
        id: Int,
        time: Double?,
        text: String,
        endTime: Double? = nil,
        words: [LyricWord] = [],
        isInstrumental: Bool = false
    ) {
        self.id = id
        self.time = time
        self.endTime = endTime
        self.text = text
        self.words = words
        self.isInstrumental = isInstrumental
    }
}

struct LiveQueueEntry: Identifiable, Sendable, Equatable {
    let id: String
    let title: String
    let artist: String
    let duration: Int
    let playlistIndex: Int?
}

struct MediaSnapshot: Sendable {
    let source: MediaSource
    let trackID: String
    let title: String
    let artist: String
    let album: String
    let duration: Double
    let elapsed: Double
    let isPlaying: Bool
    let isPlayingKnown: Bool
    let isFavorited: Bool
    let lyrics: [LyricLine]
    let artworkData: Data?
    let queue: [LiveQueueEntry]
    let availableSources: [MediaSource]
    let sessions: [MediaSessionSummary]
    let browserJSNeeded: String?
    let capturedAt: Date

    init(
        source: MediaSource,
        trackID: String,
        title: String,
        artist: String,
        album: String,
        duration: Double,
        elapsed: Double,
        isPlaying: Bool,
        isPlayingKnown: Bool,
        isFavorited: Bool,
        lyrics: [LyricLine],
        artworkData: Data?,
        queue: [LiveQueueEntry],
        availableSources: [MediaSource],
        sessions: [MediaSessionSummary] = [],
        browserJSNeeded: String?,
        capturedAt: Date
    ) {
        self.source = source
        self.trackID = trackID
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.elapsed = elapsed
        self.isPlaying = isPlaying
        self.isPlayingKnown = isPlayingKnown
        self.isFavorited = isFavorited
        self.lyrics = lyrics
        self.artworkData = artworkData
        self.queue = queue
        self.availableSources = availableSources
        self.sessions = sessions
        self.browserJSNeeded = browserJSNeeded
        self.capturedAt = capturedAt
    }
}

enum MediaCommand: Sendable {
    case playPause(MediaSource)
    case nextTrack(MediaSource)
    case previousTrack(MediaSource)
    case seek(MediaSource, Double)
    case setFavorite(MediaSource, Bool)
    case playPlaylistIndex(MediaSource, Int)
}

/// Executes macOS Apple Events queries, browser media inspection, playback commands,
/// and artwork/lyrics lookups off the main thread so 120 Hz Portal animations never drop frames.
final class MediaBridge: @unchecked Sendable {
    private struct BrowserSpec {
        let source: MediaSource
        let bundleID: String
        let appName: String
        let isSafari: Bool
    }

    private struct BrowserTabRef {
        let spec: BrowserSpec
        let windowIndex: Int
        let tabIndex: Int
        let jsAvailable: Bool
    }

    private static let browsers: [BrowserSpec] = [
        BrowserSpec(source: .chrome, bundleID: "com.google.Chrome", appName: "Google Chrome", isSafari: false),
        BrowserSpec(source: .chromeCanary, bundleID: "com.google.Chrome.canary", appName: "Google Chrome Canary", isSafari: false),
        BrowserSpec(source: .safari, bundleID: "com.apple.Safari", appName: "Safari", isSafari: true),
        BrowserSpec(source: .edge, bundleID: "com.microsoft.edgemac", appName: "Microsoft Edge", isSafari: false),
        BrowserSpec(source: .brave, bundleID: "com.brave.Browser", appName: "Brave Browser", isSafari: false),
        BrowserSpec(source: .arc, bundleID: "company.thebrowser.Browser", appName: "Arc", isSafari: false),
        BrowserSpec(source: .vivaldi, bundleID: "com.vivaldi.Vivaldi", appName: "Vivaldi", isSafari: false),
        BrowserSpec(source: .opera, bundleID: "com.operasoftware.Opera", appName: "Opera", isSafari: false),
    ]

    private static let mediaHostKeywords = [
        "youtube.com/watch",
        "youtube.com/shorts",
        "music.youtube.com",
        "youtu.be/",
        "open.spotify.com",
        "soundcloud.com/",
        "music.apple.com",
        "zingmp3.vn",
        "nhaccuatui.com",
        "twitch.tv/",
        "vimeo.com/",
        "bilibili.com/video",
        "netflix.com/watch",
        "bandcamp.com/",
        "mixcloud.com/",
        "listen.tidal.com",
        "deezer.com/",
    ]

    private let queue = DispatchQueue(label: "com.cngtnn.nowplaying.mediaBridge", qos: .userInitiated)
    private let enrichmentQueue = DispatchQueue(label: "com.cngtnn.nowplaying.enrichment", qos: .utility, attributes: .concurrent)
    private var artworkCache: [String: Data] = [:]
    private var artworkAttempts: [String: Int] = [:]
    private var artworkInFlight: Set<String> = []
    private var lyricsCache: [String: [LyricLine]] = [:]
    private var lyricsAttempted: Set<String> = []
    private var lyricsInFlight: Set<String> = []
    private var cachedQueueKey = ""
    private var cachedQueue: [LiveQueueEntry] = []
    private var browserJSDisabled: Set<MediaSource> = []
    private var activeBrowserTabs: [MediaSource: BrowserTabRef] = [:]
    private var didPromptAccessibility = false
    var onEnrichmentReady: (@Sendable () -> Void)?
    private(set) var automationDenied = false
    private(set) var lastError: String?

    func fetchSnapshot(
        config: MediaBridgeConfig = MediaBridgeConfig(
            syncMusic: true,
            syncSpotify: true,
            syncBrowsers: true,
            syncOtherPlayers: true,
            fetchCatalogArtwork: true,
            fetchOnlineLyrics: true,
            preferredSource: nil
        )
    ) async -> MediaSnapshot? {
        await withCheckedContinuation { continuation in
            queue.async {
                let result = self.queryActiveSourceSync(config: config)
                continuation.resume(returning: result)
            }
        }
    }

    func clearCache() async {
        await withCheckedContinuation { continuation in
            queue.async {
                self.artworkCache.removeAll()
                self.artworkAttempts.removeAll()
                self.artworkInFlight.removeAll()
                self.lyricsCache.removeAll()
                self.lyricsAttempted.removeAll()
                self.lyricsInFlight.removeAll()
                self.cachedQueueKey = ""
                self.cachedQueue.removeAll()
                self.browserJSDisabled.removeAll()
                self.automationDenied = false
                continuation.resume()
            }
        }
    }

    func send(_ command: MediaCommand) async {
        await withCheckedContinuation { continuation in
            queue.async {
                self.executeCommandSync(command)
                continuation.resume()
            }
        }
    }

    // MARK: - Multi-source orchestration

    private func isRunning(bundleID: String) -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    private func queryActiveSourceSync(config: MediaBridgeConfig) -> MediaSnapshot? {
        var candidates: [MediaSnapshot] = []

        if config.syncMusic && isRunning(bundleID: "com.apple.Music"),
           let music = queryMusicSync(config: config) {
            candidates.append(music)
        }
        if config.syncSpotify && isRunning(bundleID: "com.spotify.client"),
           let spotify = querySpotifySync(config: config) {
            candidates.append(spotify)
        }
        if config.syncOtherPlayers {
            if isRunning(bundleID: "com.apple.TV"), let tv = queryTVSync(config: config) {
                candidates.append(tv)
            }
            if isRunning(bundleID: "org.videolan.vlc"), let vlc = queryVLCSync(config: config) {
                candidates.append(vlc)
            }
            if isRunning(bundleID: "com.apple.QuickTimePlayerX"), let qt = queryQuickTimeSync() {
                candidates.append(qt)
            }
        }
        if config.syncBrowsers {
            for spec in Self.browsers where isRunning(bundleID: spec.bundleID) {
                if let browserSnap = queryBrowserSync(spec: spec, config: config) {
                    candidates.append(browserSnap)
                }
            }
        }

        guard !candidates.isEmpty else { return nil }
        let sources = candidates.map(\.source)

        // Choose winner:
        // 1. User's pinned preferredSource (if currently active)
        // 2. Actively playing native player or Tier-A browser tab
        // 3. Browser media tab (e.g. YouTube open when native players are paused)
        // 4. First available paused player
        let chosen: MediaSnapshot
        if let preferred = config.preferredSource,
           let match = candidates.first(where: { $0.source == preferred }) {
            chosen = match
        } else if let playingNative = candidates.first(where: { $0.isPlaying && !$0.source.isBrowser }) {
            chosen = playingNative
        } else if let playingBrowser = candidates.first(where: { $0.isPlaying && $0.source.isBrowser }) {
            chosen = playingBrowser
        } else if let anyBrowser = candidates.first(where: { $0.source.isBrowser }) {
            chosen = anyBrowser
        } else {
            chosen = candidates[0]
        }

        let sessions = candidates.map {
            MediaSessionSummary(
                source: $0.source,
                trackID: $0.trackID,
                title: $0.title,
                artist: $0.artist,
                isPlaying: $0.isPlaying
            )
        }

        return MediaSnapshot(
            source: chosen.source,
            trackID: chosen.trackID,
            title: chosen.title,
            artist: chosen.artist,
            album: chosen.album,
            duration: chosen.duration,
            elapsed: chosen.elapsed,
            isPlaying: chosen.isPlaying,
            isPlayingKnown: chosen.isPlayingKnown,
            isFavorited: chosen.isFavorited,
            lyrics: chosen.lyrics,
            artworkData: chosen.artworkData,
            queue: chosen.queue,
            availableSources: sources,
            sessions: sessions,
            browserJSNeeded: chosen.browserJSNeeded,
            capturedAt: chosen.capturedAt
        )
    }

    private func runScript(_ source: String) -> NSAppleEventDescriptor? {
        guard let script = NSAppleScript(source: source) else { return nil }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error {
            let num = error[NSAppleScript.errorNumber] as? Int ?? 0
            if num == -1743 { automationDenied = true }
            lastError = "\(error)"
            return nil
        }
        return result
    }

    private func runScriptWithError(_ source: String) -> (NSAppleEventDescriptor?, String?) {
        guard let script = NSAppleScript(source: source) else { return (nil, "compile failed") }
        var error: NSDictionary?
        let result = script.executeAndReturnError(&error)
        if let error {
            let num = error[NSAppleScript.errorNumber] as? Int ?? 0
            if num == -1743 { automationDenied = true }
            let msg = (error[NSAppleScript.errorMessage] as? String) ?? "\(error)"
            lastError = msg
            return (nil, msg)
        }
        return (result, nil)
    }

    // MARK: - Apple Music

    private func queryMusicSync(config: MediaBridgeConfig) -> MediaSnapshot? {
        let source = """
        tell application "Music"
            set pState to (player state as string)
            if pState is "stopped" then return ""
            set sep to character id 31
            set tr to current track
            set tid to ""
            try
                set tid to (persistent ID of tr as string)
            on error
                set tid to (name of tr & "|" & artist of tr)
            end try
            set nm to name of tr
            set ar to artist of tr
            set al to album of tr
            set dur to duration of tr
            set pos to player position
            set fav to false
            try
                set fav to favorited of tr
            end try
            return pState & sep & tid & sep & nm & sep & ar & sep & al & sep & (dur as string) & sep & (pos as string) & sep & (fav as string)
        end tell
        """
        guard let raw = runScript(source)?.stringValue, !raw.isEmpty else { return nil }
        let parts = raw.components(separatedBy: "\u{1F}")
        guard parts.count >= 8 else { return nil }

        let stateStr = parts[0].lowercased()
        let trackID = "music:" + parts[1]
        let title = parts[2]
        let artist = parts[3]
        let album = parts[4]
        let duration = max(1, Double(parts[5].replacingOccurrences(of: ",", with: ".")) ?? 1)
        let elapsed = max(0, min(duration, Double(parts[6].replacingOccurrences(of: ",", with: ".")) ?? 0))
        let isFavorited = parts[7].lowercased() == "true"
        let isPlaying = stateStr == "playing"

        ensureArtwork(trackID: trackID, title: title, artist: artist, album: album, config: config, localPrimary: {
            fetchMusicArtworkSync()
        })
        ensureLyrics(trackID: trackID, title: title, artist: artist, album: album, duration: duration, config: config) {
            fetchMusicLyricsSync()
        }

        if cachedQueueKey != trackID {
            cachedQueueKey = trackID
            cachedQueue = fetchMusicQueueSync()
        }

        return MediaSnapshot(
            source: .music,
            trackID: trackID,
            title: title,
            artist: artist,
            album: album,
            duration: duration,
            elapsed: elapsed,
            isPlaying: isPlaying,
            isPlayingKnown: true,
            isFavorited: isFavorited,
            lyrics: lyricsCache[trackID] ?? [],
            artworkData: artworkCache[trackID],
            queue: cachedQueue,
            availableSources: [.music],
            browserJSNeeded: nil,
            capturedAt: Date()
        )
    }

    private func fetchMusicArtworkSync() -> Data? {
        let source = """
        tell application "Music"
            if (count of artworks of current track) > 0 then
                return raw data of artwork 1 of current track
            end if
        end tell
        """
        guard let desc = runScript(source) else { return nil }
        let data = desc.data
        guard !data.isEmpty, NSImage(data: data) != nil else { return nil }
        return data
    }

    private func fetchMusicLyricsSync() -> [LyricLine] {
        let source = """
        tell application "Music"
            try
                return lyrics of current track
            on error
                return ""
            end try
        end tell
        """
        guard let text = runScript(source)?.stringValue, !text.isEmpty else { return [] }
        return Self.parseLyrics(text)
    }

    private func fetchMusicQueueSync() -> [LiveQueueEntry] {
        let source = """
        tell application "Music"
            set out to ""
            set fieldSep to character id 31
            set rowSep to character id 30
            try
                set pl to current playlist
                set totalCount to count of tracks of pl
                if totalCount is 0 then return ""
                set curIdx to 1
                try
                    set curIdx to index of current track
                end try
                set startIdx to curIdx
                if startIdx < 1 then set startIdx to 1
                set endIdx to startIdx + 11
                if endIdx > totalCount then set endIdx to totalCount
                repeat with i from startIdx to endIdx
                    set t to track i of pl
                    set tid to ""
                    try
                        set tid to (persistent ID of t as string)
                    on error
                        set tid to (i as string)
                    end try
                    set row to tid & fieldSep & (name of t) & fieldSep & (artist of t) & fieldSep & ((duration of t) as string) & fieldSep & (i as string)
                    if out is "" then
                        set out to row
                    else
                        set out to out & rowSep & row
                    end if
                end repeat
            end try
            return out
        end tell
        """
        guard let raw = runScript(source)?.stringValue, !raw.isEmpty else { return [] }
        return raw.components(separatedBy: "\u{1E}").compactMap { row in
            let cols = row.components(separatedBy: "\u{1F}")
            guard cols.count >= 5 else { return nil }
            let dur = Int((Double(cols[3].replacingOccurrences(of: ",", with: ".")) ?? 0).rounded())
            return LiveQueueEntry(
                id: "music:" + cols[0],
                title: cols[1],
                artist: cols[2],
                duration: max(0, dur),
                playlistIndex: Int(cols[4])
            )
        }
    }

    // MARK: - Spotify

    private func querySpotifySync(config: MediaBridgeConfig) -> MediaSnapshot? {
        let source = """
        tell application "Spotify"
            set pState to (player state as string)
            if pState is "stopped" then return ""
            set sep to character id 31
            set tr to current track
            set tid to id of tr
            set nm to name of tr
            set ar to artist of tr
            set al to album of tr
            set dur to duration of tr
            set pos to player position
            set artUrl to artwork url of tr
            return pState & sep & tid & sep & nm & sep & ar & sep & al & sep & (dur as string) & sep & (pos as string) & sep & artUrl
        end tell
        """
        guard let raw = runScript(source)?.stringValue, !raw.isEmpty else { return nil }
        let parts = raw.components(separatedBy: "\u{1F}")
        guard parts.count >= 8 else { return nil }

        let stateStr = parts[0].lowercased()
        let trackID = "spotify:" + parts[1]
        let title = parts[2]
        let artist = parts[3]
        let album = parts[4]
        let rawDur = Double(parts[5].replacingOccurrences(of: ",", with: ".")) ?? 1000
        let duration = max(1, rawDur > 10000 ? rawDur / 1000.0 : rawDur)
        let elapsed = max(0, min(duration, Double(parts[6].replacingOccurrences(of: ",", with: ".")) ?? 0))
        let artworkURLString = parts[7]
        let isPlaying = stateStr == "playing"

        ensureArtwork(
            trackID: trackID,
            title: title,
            artist: artist,
            album: album,
            config: config,
            localPrimary: { nil },
            remotePrimary: { [weak self] in self?.fetchURLDataSync(artworkURLString) }
        )
        ensureLyrics(trackID: trackID, title: title, artist: artist, album: album, duration: duration, config: config) {
            []
        }

        return MediaSnapshot(
            source: .spotify,
            trackID: trackID,
            title: title,
            artist: artist,
            album: album,
            duration: duration,
            elapsed: elapsed,
            isPlaying: isPlaying,
            isPlayingKnown: true,
            isFavorited: false,
            lyrics: lyricsCache[trackID] ?? [],
            artworkData: artworkCache[trackID],
            queue: [],
            availableSources: [.spotify],
            browserJSNeeded: nil,
            capturedAt: Date()
        )
    }

    // MARK: - Apple TV / VLC / QuickTime Player

    private func queryTVSync(config: MediaBridgeConfig) -> MediaSnapshot? {
        let source = """
        tell application "TV"
            set pState to (player state as string)
            if pState is "stopped" then return ""
            set sep to character id 31
            set tr to current track
            set nm to name of tr
            set ar to ""
            try
                set ar to show of tr
            end try
            if ar is "" then
                try
                    set ar to artist of tr
                end try
            end if
            set dur to duration of tr
            set pos to player position
            return pState & sep & nm & sep & ar & sep & (dur as string) & sep & (pos as string)
        end tell
        """
        guard let raw = runScript(source)?.stringValue, !raw.isEmpty else { return nil }
        let parts = raw.components(separatedBy: "\u{1F}")
        guard parts.count >= 5 else { return nil }
        let title = parts[1]
        let artist = parts[2].isEmpty ? "Apple TV" : parts[2]
        let duration = max(1, Double(parts[3].replacingOccurrences(of: ",", with: ".")) ?? 1)
        let elapsed = max(0, min(duration, Double(parts[4].replacingOccurrences(of: ",", with: ".")) ?? 0))
        let trackID = "tv:\(title)|\(artist)"
        ensureArtwork(trackID: trackID, title: title, artist: artist, album: "", config: config, localPrimary: { nil })
        return MediaSnapshot(
            source: .tv,
            trackID: trackID,
            title: title,
            artist: artist,
            album: "",
            duration: duration,
            elapsed: elapsed,
            isPlaying: parts[0].lowercased() == "playing",
            isPlayingKnown: true,
            isFavorited: false,
            lyrics: [],
            artworkData: artworkCache[trackID],
            queue: [],
            availableSources: [.tv],
            browserJSNeeded: nil,
            capturedAt: Date()
        )
    }

    private func queryVLCSync(config: MediaBridgeConfig) -> MediaSnapshot? {
        let source = """
        tell application "VLC"
            if (name of current item) is "" then return ""
            set sep to character id 31
            return (playing as string) & sep & (name of current item) & sep & ((duration of current item) as string) & sep & ((current time) as string)
        end tell
        """
        guard let raw = runScript(source)?.stringValue, !raw.isEmpty else { return nil }
        let parts = raw.components(separatedBy: "\u{1F}")
        guard parts.count >= 4 else { return nil }
        let rawName = parts[1]
        let (title, artist) = Self.parseMediaTitle(rawName, fallbackArtist: "VLC")
        let duration = max(1, Double(parts[2].replacingOccurrences(of: ",", with: ".")) ?? 1)
        let elapsed = max(0, min(duration, Double(parts[3].replacingOccurrences(of: ",", with: ".")) ?? 0))
        let trackID = "vlc:\(rawName)"
        ensureArtwork(trackID: trackID, title: title, artist: artist, album: "", config: config, localPrimary: { nil })
        ensureLyrics(trackID: trackID, title: title, artist: artist, album: "", duration: duration, config: config) { [] }
        return MediaSnapshot(
            source: .vlc,
            trackID: trackID,
            title: title,
            artist: artist,
            album: "",
            duration: duration,
            elapsed: elapsed,
            isPlaying: parts[0].lowercased() == "true",
            isPlayingKnown: true,
            isFavorited: false,
            lyrics: lyricsCache[trackID] ?? [],
            artworkData: artworkCache[trackID],
            queue: [],
            availableSources: [.vlc],
            browserJSNeeded: nil,
            capturedAt: Date()
        )
    }

    private func queryQuickTimeSync() -> MediaSnapshot? {
        let source = """
        tell application "QuickTime Player"
            if (count of documents) is 0 then return ""
            set sep to character id 31
            set d to document 1
            return (playing of d as string) & sep & (name of d) & sep & ((duration of d) as string) & sep & ((current time of d) as string)
        end tell
        """
        guard let raw = runScript(source)?.stringValue, !raw.isEmpty else { return nil }
        let parts = raw.components(separatedBy: "\u{1F}")
        guard parts.count >= 4 else { return nil }
        let duration = max(1, Double(parts[2].replacingOccurrences(of: ",", with: ".")) ?? 1)
        let elapsed = max(0, min(duration, Double(parts[3].replacingOccurrences(of: ",", with: ".")) ?? 0))
        return MediaSnapshot(
            source: .quickTime,
            trackID: "qt:\(parts[1])",
            title: parts[1],
            artist: "QuickTime Player",
            album: "",
            duration: duration,
            elapsed: elapsed,
            isPlaying: parts[0].lowercased() == "true",
            isPlayingKnown: true,
            isFavorited: false,
            lyrics: [],
            artworkData: nil,
            queue: [],
            availableSources: [.quickTime],
            browserJSNeeded: nil,
            capturedAt: Date()
        )
    }

    // MARK: - Web Browsers (Chrome, Chrome Canary, Safari, Edge, Brave, Arc, Vivaldi, Opera)

    private func queryBrowserSync(spec: BrowserSpec, config: MediaBridgeConfig) -> MediaSnapshot? {
        let tabListScript: String
        if spec.isSafari {
            tabListScript = """
            tell application "\(spec.appName)"
                set out to ""
                set fSep to character id 31
                set rSep to character id 30
                set wIdx to 0
                repeat with w in windows
                    set wIdx to wIdx + 1
                    set curTab to current tab of w
                    set tIdx to 0
                    repeat with t in tabs of w
                        set tIdx to tIdx + 1
                        set u to ""
                        set ti to ""
                        try
                            set u to URL of t
                            set ti to name of t
                        end try
                        set isAct to (t is curTab)
                        if u is not "" then
                            set row to (wIdx as string) & fSep & (tIdx as string) & fSep & (isAct as string) & fSep & ti & fSep & u
                            if out is "" then
                                set out to row
                            else
                                set out to out & rSep & row
                            end if
                        end if
                    end repeat
                end repeat
                return out
            end tell
            """
        } else {
            tabListScript = """
            tell application "\(spec.appName)"
                set out to ""
                set fSep to character id 31
                set rSep to character id 30
                set wIdx to 0
                repeat with w in windows
                    set wIdx to wIdx + 1
                    set actIdx to active tab index of w
                    set tIdx to 0
                    repeat with t in tabs of w
                        set tIdx to tIdx + 1
                        set u to ""
                        set ti to ""
                        try
                            set u to URL of t
                            set ti to title of t
                        end try
                        set isAct to (tIdx is actIdx)
                        if u is not "" then
                            set row to (wIdx as string) & fSep & (tIdx as string) & fSep & (isAct as string) & fSep & ti & fSep & u
                            if out is "" then
                                set out to row
                            else
                                set out to out & rSep & row
                            end if
                        end if
                    end repeat
                end repeat
                return out
            end tell
            """
        }

        guard let raw = runScript(tabListScript)?.stringValue, !raw.isEmpty else {
            activeBrowserTabs.removeValue(forKey: spec.source)
            return nil
        }

        struct CandidateTab {
            let wIdx: Int
            let tIdx: Int
            let isActive: Bool
            let title: String
            let url: String
        }

        let tabs: [CandidateTab] = raw.components(separatedBy: "\u{1E}").compactMap { row in
            let cols = row.components(separatedBy: "\u{1F}")
            guard cols.count >= 5, let w = Int(cols[0]), let t = Int(cols[1]) else { return nil }
            let url = cols[4]
            let lower = url.lowercased()
            guard Self.mediaHostKeywords.contains(where: { lower.contains($0) }) else { return nil }
            return CandidateTab(wIdx: w, tIdx: t, isActive: cols[2].lowercased() == "true", title: cols[3], url: url)
        }

        guard !tabs.isEmpty else {
            activeBrowserTabs.removeValue(forKey: spec.source)
            return nil
        }

        // Prioritize active tab in window 1, then any active tab, then remaining media tabs.
        let orderedTabs = tabs.sorted { a, b in
            if a.isActive != b.isActive { return a.isActive }
            return a.wIdx < b.wIdx
        }

        // Tier A: Try live DOM + navigator.mediaSession via JavaScript if not blocked.
        if !browserJSDisabled.contains(spec.source) {
            var bestFallback: (CandidateTab, [String: Any])?
            for tab in orderedTabs.prefix(4) {
                if let dom = inspectBrowserTabJS(spec: spec, wIdx: tab.wIdx, tIdx: tab.tIdx) {
                    let isPlaying = (dom["playing"] as? Bool) == true
                    if isPlaying {
                        return buildBrowserSnapshot(spec: spec, tab: (tab.wIdx, tab.tIdx, tab.title, tab.url), dom: dom, config: config)
                    }
                    if bestFallback == nil { bestFallback = (tab, dom) }
                } else if browserJSDisabled.contains(spec.source) {
                    break
                }
            }
            if let (tab, dom) = bestFallback {
                return buildBrowserSnapshot(spec: spec, tab: (tab.wIdx, tab.tIdx, tab.title, tab.url), dom: dom, config: config)
            }
        }

        // Tier B: Tab Title + URL fallback (works with zero JS permissions!).
        let tab = orderedTabs[0]
        return buildBrowserSnapshot(spec: spec, tab: (tab.wIdx, tab.tIdx, tab.title, tab.url), dom: nil, config: config)
    }

    private func inspectBrowserTabJS(spec: BrowserSpec, wIdx: Int, tIdx: Int) -> [String: Any]? {
        let js = "(function(){var m=navigator.mediaSession&&navigator.mediaSession.metadata;var els=Array.from(document.querySelectorAll('video,audio'));var v=els.find(function(e){return !e.paused&&e.readyState>0;})||els[0];var art='';if(m&&m.artwork&&m.artwork.length){art=m.artwork[m.artwork.length-1].src||'';}return JSON.stringify({playing:v?!v.paused:false,currentTime:v&&isFinite(v.currentTime)?v.currentTime:0,duration:v&&isFinite(v.duration)?v.duration:0,title:m&&m.title?m.title:'',artist:m&&m.artist?m.artist:'',album:m&&m.album?m.album:'',artwork:art});})()"
        let escapedJS = js.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let script: String
        if spec.isSafari {
            script = "tell application \"\(spec.appName)\" to do JavaScript \"\(escapedJS)\" in tab \(tIdx) of window \(wIdx)"
        } else {
            script = "tell application \"\(spec.appName)\" to execute tab \(tIdx) of window \(wIdx) javascript \"\(escapedJS)\""
        }
        let (desc, errMsg) = runScriptWithError(script)
        if let errMsg, errMsg.localizedCaseInsensitiveContains("JavaScript") {
            browserJSDisabled.insert(spec.source)
            return nil
        }
        guard let str = desc?.stringValue,
              let data = str.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return json
    }

    private func buildBrowserSnapshot(
        spec: BrowserSpec,
        tab: (wIdx: Int, tIdx: Int, title: String, url: String),
        dom: [String: Any]?,
        config: MediaBridgeConfig
    ) -> MediaSnapshot {
        let jsAvailable = dom != nil
        activeBrowserTabs[spec.source] = BrowserTabRef(
            spec: spec,
            windowIndex: tab.wIdx,
            tabIndex: tab.tIdx,
            jsAvailable: jsAvailable
        )

        let domTitle = (dom?["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let domArtist = (dom?["artist"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let domAlbum = (dom?["album"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let domArtwork = (dom?["artwork"] as? String) ?? ""

        let siteFallback = Self.siteDisplayName(for: tab.url, browser: spec.source)
        let resolved = Self.resolveBrowserMetadata(
            domTitle: domTitle,
            domArtist: domArtist,
            tabTitle: tab.title,
            fallbackArtist: siteFallback
        )
        let title = resolved.title
        let artist = resolved.artist
        let ytID = Self.extractYouTubeVideoID(from: tab.url)
        let trackID = "\(spec.source.rawValue.lowercased()):\(ytID ?? tab.url)"

        let domDuration = dom?["duration"] as? Double ?? 0
        let domElapsed = dom?["currentTime"] as? Double ?? 0
        let isPlaying = (dom?["playing"] as? Bool) ?? true

        ensureArtwork(
            trackID: trackID,
            title: title,
            artist: artist,
            album: domAlbum,
            config: config,
            localPrimary: { nil },
            remotePrimary: { [weak self] in
                guard let self else { return nil }
                if !domArtwork.isEmpty, let data = self.fetchURLDataSync(domArtwork), NSImage(data: data) != nil {
                    return data
                }
                if let ytID, let data = self.fetchYouTubeThumbnailSync(videoID: ytID) {
                    return data
                }
                return nil
            }
        )

        let estimatedDuration = domDuration > 1 ? domDuration : 240.0
        ensureLyrics(trackID: trackID, title: title, artist: artist, album: domAlbum, duration: estimatedDuration, config: config) {
            []
        }

        let finalDuration = domDuration > 1 ? domDuration : max(1, (lyricsCache[trackID]?.last?.time ?? 210) + 15)
        let jsHint = browserJSDisabled.contains(spec.source) ? spec.appName : nil

        return MediaSnapshot(
            source: spec.source,
            trackID: trackID,
            title: title,
            artist: artist,
            album: domAlbum,
            duration: finalDuration,
            elapsed: min(finalDuration, max(0, domElapsed)),
            isPlaying: isPlaying,
            isPlayingKnown: jsAvailable,
            isFavorited: false,
            lyrics: lyricsCache[trackID] ?? [],
            artworkData: artworkCache[trackID],
            queue: [],
            availableSources: [spec.source],
            browserJSNeeded: jsHint,
            capturedAt: Date()
        )
    }

    private func fetchYouTubeThumbnailSync(videoID: String) -> Data? {
        for variant in ["maxresdefault.jpg", "mqdefault.jpg", "hqdefault.jpg"] {
            let url = "https://i.ytimg.com/vi/\(videoID)/\(variant)"
            if let data = fetchURLDataSync(url), let img = NSImage(data: data), img.size.width >= 300 {
                return data
            }
        }
        return nil
    }

    static func extractYouTubeVideoID(from urlString: String) -> String? {
        guard let url = URL(string: urlString), let host = url.host?.lowercased() else { return nil }
        if host.contains("youtu.be") {
            let id = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            return id.isEmpty ? nil : id
        }
        if host.contains("youtube.com") {
            if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
               let v = comps.queryItems?.first(where: { $0.name == "v" })?.value,
               !v.isEmpty {
                return v
            }
            let parts = url.pathComponents
            if let idx = parts.firstIndex(of: "shorts"), idx + 1 < parts.count {
                return parts[idx + 1]
            }
        }
        return nil
    }

    static func siteDisplayName(for urlString: String, browser: MediaSource) -> String {
        let lower = urlString.lowercased()
        if lower.contains("music.youtube.com") { return "YouTube Music · \(browser.rawValue)" }
        if lower.contains("youtube.com") || lower.contains("youtu.be") { return "YouTube · \(browser.rawValue)" }
        if lower.contains("spotify.com") { return "Spotify Web · \(browser.rawValue)" }
        if lower.contains("soundcloud.com") { return "SoundCloud · \(browser.rawValue)" }
        if lower.contains("zingmp3.vn") { return "Zing MP3 · \(browser.rawValue)" }
        if lower.contains("nhaccuatui.com") { return "NhacCuaTui · \(browser.rawValue)" }
        if lower.contains("twitch.tv") { return "Twitch · \(browser.rawValue)" }
        return browser.rawValue
    }

    static func resolveBrowserMetadata(
        domTitle: String,
        domArtist: String,
        tabTitle: String,
        fallbackArtist: String
    ) -> (title: String, artist: String) {
        let cleanedArtist = cleanArtistName(domArtist)
        let rawTitle = domTitle.isEmpty ? tabTitle : domTitle
        return parseMediaTitle(rawTitle, hintArtist: cleanedArtist, fallbackArtist: cleanedArtist.isEmpty ? fallbackArtist : cleanedArtist)
    }

    static func cleanArtistName(_ raw: String) -> String {
        var artist = stripZeroWidth(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        for suffix in [" - Topic", " - Official", " Official", " VEVO", "VEVO", " Channel"] {
            if artist.lowercased().hasSuffix(suffix.lowercased()), artist.count > suffix.count + 1 {
                artist = String(artist.dropLast(suffix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return artist
    }

    private static func stripZeroWidth(_ text: String) -> String {
        text.replacingOccurrences(of: "[\u{200B}\u{200C}\u{200D}\u{FEFF}]", with: "", options: .regularExpression)
    }

    static func parseMediaTitle(_ raw: String, hintArtist: String = "", fallbackArtist: String) -> (title: String, artist: String) {
        var cleaned = stripZeroWidth(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        // Strip leading notification count like "(2) "
        if let match = cleaned.firstMatch(of: /^\(\d+\)\s+/) {
            cleaned.removeSubrange(match.range)
        }
        // Strip site suffixes
        for suffix in [
            " - YouTube Music",
            " - YouTube",
            " | SoundCloud",
            " - SoundCloud",
            " - Spotify",
            " - Twitch",
            " - Zing MP3",
            " | Apple Music",
        ] {
            if cleaned.hasSuffix(suffix) {
                cleaned = String(cleaned.dropLast(suffix.count))
            }
        }
        // Split pipe-delimited YouTube titles like "Phía Bên Kia Thành Phố | Nguyên Hà| st: NSUT Tiến Minh"
        if cleaned.contains("|") {
            let normHint = normalized(hintArtist)
            let creditKeywords = ["official", "mv", "m/v", "lyric", "video", "audio", "vietsub", "engsub", "live", "cover", "acoustic", "speed up", "sped up", "slowed", "remix", "visualizer", "hd", "4k", "ost", "session", "st:", "sáng tác", "sang tac", "prod.", "prod ", "composer"]
            let rawParts = cleaned
                .components(separatedBy: "|")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let filtered = rawParts.filter { seg in
                let lower = seg.lowercased()
                return !creditKeywords.contains(where: { lower.contains($0) })
            }
            if !filtered.isEmpty {
                var artistFound = hintArtist
                var remaining = filtered
                if !normHint.isEmpty {
                    remaining = filtered.filter { seg in
                        let n = normalized(seg)
                        return !(n == normHint || n.contains(normHint) || normHint.contains(n))
                    }
                } else if filtered.count >= 2 {
                    artistFound = filtered[1]
                    remaining = [filtered[0]]
                }
                if let primary = remaining.first, !primary.isEmpty {
                    cleaned = primary
                    if !artistFound.isEmpty && remaining.count == 1 && !cleaned.contains(" - ") {
                        return (title: cleaned, artist: artistFound)
                    }
                }
            }
        }
        // Strip noisy parenthetical / bracket video tags
        let noiseRegex = /\s*[\(\[](?:[^)\]]*(?:official|music\s*video|lyric|m\/v|\bmv\b|audio|vietsub|engsub|speed\s*up|sped\s*up|slowed|reverb|visualizer|hd|4k|full\s*song|karaoke|instrumental)[^)\]]*)[\)\]]/
            .ignoresCase()
        cleaned = cleaned.replacing(noiseRegex, with: "").trimmingCharacters(in: .whitespacesAndNewlines)

        let normHint = normalized(hintArtist)

        // Split "A - B" / "A – B" / "A — B" / "A • B" and orient using hintArtist when available
        let separators = [" - ", " – ", " — ", " • "]
        for sep in separators {
            if let range = cleaned.range(of: sep) {
                let left = String(cleaned[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                let right = String(cleaned[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !left.isEmpty && !right.isEmpty else { continue }

                let normLeft = normalized(left)
                let normRight = normalized(right)

                if !normHint.isEmpty {
                    // In Vietnamese/Asian YouTube uploads, "Title - Artist" is very common.
                    if normRight.contains(normHint) || normHint.contains(normRight) {
                        return (title: left, artist: hintArtist)
                    }
                    if normLeft.contains(normHint) || normHint.contains(normLeft) {
                        return (title: right, artist: hintArtist)
                    }
                }
                if sep == " • " {
                    return (title: left, artist: right)
                }
                // Heuristic: if right side contains "ft." / "feat." / "x ", right is likely the artist string ("Title - Artist A ft. Artist B").
                let lowerRight = right.lowercased()
                if lowerRight.contains("ft.") || lowerRight.contains("feat.") || lowerRight.contains(" x ") {
                    return (title: left, artist: right)
                }
                return (title: right, artist: left)
            }
        }
        return (title: cleaned.isEmpty ? "Now Playing" : cleaned, artist: fallbackArtist)
    }

    // MARK: - Shared Non-Blocking Artwork & Lyrics Caching

    private func ensureArtwork(
        trackID: String,
        title: String,
        artist: String,
        album: String,
        config: MediaBridgeConfig,
        localPrimary: () -> Data?,
        remotePrimary: (@Sendable () -> Data?)? = nil
    ) {
        guard artworkCache[trackID] == nil,
              !artworkInFlight.contains(trackID),
              (artworkAttempts[trackID] ?? 0) < 3 else { return }
        artworkAttempts[trackID, default: 0] += 1

        // Fast local Apple Event artwork (e.g. embedded Music.app artwork) runs synchronously.
        if let local = localPrimary() {
            storeArtwork(local, for: trackID)
            return
        }

        // All remote HTTP artwork downloads run off the serial bridge queue so UI polls stay <0.3s.
        guard remotePrimary != nil || config.fetchCatalogArtwork else { return }
        artworkInFlight.insert(trackID)
        let fetchCatalog = config.fetchCatalogArtwork
        enrichmentQueue.async { [weak self] in
            guard let self else { return }
            let remote = remotePrimary?()
            let catalog = (remote == nil && fetchCatalog)
                ? self.fetchCatalogArtworkSync(title: title, artist: artist, album: album)
                : nil
            let finalData = remote ?? catalog
            self.queue.async {
                self.artworkInFlight.remove(trackID)
                if let finalData {
                    self.storeArtwork(finalData, for: trackID)
                    self.onEnrichmentReady?()
                }
            }
        }
    }

    private func ensureLyrics(
        trackID: String,
        title: String,
        artist: String,
        album: String,
        duration: Double,
        config: MediaBridgeConfig,
        embedded: () -> [LyricLine]
    ) {
        guard !lyricsAttempted.contains(trackID), !lyricsInFlight.contains(trackID) else { return }

        // Always prioritize native Apple Music embedded lyrics first.
        let local = embedded()
        if !local.isEmpty {
            lyricsAttempted.insert(trackID)
            lyricsCache[trackID] = local
            return
        }

        guard config.fetchOnlineLyrics else {
            lyricsAttempted.insert(trackID)
            lyricsCache[trackID] = []
            return
        }

        // Run multi-provider online lyrics lookup asynchronously so track metadata never stalls!
        lyricsInFlight.insert(trackID)
        enrichmentQueue.async { [weak self] in
            guard let self else { return }
            let fetched = self.fetchLRCLibLyricsSync(
                title: title,
                artist: artist,
                album: album,
                duration: duration
            )
            self.queue.async {
                self.lyricsInFlight.remove(trackID)
                self.lyricsAttempted.insert(trackID)
                self.lyricsCache[trackID] = fetched
                if !fetched.isEmpty {
                    self.onEnrichmentReady?()
                }
            }
        }
    }

    private func storeArtwork(_ data: Data, for trackID: String) {
        if artworkCache.count >= 40, let oldest = artworkCache.keys.first {
            artworkCache.removeValue(forKey: oldest)
        }
        artworkCache[trackID] = data
    }

    // MARK: - Catalog artwork fallback (iTunes Search + Deezer)

    private func fetchCatalogArtworkSync(title: String, artist: String, album: String) -> Data? {
        if let urlString = lookupITunesArtworkURL(title: title, artist: artist, album: album),
           let data = fetchURLDataSync(urlString),
           NSImage(data: data) != nil {
            return data
        }
        if let urlString = lookupDeezerArtworkURL(title: title, artist: artist),
           let data = fetchURLDataSync(urlString),
           NSImage(data: data) != nil {
            return data
        }
        return nil
    }

    private func lookupITunesArtworkURL(title: String, artist: String, album: String) -> String? {
        let localRegion = Locale.current.region?.identifier.lowercased()
        var regions: [String] = []
        if let localRegion, !localRegion.isEmpty { regions.append(localRegion) }
        for fallback in ["vn", "us"] where !regions.contains(fallback) {
            regions.append(fallback)
        }

        let normTitle = Self.normalized(title)
        let normArtist = Self.normalized(artist)
        let normAlbum = Self.normalized(album)

        for country in regions {
            var comps = URLComponents(string: "https://itunes.apple.com/search")!
            comps.queryItems = [
                URLQueryItem(name: "term", value: title),
                URLQueryItem(name: "entity", value: "song"),
                URLQueryItem(name: "country", value: country),
                URLQueryItem(name: "limit", value: "10"),
            ]
            guard let url = comps.url,
                  let data = fetchURLDataSync(url.absoluteString),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let results = json["results"] as? [[String: Any]],
                  !results.isEmpty else {
                continue
            }

            var bestURL: String?
            var bestScore = -1
            for item in results {
                guard let art100 = item["artworkUrl100"] as? String else { continue }
                let rTitle = Self.normalized(item["trackName"] as? String ?? "")
                let rArtist = Self.normalized(item["artistName"] as? String ?? "")
                let rAlbum = Self.normalized(item["collectionName"] as? String ?? "")

                var score = 0
                if !normArtist.isEmpty && (rArtist == normArtist || rArtist.contains(normArtist) || normArtist.contains(rArtist)) {
                    score += 10
                }
                if !normAlbum.isEmpty && (rAlbum == normAlbum || rAlbum.contains(normAlbum) || normAlbum.contains(rAlbum)) {
                    score += 6
                }
                if rTitle == normTitle {
                    score += 5
                } else if rTitle.contains(normTitle) || normTitle.contains(rTitle) {
                    score += 2
                }
                if score > bestScore {
                    bestScore = score
                    bestURL = art100.replacingOccurrences(of: "100x100bb", with: "600x600bb")
                }
            }
            if bestScore >= 10, let bestURL {
                return bestURL
            }
        }
        return nil
    }

    private func lookupDeezerArtworkURL(title: String, artist: String) -> String? {
        var comps = URLComponents(string: "https://api.deezer.com/search")!
        comps.queryItems = [
            URLQueryItem(name: "q", value: "\(title) \(artist)"),
            URLQueryItem(name: "limit", value: "5"),
        ]
        guard let url = comps.url,
              let data = fetchURLDataSync(url.absoluteString),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = json["data"] as? [[String: Any]] else {
            return nil
        }

        let normArtist = Self.normalized(artist)
        for item in items {
            let rArtist = Self.normalized((item["artist"] as? [String: Any])?["name"] as? String ?? "")
            if normArtist.isEmpty || rArtist.contains(normArtist) || normArtist.contains(rArtist) {
                if let album = item["album"] as? [String: Any],
                   let cover = (album["cover_big"] as? String) ?? (album["cover_medium"] as? String) {
                    return cover
                }
            }
        }
        return (items.first?["album"] as? [String: Any])?["cover_big"] as? String
    }

    // MARK: - Multi-Provider Synced Lyrics Lookup (LRCLIB + iTunes Canonicalization + NetEase)

    private static func isGenericBrowserArtist(_ artist: String) -> Bool {
        let lower = artist.lowercased()
        let markers = ["youtube", "chrome", "safari", "edge", "brave", "arc", "vivaldi", "opera", "soundcloud", "spotify web", "zing mp3", "nhaccuatui", "twitch"]
        return markers.contains { lower.contains($0) }
    }

    private static func simplifiedTitleForSearch(_ title: String) -> String {
        var s = stripZeroWidth(title)
        // Remove parenthetical qualifiers like "(Colours Version)", "[feat. ...]" for fuzzy fallback
        s = s.replacing(/\s*[\(\[][^)\]]*[\)\]]/, with: "")
        // Remove trailing "ft. ..." / "feat. ..."
        s = s.replacing(/\s+(?:ft\.?|feat\.?)\s+.*$/.ignoresCase(), with: "")
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func fetchLRCLibLyricsSync(
        title: String,
        artist: String,
        album: String,
        duration: Double
    ) -> [LyricLine] {
        let cleanTitle = Self.stripZeroWidth(title).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return [] }
        let usableArtist = Self.isGenericBrowserArtist(artist) ? "" : Self.cleanArtistName(artist)
        let simpleTitle = Self.simplifiedTitleForSearch(cleanTitle)

        // 1. LRCLIB exact /api/get
        if !usableArtist.isEmpty {
            if let exact = queryLRCLibGet(title: cleanTitle, artist: usableArtist, album: album, duration: duration) {
                return exact
            }
        }

        // 2. LRCLIB structured search (track_name + artist_name)
        if !usableArtist.isEmpty {
            if let found = queryLRCLibSearch(
                params: [
                    URLQueryItem(name: "track_name", value: cleanTitle),
                    URLQueryItem(name: "artist_name", value: usableArtist),
                ],
                expectedTitle: cleanTitle,
                expectedArtist: usableArtist,
                duration: duration
            ) {
                return found
            }
        }

        // 3. LRCLIB full-text fuzzy search (q=) — handles Vietnamese diacritics, versions, collabs, and YouTube titles
        var fuzzyQueries: [String] = []
        if !usableArtist.isEmpty {
            fuzzyQueries.append("\(simpleTitle.isEmpty ? cleanTitle : simpleTitle) \(usableArtist)")
        }
        fuzzyQueries.append(simpleTitle.isEmpty ? cleanTitle : simpleTitle)
        let asciiTitle = Self.normalized(simpleTitle.isEmpty ? cleanTitle : simpleTitle)
        if !asciiTitle.isEmpty && !fuzzyQueries.contains(asciiTitle) {
            fuzzyQueries.append(asciiTitle)
        }

        for q in fuzzyQueries {
            if let found = queryLRCLibSearch(
                params: [URLQueryItem(name: "q", value: q)],
                expectedTitle: simpleTitle.isEmpty ? cleanTitle : simpleTitle,
                expectedArtist: usableArtist,
                duration: duration
            ) {
                return found
            }
        }

        // 4. iTunes Catalog Canonicalization → LRCLIB (resolves messy browser/YouTube titles to studio metadata)
        if let canonical = resolveITunesCanonicalTrack(title: simpleTitle.isEmpty ? cleanTitle : cleanTitle, artist: usableArtist) {
            if let exact = queryLRCLibGet(
                title: canonical.title,
                artist: canonical.artist,
                album: canonical.album,
                duration: canonical.duration > 1 ? canonical.duration : duration
            ) {
                return exact
            }
            if let found = queryLRCLibSearch(
                params: [URLQueryItem(name: "q", value: "\(canonical.title) \(canonical.artist)")],
                expectedTitle: canonical.title,
                expectedArtist: canonical.artist,
                duration: canonical.duration > 1 ? canonical.duration : duration
            ) {
                return found
            }
        }

        // 5. NetEase Cloud Music Public API fallback (strong international & Asian synced-LRC coverage)
        let neteaseQuery = usableArtist.isEmpty
            ? (simpleTitle.isEmpty ? cleanTitle : simpleTitle)
            : "\(simpleTitle.isEmpty ? cleanTitle : simpleTitle) \(usableArtist)"
        if let netease = fetchNetEaseLyricsSync(
            query: neteaseQuery,
            expectedTitle: simpleTitle.isEmpty ? cleanTitle : cleanTitle,
            expectedArtist: usableArtist,
            duration: duration
        ) {
            return netease
        }

        return []
    }

    private func queryLRCLibGet(
        title: String,
        artist: String,
        album: String,
        duration: Double
    ) -> [LyricLine]? {
        var getComps = URLComponents(string: "https://lrclib.net/api/get")!
        var items = [
            URLQueryItem(name: "track_name", value: title),
            URLQueryItem(name: "artist_name", value: artist),
            URLQueryItem(name: "duration", value: String(Int(duration.rounded()))),
        ]
        if !album.isEmpty {
            items.append(URLQueryItem(name: "album_name", value: album))
        }
        getComps.queryItems = items

        guard let url = getComps.url,
              let data = fetchURLDataSync(url.absoluteString),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let parsed = Self.extractLRCLibObject(json)
        return parsed.isEmpty ? nil : parsed
    }

    private func queryLRCLibSearch(
        params: [URLQueryItem],
        expectedTitle: String,
        expectedArtist: String,
        duration: Double
    ) -> [LyricLine]? {
        var searchComps = URLComponents(string: "https://lrclib.net/api/search")!
        searchComps.queryItems = params
        guard let url = searchComps.url,
              let data = fetchURLDataSync(url.absoluteString),
              let array = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]],
              !array.isEmpty else {
            return nil
        }

        let normExpectedTitle = Self.normalized(expectedTitle)
        let normExpectedArtist = Self.normalized(expectedArtist)

        let scored: [(obj: [String: Any], score: Double)] = array.compactMap { obj in
            let rTitle = Self.normalized(Self.stripZeroWidth(obj["trackName"] as? String ?? ""))
            let rArtist = Self.normalized(Self.stripZeroWidth(obj["artistName"] as? String ?? ""))
            let titleScore = Self.titleSimilarity(normExpectedTitle, rTitle)
            // Require meaningful title overlap so fuzzy queries never return an unrelated song.
            guard titleScore >= 0.45 else { return nil }

            var s = titleScore * 30.0
            let hasSynced = (obj["syncedLyrics"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            if hasSynced { s += 24.0 }
            if !normExpectedArtist.isEmpty {
                if rArtist == normExpectedArtist || rArtist.contains(normExpectedArtist) || normExpectedArtist.contains(rArtist) {
                    s += 18.0
                }
            }
            if let d = obj["duration"] as? Double, d > 1, duration > 1 {
                s -= min(12.0, abs(d - duration) / 6.0)
            }
            return (obj, s)
        }.sorted { $0.score > $1.score }

        for entry in scored {
            let parsed = Self.extractLRCLibObject(entry.obj)
            if !parsed.isEmpty { return parsed }
        }
        return nil
    }

    private func resolveITunesCanonicalTrack(
        title: String,
        artist: String
    ) -> (title: String, artist: String, album: String, duration: Double)? {
        let term = artist.isEmpty ? title : "\(title) \(artist)"
        var comps = URLComponents(string: "https://itunes.apple.com/search")!
        comps.queryItems = [
            URLQueryItem(name: "term", value: term),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "country", value: Locale.current.region?.identifier.lowercased() ?? "vn"),
            URLQueryItem(name: "limit", value: "5"),
        ]
        guard let url = comps.url,
              let data = fetchURLDataSync(url.absoluteString),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = json["results"] as? [[String: Any]] else {
            return nil
        }

        let normTitle = Self.normalized(title)
        let normArtist = Self.normalized(artist)

        var best: (title: String, artist: String, album: String, duration: Double, score: Double)?
        for item in results {
            guard let tName = item["trackName"] as? String,
                  let aName = item["artistName"] as? String else { continue }
            let sim = Self.titleSimilarity(normTitle, Self.normalized(tName))
            guard sim >= 0.45 else { continue }
            var score = sim * 20.0
            let normA = Self.normalized(aName)
            if !normArtist.isEmpty && (normA.contains(normArtist) || normArtist.contains(normA)) {
                score += 12.0
            }
            let dur = (item["trackTimeMillis"] as? Double ?? 0) / 1000.0
            let album = item["collectionName"] as? String ?? ""
            if best == nil || score > best!.score {
                best = (tName, aName, album, dur, score)
            }
        }
        return best.map { ($0.title, $0.artist, $0.album, $0.duration) }
    }

    private func fetchNetEaseLyricsSync(
        query: String,
        expectedTitle: String,
        expectedArtist: String,
        duration: Double
    ) -> [LyricLine]? {
        var comps = URLComponents(string: "https://music.163.com/api/search/get")!
        comps.queryItems = [
            URLQueryItem(name: "s", value: query),
            URLQueryItem(name: "type", value: "1"),
            URLQueryItem(name: "limit", value: "5"),
        ]
        guard let url = comps.url,
              let data = fetchURLDataSync(url.absoluteString, referer: "https://music.163.com/"),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let result = json["result"] as? [String: Any],
              let songs = result["songs"] as? [[String: Any]],
              !songs.isEmpty else {
            return nil
        }

        let normExpectedTitle = Self.normalized(expectedTitle)
        let normExpectedArtist = Self.normalized(expectedArtist)

        let ranked: [(id: Int, score: Double)] = songs.compactMap { song in
            guard let sid = song["id"] as? Int,
                  let name = song["name"] as? String else { return nil }
            let sim = Self.titleSimilarity(normExpectedTitle, Self.normalized(name))
            guard sim >= 0.45 else { return nil }
            var s = sim * 25.0
            if let artists = song["artists"] as? [[String: Any]], !normExpectedArtist.isEmpty {
                let names = artists.compactMap { $0["name"] as? String }.map(Self.normalized)
                if names.contains(where: { $0.contains(normExpectedArtist) || normExpectedArtist.contains($0) }) {
                    s += 15.0
                }
            }
            if let durMs = song["duration"] as? Double, durMs > 1000, duration > 1 {
                s -= min(10.0, abs(durMs / 1000.0 - duration) / 6.0)
            }
            return (sid, s)
        }.sorted { $0.score > $1.score }

        for candidate in ranked.prefix(2) {
            let lrcURL = "https://music.163.com/api/song/lyric?id=\(candidate.id)&lv=1"
            guard let lrcData = fetchURLDataSync(lrcURL, referer: "https://music.163.com/"),
                  let lrcJson = try? JSONSerialization.jsonObject(with: lrcData) as? [String: Any],
                  let lrcObj = lrcJson["lrc"] as? [String: Any],
                  let rawLRC = lrcObj["lyric"] as? String,
                  !rawLRC.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                continue
            }
            let parsed = Self.parseLyrics(rawLRC).filter { !Self.isNetEaseCreditLine($0.text) }
            if parsed.count >= 4 {
                return parsed.enumerated().map {
                    LyricLine(
                        id: $0.offset,
                        time: $0.element.time,
                        text: $0.element.text,
                        endTime: $0.element.endTime,
                        words: $0.element.words,
                        isInstrumental: $0.element.isInstrumental
                    )
                }
            }
        }
        return nil
    }

    private static func isNetEaseCreditLine(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        let prefixes = ["作词", "作曲", "编曲", "制作人", "混音", "母带", "录音", "和声", "吉他", "监制", "出品", "纯音乐"]
        return prefixes.contains { trimmed.hasPrefix($0) }
    }

    private static func titleSimilarity(_ a: String, _ b: String) -> Double {
        guard !a.isEmpty && !b.isEmpty else { return 0 }
        if a == b { return 1.0 }
        if a.contains(b) || b.contains(a) { return 0.90 }
        let tokensA = Set(a.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count >= 2 })
        let tokensB = Set(b.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count >= 2 })
        guard !tokensA.isEmpty && !tokensB.isEmpty else { return 0 }
        let overlap = Double(tokensA.intersection(tokensB).count)
        let denom = Double(min(tokensA.count, tokensB.count))
        return overlap / max(1, denom)
    }

    private static func extractLRCLibObject(_ json: [String: Any]) -> [LyricLine] {
        if let synced = json["syncedLyrics"] as? String, !synced.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let parsed = parseLyrics(synced)
            if !parsed.isEmpty { return parsed }
        }
        if let plain = json["plainLyrics"] as? String, !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return parseLyrics(plain)
        }
        return []
    }

    static func parseLyrics(_ raw: String) -> [LyricLine] {
        let rawLines = raw.components(separatedBy: .newlines)
        var offsetSeconds = 0.0
        var timedEntries: [(time: Double, text: String, words: [LyricWord], isBreak: Bool)] = []
        var plain: [String] = []

        let leadingTagPattern = /^\[(\d{1,2}):(\d{2})(?:[.:](\d{1,3}))?\]\s*/
        let offsetPattern = /^\[offset:\s*([+-]?\d+)\s*\]$/
        let metaPattern = /^\[[a-zA-Z]{2,8}:.*\]$/
        let inlineWordPattern = /<(\d{1,2}):(\d{2})(?:[.:](\d{1,3}))?>([^<]*)/

        func parseTime(_ m: Substring, _ s: Substring, _ fracSub: Substring?) -> Double {
            let minutes = Double(m) ?? 0
            let seconds = Double(s) ?? 0
            let fracStr = fracSub.map(String.init) ?? ""
            let frac: Double
            switch fracStr.count {
            case 1: frac = (Double(fracStr) ?? 0) / 10.0
            case 2: frac = (Double(fracStr) ?? 0) / 100.0
            case 3: frac = (Double(fracStr) ?? 0) / 1000.0
            default: frac = 0
            }
            return minutes * 60 + seconds + frac
        }

        for line in rawLines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }

            if let offsetMatch = trimmed.firstMatch(of: offsetPattern.ignoresCase()) {
                offsetSeconds = (Double(offsetMatch.1) ?? 0) / 1000.0
                continue
            }

            var remainder = trimmed[...]
            var timestamps: [Double] = []
            while let match = remainder.firstMatch(of: leadingTagPattern) {
                timestamps.append(parseTime(match.1, match.2, match.3))
                remainder = remainder[match.range.upperBound...]
            }

            if !timestamps.isEmpty {
                let rawBody = String(remainder).trimmingCharacters(in: .whitespaces)
                if rawBody.isEmpty {
                    for ts in timestamps {
                        timedEntries.append((max(0, ts + offsetSeconds), "", [], true))
                    }
                    continue
                }

                // Support Enhanced LRC word timestamps like <00:12.30>Hello <00:12.70>world
                let inlineMatches = rawBody.matches(of: inlineWordPattern)
                var parsedWords: [LyricWord] = []
                var cleanText = rawBody
                if !inlineMatches.isEmpty {
                    var combined = ""
                    for (wIdx, wm) in inlineMatches.enumerated() {
                        let wTime = max(0, parseTime(wm.1, wm.2, wm.3) + offsetSeconds)
                        let fragment = String(wm.4)
                        combined += fragment
                        let trimmedWord = fragment.trimmingCharacters(in: .whitespaces)
                        if !trimmedWord.isEmpty {
                            parsedWords.append(LyricWord(id: wIdx, time: wTime, text: trimmedWord))
                        }
                    }
                    let stripped = combined.trimmingCharacters(in: .whitespaces)
                    if !stripped.isEmpty {
                        cleanText = stripped
                    }
                }

                // Skip decorative instrumental markers like "♪" or "..." if standalone
                let isSymbolBreak = cleanText == "♪" || cleanText == "♫" || cleanText == "..." || cleanText == "…"
                for ts in timestamps {
                    let adjusted = max(0, ts + offsetSeconds)
                    // Only attach inline words when single timestamp (multi-tag chorus shares text)
                    let words = timestamps.count == 1 ? parsedWords : []
                    timedEntries.append((adjusted, isSymbolBreak ? "" : cleanText, words, isSymbolBreak))
                }
            } else if trimmed.firstMatch(of: metaPattern) != nil {
                continue
            } else {
                plain.append(trimmed)
            }
        }

        if !timedEntries.isEmpty {
            timedEntries.sort { a, b in
                if a.time != b.time { return a.time < b.time }
                return !a.isBreak && b.isBreak
            }

            var result: [LyricLine] = []
            for idx in timedEntries.indices {
                let entry = timedEntries[idx]
                if entry.isBreak {
                    // Cap the previous lyric line's endTime in-place (never pop/drop the line!).
                    if !result.isEmpty {
                        let last = result[result.count - 1]
                        let baseTime = last.time ?? entry.time
                        let cappedEnd = max(baseTime + 0.3, min(last.endTime ?? entry.time, entry.time))
                        result[result.count - 1] = LyricLine(
                            id: last.id,
                            time: last.time,
                            text: last.text,
                            endTime: cappedEnd,
                            words: last.words,
                            isInstrumental: last.isInstrumental
                        )
                    }
                    continue
                }
                let nextTime: Double? = (idx + 1 < timedEntries.count) ? timedEntries[idx + 1].time : nil
                let computedEnd: Double? = nextTime.map { max(entry.time + 0.3, $0) }
                result.append(
                    LyricLine(
                        id: result.count,
                        time: entry.time,
                        text: entry.text,
                        endTime: computedEnd,
                        words: entry.words,
                        isInstrumental: false
                    )
                )
            }
            if !result.isEmpty {
                return result
            }
        }
        return plain.enumerated().map { LyricLine(id: $0.offset, time: nil, text: $0.element) }
    }

    private static func normalized(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func fetchURLDataSync(_ urlString: String, referer: String? = nil) -> Data? {
        guard let url = URL(string: urlString), url.scheme == "https" || url.scheme == "http" else {
            return nil
        }
        final class DataBox: @unchecked Sendable {
            var data: Data?
        }
        let box = DataBox()
        let sem = DispatchSemaphore(value: 0)
        var req = URLRequest(url: url, timeoutInterval: 2.5)
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) NowPlaying/1.0", forHTTPHeaderField: "User-Agent")
        if let referer {
            req.setValue(referer, forHTTPHeaderField: "Referer")
        }
        URLSession.shared.dataTask(with: req) { data, response, _ in
            if let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) {
                box.data = data
            }
            sem.signal()
        }.resume()
        _ = sem.wait(timeout: .now() + 2.8)
        return box.data
    }

    // MARK: - Playback Commands (Native Apps + Browser DOM + System Media Keys)

    private func executeCommandSync(_ command: MediaCommand) {
        switch command {
        case .playPause(.music):
            _ = runScript("tell application \"Music\" to playpause")
        case .nextTrack(.music):
            _ = runScript("tell application \"Music\" to next track")
        case .previousTrack(.music):
            _ = runScript("tell application \"Music\" to previous track")
        case let .seek(.music, seconds):
            _ = runScript("tell application \"Music\" to set player position to \(seconds)")
        case let .setFavorite(.music, favorited):
            _ = runScript("tell application \"Music\" to set favorited of current track to \(favorited ? "true" : "false")")
        case let .playPlaylistIndex(.music, idx):
            _ = runScript("tell application \"Music\" to play track \(idx) of current playlist")

        case .playPause(.spotify):
            _ = runScript("tell application \"Spotify\" to playpause")
        case .nextTrack(.spotify):
            _ = runScript("tell application \"Spotify\" to next track")
        case .previousTrack(.spotify):
            _ = runScript("tell application \"Spotify\" to previous track")
        case let .seek(.spotify, seconds):
            _ = runScript("tell application \"Spotify\" to set player position to \(seconds)")

        case .playPause(.tv):
            _ = runScript("tell application \"TV\" to playpause")
        case .nextTrack(.tv):
            _ = runScript("tell application \"TV\" to next track")
        case .previousTrack(.tv):
            _ = runScript("tell application \"TV\" to previous track")
        case let .seek(.tv, seconds):
            _ = runScript("tell application \"TV\" to set player position to \(seconds)")

        case .playPause(.vlc):
            _ = runScript("tell application \"VLC\" to play")
        case .nextTrack(.vlc):
            _ = runScript("tell application \"VLC\" to next")
        case .previousTrack(.vlc):
            _ = runScript("tell application \"VLC\" to previous")
        case let .seek(.vlc, seconds):
            _ = runScript("tell application \"VLC\" to set current time to \(Int(seconds))")

        case .playPause(.quickTime):
            _ = runScript("tell application \"QuickTime Player\" to if (playing of document 1) then pause document 1 else play document 1")
        case let .seek(.quickTime, seconds):
            _ = runScript("tell application \"QuickTime Player\" to set current time of document 1 to \(seconds)")

        case let .playPause(src) where src.isBrowser:
            let js = "(function(){var b=document.querySelector('#play-pause-button,[data-testid=\"control-button-playpause\"],.playControl');if(b){b.click();return 'ok';}var els=Array.from(document.querySelectorAll('video,audio'));var v=els.find(function(e){return !e.paused&&e.readyState>0;})||els[0];if(v){if(v.paused)v.play();else v.pause();return 'ok';}return '';})()"
            if !runBrowserJS(src, js: js) {
                postSystemMediaKey(NX_KEYTYPE_PLAY)
            }
        case let .nextTrack(src) where src.isBrowser:
            let js = "(function(){var b=document.querySelector('.ytp-next-button,.next-button,[data-testid=\"control-button-skip-forward\"],.skipControl__next');if(b&&!b.disabled){b.click();return 'ok';}return '';})()"
            if !runBrowserJS(src, js: js) {
                // Apple keyboards emit NX_KEYTYPE_FAST (F9) for Next Track in macOS media routing.
                postSystemMediaKey(NX_KEYTYPE_FAST)
            }
        case let .previousTrack(src) where src.isBrowser:
            let js = "(function(){var v=document.querySelector('video,audio');if(v&&v.currentTime>3){v.currentTime=0;return 'ok';}var b=document.querySelector('.ytp-prev-button,.previous-button,[data-testid=\"control-button-skip-back\"],.skipControl__previous');if(b&&!b.disabled){b.click();return 'ok';}if(v){v.currentTime=0;return 'ok';}return '';})()"
            if !runBrowserJS(src, js: js) {
                // Apple keyboards emit NX_KEYTYPE_REWIND (F7) for Previous Track in macOS media routing.
                postSystemMediaKey(NX_KEYTYPE_REWIND)
            }
        case let .seek(src, seconds) where src.isBrowser:
            _ = runBrowserJS(src, js: "(function(){var v=document.querySelector('video,audio');if(v){v.currentTime=\(seconds);return 'ok';}return '';})()")

        case .playPause(.none):
            postSystemMediaKey(NX_KEYTYPE_PLAY)
        case .nextTrack(.none):
            postSystemMediaKey(NX_KEYTYPE_FAST)
        case .previousTrack(.none):
            postSystemMediaKey(NX_KEYTYPE_REWIND)

        default:
            break
        }
    }

    private func runBrowserJS(_ source: MediaSource, js: String) -> Bool {
        guard let ref = activeBrowserTabs[source], ref.jsAvailable else { return false }
        let escaped = js.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let script: String
        if ref.spec.isSafari {
            script = "tell application \"\(ref.spec.appName)\" to do JavaScript \"\(escaped)\" in tab \(ref.tabIndex) of window \(ref.windowIndex)"
        } else {
            script = "tell application \"\(ref.spec.appName)\" to execute tab \(ref.tabIndex) of window \(ref.windowIndex) javascript \"\(escaped)\""
        }
        let (desc, err) = runScriptWithError(script)
        return err == nil && desc?.stringValue == "ok"
    }

    private func postSystemMediaKey(_ keyCode: Int32) {
        if !AXIsProcessTrusted() && !didPromptAccessibility {
            didPromptAccessibility = true
            DispatchQueue.main.async {
                let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
                _ = AXIsProcessTrustedWithOptions(options)
            }
        }

        // Load public IOKit IOHIDPostEvent dynamically to avoid Swift deprecation warnings.
        typealias HIDPostFn = @convention(c) (
            io_connect_t,
            UInt32,
            IOGPoint,
            UnsafePointer<NXEventData>,
            UInt32,
            IOOptionBits,
            IOOptionBits
        ) -> kern_return_t

        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY),
              let sym = dlsym(handle, "IOHIDPostEvent") else {
            return
        }
        let hidPost = unsafeBitCast(sym, to: HIDPostFn.self)

        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(kIOHIDSystemClass))
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }

        var connect: io_connect_t = 0
        guard IOServiceOpen(service, mach_task_self_, UInt32(kIOHIDParamConnectType), &connect) == KERN_SUCCESS else {
            return
        }
        defer { IOServiceClose(connect) }

        func send(down: Bool) {
            var ev = NXEventData()
            ev.compound.subType = Int16(NX_SUBTYPE_AUX_CONTROL_BUTTONS)
            ev.compound.misc.L.0 = (keyCode << 16) | (down ? 0x0a00 : 0x0b00)
            _ = hidPost(connect, UInt32(NX_SYSDEFINED), IOGPoint(x: 0, y: 0), &ev, UInt32(kNXEventDataVersion), 0, 0)
        }

        send(down: true)
        usleep(15_000)
        send(down: false)
    }
}
