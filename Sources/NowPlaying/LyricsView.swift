import AppKit
import SwiftUI

// MARK: - Ambient Artwork Aura

private struct LyricsAmbientGlow: View {
    let palette: ArtworkPalette
    let time: Double
    let reduceMotion: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let isDark = scheme == .dark
        let t = reduceMotion ? 0 : time
        let dx1 = sin(t * 0.34) * 34
        let dy1 = cos(t * 0.27) * 20
        let dx2 = cos(t * 0.29 + 1.4) * 38
        let dy2 = sin(t * 0.23 + 0.8) * 22
        let breathe = 0.92 + 0.08 * sin(t * 0.65)
        let strength = isDark ? 1.0 : 0.72

        ZStack {
            Ellipse()
                .fill(palette.primary.opacity(0.28 * strength * breathe))
                .frame(width: 230, height: 150)
                .offset(x: -56 + dx1, y: -30 + dy1)
                .blur(radius: 42)

            Ellipse()
                .fill(palette.secondary.opacity(0.24 * strength * breathe))
                .frame(width: 220, height: 145)
                .offset(x: 68 + dx2, y: 24 + dy2)
                .blur(radius: 44)

            Circle()
                .fill(palette.accent.opacity(0.16 * strength * breathe))
                .frame(width: 130, height: 130)
                .offset(x: -12 - dx2 * 0.5, y: 42 - dy1 * 0.6)
                .blur(radius: 36)
        }
        .animation(.easeInOut(duration: 0.95), value: palette)
        .allowsHitTesting(false)
    }
}

// MARK: - Apple Music Breathing Instrumental Dots

private struct InstrumentalDotsView: View {
    let progress: Double
    let time: Double
    let reduceMotion: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let isDark = scheme == .dark
        let ink = isDark ? Color.white : Color.black
        let clamped = max(0, min(1, progress))
        let exitFade = clamped > 0.88 ? max(0, 1 - (clamped - 0.88) / 0.12) : 1.0
        let entryFade = clamped < 0.08 ? min(1, clamped / 0.08) : 1.0
        let overall = entryFade * exitFade

        HStack(spacing: 7) {
            ForEach(0..<3, id: \.self) { i in
                let segmentStart = Double(i) / 3.0
                let segmentEnd = Double(i + 1) / 3.0
                let fill = max(0, min(1, (clamped - segmentStart) / max(0.01, segmentEnd - segmentStart)))
                let breathe = reduceMotion ? 0 : sin(time * 3.1 - Double(i) * 0.72)
                let scale = 0.80 + 0.28 * fill + 0.07 * breathe
                let yBob = reduceMotion ? 0 : -1.4 * breathe * (0.4 + 0.6 * fill)
                let opacity = (0.28 + 0.72 * fill) * overall

                Circle()
                    .fill(ink.opacity(opacity))
                    .frame(width: 7.5, height: 7.5)
                    .shadow(
                        color: isDark ? .white.opacity(0.45 * fill * overall) : .black.opacity(0.14 * fill * overall),
                        radius: 5
                    )
                    .scaleEffect(scale * (0.65 + 0.35 * exitFade))
                    .offset(y: yBob)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 6)
    }
}

// MARK: - Unified Word Tokenization & Flow Layout (Zero Reflow Between Active & Inactive)

private enum LyricTypography {
    static let fontSize: CGFloat = 18.0
    static let lineSpacing: CGFloat = 2.5
    static let tracking: CGFloat = -0.2
    static let swiftUIFont = Font.system(size: fontSize, weight: .bold, design: .default)
    static let exactSpaceWidth: CGFloat = {
        let font = NSFont.systemFont(ofSize: fontSize, weight: .bold)
        let measured = (" " as NSString).size(withAttributes: [.font: font]).width
        return max(3.6, measured)
    }()

    static func isSpaceless(_ text: String) -> Bool {
        !text.contains(" ") && text.count > 6
    }

    static func splitTokens(_ text: String) -> [String] {
        if isSpaceless(text) {
            var chunks: [String] = []
            var current = ""
            for ch in text {
                current.append(ch)
                if current.count >= 2 {
                    chunks.append(current)
                    current = ""
                }
            }
            if !current.isEmpty { chunks.append(current) }
            return chunks
        }
        return text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
    }
}

private struct LyricWordFlowLayout: Layout {
    let wordSpacing: CGFloat
    let lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 306
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + wordSpacing + size.width > maxWidth {
                usedWidth = max(usedWidth, x)
                x = 0
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            if x > 0 { x += wordSpacing }
            x += size.width
            rowHeight = max(rowHeight, size.height)
        }
        usedWidth = max(usedWidth, x)
        return CGSize(width: min(maxWidth, usedWidth), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let maxWidth = bounds.width
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && (x - bounds.minX) + wordSpacing + size.width > maxWidth {
                x = bounds.minX
                y += rowHeight + lineSpacing
                rowHeight = 0
            }
            if x > bounds.minX { x += wordSpacing }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width
            rowHeight = max(rowHeight, size.height)
        }
    }
}

// MARK: - Word-by-Word Karaoke Glow & Static Word View

private struct TimedWordToken: Identifiable {
    let id: Int
    let text: String
    let start: Double
    let end: Double
}

private struct StaticLyricLineView: View {
    let text: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let ink = scheme == .dark ? Color.white : Color.black
        let spaceless = LyricTypography.isSpaceless(text)
        let spacing: CGFloat = spaceless ? 0 : LyricTypography.exactSpaceWidth
        let pieces = LyricTypography.splitTokens(text)

        LyricWordFlowLayout(wordSpacing: spacing, lineSpacing: LyricTypography.lineSpacing) {
            ForEach(Array(pieces.enumerated()), id: \.offset) { _, piece in
                Text(piece)
                    .font(LyricTypography.swiftUIFont)
                    .tracking(LyricTypography.tracking)
                    .foregroundStyle(ink)
            }
        }
    }
}

private struct ActiveLyricLineView: View {
    let line: LyricLine
    let lineStart: Double
    let vocalEnd: Double
    let liveTime: Double
    let reduceMotion: Bool
    let softened: Bool
    @Environment(\.colorScheme) private var scheme

    private var isSpacelessScript: Bool {
        LyricTypography.isSpaceless(line.text)
    }

    private var tokens: [TimedWordToken] {
        let safeEnd = max(lineStart + 0.35, vocalEnd)
        if !line.words.isEmpty {
            return line.words.enumerated().map { idx, word in
                let nextStart = (idx + 1 < line.words.count) ? line.words[idx + 1].time : safeEnd
                let end = max(word.time + 0.14, nextStart)
                return TimedWordToken(id: idx, text: word.text, start: word.time, end: end)
            }
        }

        let rawPieces = LyricTypography.splitTokens(line.text)
        guard !rawPieces.isEmpty else { return [] }
        let weights = rawPieces.map { Double(max(2, $0.count)) + 1.15 }
        let totalWeight = weights.reduce(0, +)
        let span = max(0.35, safeEnd - lineStart)

        var cursor = lineStart
        var built: [TimedWordToken] = []
        built.reserveCapacity(rawPieces.count)
        for (idx, piece) in rawPieces.enumerated() {
            let dur = span * (weights[idx] / max(1, totalWeight))
            built.append(TimedWordToken(id: idx, text: piece, start: cursor, end: cursor + dur))
            cursor += dur
        }
        return built
    }

    var body: some View {
        let spacing: CGFloat = isSpacelessScript ? 0 : LyricTypography.exactSpaceWidth
        let cachedTokens = tokens

        LyricWordFlowLayout(wordSpacing: spacing, lineSpacing: LyricTypography.lineSpacing) {
            ForEach(cachedTokens) { token in
                let progress = max(0, min(1, (liveTime - token.start) / max(0.08, token.end - token.start)))
                wordView(token.text, progress: progress)
            }
        }
        .opacity(softened ? 0.68 : 1.0)
    }

    @ViewBuilder
    private func wordView(_ text: String, progress: Double) -> some View {
        let isDark = scheme == .dark
        let ink = isDark ? Color.white : Color.black
        let baseOpacity = isDark ? 0.34 : 0.28
        if progress <= 0.001 {
            Text(text)
                .font(LyricTypography.swiftUIFont)
                .tracking(LyricTypography.tracking)
                .foregroundStyle(ink.opacity(baseOpacity))
        } else if progress >= 0.999 {
            let glow = softened ? 0.08 : 0.22
            Text(text)
                .font(LyricTypography.swiftUIFont)
                .tracking(LyricTypography.tracking)
                .foregroundStyle(ink)
                .shadow(color: isDark ? .white.opacity(glow) : .clear, radius: 5.5)
                .offset(y: reduceMotion ? 0 : -0.45)
        } else {
            let wave = sin(progress * .pi)
            let lift = reduceMotion ? 0 : (-1.65 * wave - 0.45 * progress)
            let glow = (0.48 * wave + 0.16 * progress) * (softened ? 0.5 : 1.0)

            Text(text)
                .font(LyricTypography.swiftUIFont)
                .tracking(LyricTypography.tracking)
                .foregroundStyle(ink.opacity(baseOpacity))
                .overlay {
                    Text(text)
                        .font(LyricTypography.swiftUIFont)
                        .tracking(LyricTypography.tracking)
                        .foregroundStyle(ink)
                        .mask {
                            GeometryReader { geo in
                                let w = max(1, geo.size.width)
                                let feather = min(14, max(6, w * 0.32))
                                let edge = -feather * 0.5 + (w + feather) * progress
                                let s1 = max(0, min(1, (edge - feather * 0.5) / w))
                                let s2 = max(s1, min(1, (edge + feather * 0.5) / w))
                                LinearGradient(
                                    stops: [
                                        .init(color: .white, location: 0),
                                        .init(color: .white, location: s1),
                                        .init(color: .clear, location: s2),
                                        .init(color: .clear, location: 1),
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            }
                        }
                }
                .shadow(color: isDark ? .white.opacity(glow) : .clear, radius: 7)
                .scaleEffect(reduceMotion ? 1.0 : (1.0 + 0.018 * wave))
                .offset(y: lift)
        }
    }
}

// MARK: - Explicit 60Hz Critically-Damped Spring Physics Engine (Apple Music Cascade)

@MainActor
private final class LyricsSpringEngine {
    struct RowState {
        var offset: Double
        var velocity: Double
        var targetOffset: Double
        var delayUntil: TimeInterval
        var blur: Double
        var opacity: Double
        var scale: Double
    }

    private var songID: String = ""
    private var lastFrameTime: TimeInterval?
    private var rows: [Int: RowState] = [:]
    private(set) var isSettled = true

    func reset() {
        songID = ""
        lastFrameTime = nil
        rows.removeAll()
        isSettled = true
    }

    func step(
        now: TimeInterval,
        songID: String,
        lineCount: Int,
        activeIndex: Int?,
        isSynced: Bool,
        isBrowsing: Bool,
        hoveredIndex: Int?,
        reduceMotion: Bool,
        targetOffsetForIndex: (Int) -> Double
    ) -> [RowState] {
        let isNewSong = self.songID != songID || rows.count != lineCount
        if isNewSong {
            self.songID = songID
            self.rows.removeAll(keepingCapacity: true)
            self.lastFrameTime = now
        }

        let dt: Double
        if let prev = lastFrameTime {
            dt = max(1.0 / 240.0, min(1.0 / 20.0, now - prev))
        } else {
            dt = 1.0 / 60.0
        }
        lastFrameTime = now

        var result: [RowState] = []
        result.reserveCapacity(lineCount)
        var anyMoving = false

        let anchor = activeIndex ?? -1

        for idx in 0..<lineCount {
            let targetOffset = targetOffsetForIndex(idx)
            let isActive = isSynced && activeIndex == idx
            let isHovered = hoveredIndex == idx
            let signedDistance = isSynced ? (idx - anchor) : 0

            let targetBlur: Double = {
                guard isSynced, !reduceMotion else { return 0 }
                if isBrowsing || isHovered || isActive { return 0 }
                let d = abs(signedDistance)
                switch d {
                case 0: return 0
                case 1: return signedDistance < 0 ? 1.95 : 1.25
                case 2: return signedDistance < 0 ? 3.15 : 2.45
                default: return min(4.8, 2.1 + Double(d) * 0.78)
                }
            }()

            let targetOpacity: Double = {
                if !isSynced { return isHovered ? 0.96 : 0.78 }
                if isActive { return 1.0 }
                if isHovered { return 0.94 }
                if isBrowsing { return 0.68 }
                let d = abs(signedDistance)
                switch d {
                case 1: return signedDistance < 0 ? 0.27 : 0.44
                case 2: return signedDistance < 0 ? 0.16 : 0.27
                default: return signedDistance < 0 ? 0.11 : 0.16
                }
            }()

            let targetScale: Double = {
                guard isSynced, !reduceMotion else { return 1.0 }
                if isActive { return 1.0 }
                if isHovered { return 0.975 }
                if isBrowsing { return 0.95 }
                switch abs(signedDistance) {
                case 1: return 0.94
                case 2: return 0.91
                default: return 0.89
                }
            }()

            var state: RowState
            if let existing = rows[idx], !isNewSong {
                state = existing
            } else {
                // First frame of a song: start cleanly in place with zero initial fly-in.
                state = RowState(
                    offset: targetOffset,
                    velocity: 0,
                    targetOffset: targetOffset,
                    delayUntil: now,
                    blur: targetBlur,
                    opacity: targetOpacity,
                    scale: targetScale
                )
            }

            // Detect a new target offset and assign collision-free Apple Music cascade delay.
            if abs(targetOffset - state.targetOffset) > 0.5 {
                let movingUp = targetOffset < state.offset
                state.targetOffset = targetOffset
                if reduceMotion {
                    state.offset = targetOffset
                    state.velocity = 0
                    state.delayUntil = now
                } else if isBrowsing {
                    state.delayUntil = now
                } else {
                    let delta = idx - anchor
                    let delay: Double
                    if movingUp {
                        // Outgoing lines (delta < 0) start FIRST (delay 0) to clear space,
                        // then active (delta == 0) and upcoming lines ripple upward behind them.
                        if delta < 0 {
                            delay = 0
                        } else {
                            delay = min(0.24, 0.032 + Double(delta) * 0.036)
                        }
                    } else {
                        // Moving down (seeking earlier): lower lines clear space first.
                        if delta > 0 {
                            delay = 0
                        } else {
                            delay = min(0.22, 0.030 + Double(-delta) * 0.034)
                        }
                    }
                    state.delayUntil = now + delay
                }
            }

            // Integrate critically-damped spring for smooth Apple Music glide (rate 8.2 ≈ 0.62s settle).
            if reduceMotion {
                state.offset = targetOffset
                state.velocity = 0
                state.blur = targetBlur
                state.opacity = targetOpacity
                state.scale = targetScale
            } else {
                if now >= state.delayUntil {
                    let rate = isBrowsing ? 28.0 : 8.2
                    let distance = state.offset - state.targetOffset
                    let slope = state.velocity + rate * distance
                    let decay = exp(-rate * dt)
                    state.offset = state.targetOffset + (distance + slope * dt) * decay
                    state.velocity = (state.velocity - rate * slope * dt) * decay
                    if abs(state.offset - state.targetOffset) < 0.08 && abs(state.velocity) < 0.4 {
                        state.offset = state.targetOffset
                        state.velocity = 0
                    } else {
                        anyMoving = true
                    }
                } else {
                    anyMoving = true
                }

                // Smooth exponential interpolation for blur, opacity, and scale.
                let focusAlpha = 1.0 - exp(-9.5 * dt)
                state.blur += (targetBlur - state.blur) * focusAlpha
                state.opacity += (targetOpacity - state.opacity) * focusAlpha
                state.scale += (targetScale - state.scale) * focusAlpha

                if abs(state.blur - targetBlur) < 0.015 { state.blur = targetBlur } else { anyMoving = true }
                if abs(state.opacity - targetOpacity) < 0.004 { state.opacity = targetOpacity } else { anyMoving = true }
                if abs(state.scale - targetScale) < 0.0008 { state.scale = targetScale } else { anyMoving = true }
            }

            rows[idx] = state
            result.append(state)
        }

        isSettled = !anyMoving
        return result
    }
}

// MARK: - Single Lyric Row (Driven Directly by 60Hz Spring State)

private struct AppleMusicLyricRow: View {
    let line: LyricLine
    let isActive: Bool
    let isHovered: Bool
    let isNearViewport: Bool
    let liveTime: Double
    let vocalEnd: Double
    let inInterludeAfterLine: Bool
    let blurRadius: CGFloat
    let rowOpacity: Double
    let rowScale: CGFloat
    let reduceMotion: Bool
    let onTap: () -> Void
    let onHoverChanged: (Bool) -> Void

    @Environment(\.colorScheme) private var scheme
    @State private var isPressed = false

    var body: some View {
        let isDark = scheme == .dark
        let ink = isDark ? Color.white : Color.black
        let pressScale: CGFloat = isPressed && !reduceMotion ? 0.965 : 1.0

        Group {
            if isActive, let start = line.time {
                ActiveLyricLineView(
                    line: line,
                    lineStart: start,
                    vocalEnd: vocalEnd,
                    liveTime: liveTime,
                    reduceMotion: reduceMotion,
                    softened: inInterludeAfterLine
                )
            } else {
                StaticLyricLineView(text: line.text)
            }
        }
        .opacity(rowOpacity)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(ink.opacity(isPressed ? 0.13 : (isHovered && line.time != nil ? 0.08 : 0)))
        }
        .overlay(alignment: .bottomTrailing) {
            if isHovered, let t = line.time {
                Text(clockText(Int(t.rounded())))
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(ink.opacity(0.78))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        isDark ? Color.black.opacity(0.42) : Color.white.opacity(0.74),
                        in: Capsule()
                    )
                    .overlay {
                        Capsule().strokeBorder(ink.opacity(0.14), lineWidth: 0.5)
                    }
                    .padding(.trailing, 6)
                    .padding(.bottom, 4)
                    .allowsHitTesting(false)
            }
        }
        .scaleEffect(rowScale * pressScale, anchor: .leading)
        .blur(radius: isNearViewport ? blurRadius : 0)
        .contentShape(Rectangle())
        .onHover { hovering in
            onHoverChanged(hovering)
        }
        .onTapGesture {
            guard line.time != nil else { return }
            if !reduceMotion {
                withAnimation(.easeOut(duration: 0.08)) { isPressed = true }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(100))
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.72)) { isPressed = false }
                }
            }
            onTap()
        }
    }
}

// MARK: - Apple Music Lyrics Stage (60Hz Frame-Locked Physics Engine)

struct AppleMusicLyricsView: View {
    let scene: NowPlayingScene

    private struct InterludeState {
        let afterIndex: Int
        let progress: Double
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var engine = LyricsSpringEngine()
    @State private var rowHeights: [Int: CGFloat] = [:]
    @State private var hoveredIndex: Int?
    @State private var isBrowsing = false
    @State private var manualScrollY: CGFloat = 0
    @State private var browseResumeTask: Task<Void, Never>?
    @State private var startedAt = Date.now
    @State private var wakeUntil = Date.distantPast

    private static let viewportHeight: CGFloat = 216
    private static let horizontalInset: CGFloat = 12
    private static let textColumnWidth: CGFloat = PlayerLayout.width - 44 // 350 - 2*(12+10)
    private static let rowSpacing: CGFloat = 8
    private static let focalY: CGFloat = 46
    private static let measureFont = NSFont.systemFont(ofSize: LyricTypography.fontSize, weight: .bold)

    var body: some View {
        let player = scene.player
        let song = player.song
        let lines = song.lines
        let isSynced = player.hasSyncedLyrics
        let visible = scene.expansion > 0.05 && scene.reveal > 0.05
        let awake = Date() < wakeUntil
        let shouldTick = visible && (player.playing || player.scrubbing || isBrowsing || hoveredIndex != nil || awake || !engine.isSettled)

        TimelineView(.animation(minimumInterval: 1 / 60, paused: !shouldTick)) { timeline in
            let ambientTime = max(0, timeline.date.timeIntervalSince(startedAt))
            let liveTime = player.livePlaybackTime(at: timeline.date)

            ZStack {
                LyricsAmbientGlow(
                    palette: player.currentPalette,
                    time: ambientTime,
                    reduceMotion: reduceMotion
                )
                .frame(width: PlayerLayout.width, height: Self.viewportHeight)
                .clipped()
                .mask {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0),
                            .init(color: .black, location: 0.18),
                            .init(color: .black, location: 0.88),
                            .init(color: .clear, location: 1.0),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }

                if lines.isEmpty {
                    emptyState
                } else {
                    lyricsStage(
                        songID: song.id,
                        lines: lines,
                        isSynced: isSynced,
                        now: timeline.date.timeIntervalSinceReferenceDate,
                        liveTime: liveTime,
                        songDuration: player.duration
                    )
                }
            }
        }
        .frame(width: PlayerLayout.width, height: Self.viewportHeight)
        .clipped()
        .onChange(of: song.id) { _, _ in
            resetForNewSong()
        }
        .onChange(of: player.elapsed) { _, _ in
            if !player.playing { wakeUntil = Date().addingTimeInterval(1.2) }
        }
        .onAppear {
            installScrollHandler()
        }
        .onDisappear {
            scene.handleLyricsScroll = nil
            browseResumeTask?.cancel()
            browseResumeTask = nil
        }
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "quote.bubble")
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(Color.primary.opacity(0.35))
            Text("Lyrics Unavailable")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(Color.primary.opacity(0.60))
            Text("Time-synced lyrics will appear here when available")
                .font(.system(size: 11))
                .foregroundStyle(Color.primary.opacity(0.38))
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 28)
    }

    // MARK: - Physics-Driven Lyrics Stage

    @ViewBuilder
    private func lyricsStage(
        songID: String,
        lines: [LyricLine],
        isSynced: Bool,
        now: TimeInterval,
        liveTime: Double,
        songDuration: Double
    ) -> some View {
        let player = scene.player
        let activeIndex = player.activeLyricIndex(at: liveTime)
        let introState = introInterludeState(lines: lines, liveTime: liveTime)
        let midInterlude = activeIndex.flatMap { idx in
            midSongInterludeState(lines: lines, activeIndex: idx, liveTime: liveTime, songDuration: songDuration)
        }
        let showIntro = isSynced && introState != nil && !isBrowsing

        let heights = lines.map { resolvedRowHeight(for: $0) }
        let naturalYs = computeNaturalYs(heights: heights)
        let focalY = Self.focalY

        let autoScrollY: CGFloat = {
            guard isSynced else { return 0 }
            if showIntro {
                return -(focalY + 34)
            }
            guard let activeIndex, activeIndex < naturalYs.count else { return -focalY }
            let extraShift: CGFloat = midInterlude != nil ? 10 : 0
            return naturalYs[activeIndex] - focalY + extraShift
        }()

        let targetScrollY = isBrowsing ? manualScrollY : autoScrollY

        let rowStates = engine.step(
            now: now,
            songID: songID,
            lineCount: lines.count,
            activeIndex: activeIndex,
            isSynced: isSynced,
            isBrowsing: isBrowsing,
            hoveredIndex: hoveredIndex,
            reduceMotion: reduceMotion
        ) { idx in
            let interludePush: CGFloat = {
                guard !isBrowsing, let interlude = midInterlude, idx > interlude.afterIndex else { return 0 }
                return 34
            }()
            return Double(-targetScrollY + interludePush)
        }

        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: Self.rowSpacing) {
                ForEach(Array(lines.enumerated()), id: \.element.id) { idx, line in
                    let state = rowStates[idx]
                    let visualTop = naturalYs[idx] + CGFloat(state.offset)
                    let visualBottom = visualTop + heights[idx]
                    let isNear = visualBottom > -140 && visualTop < (Self.viewportHeight + 140)
                    let isInteractive = visualTop >= -4 && visualBottom <= (Self.viewportHeight + 14)
                    let vocalEnd = estimatedVocalEnd(lines: lines, index: idx, songDuration: songDuration)
                    let inInterludeAfter = midInterlude?.afterIndex == idx

                    AppleMusicLyricRow(
                        line: line,
                        isActive: isSynced && activeIndex == idx,
                        isHovered: isInteractive && hoveredIndex == idx,
                        isNearViewport: isNear,
                        liveTime: liveTime,
                        vocalEnd: vocalEnd,
                        inInterludeAfterLine: inInterludeAfter,
                        blurRadius: CGFloat(state.blur),
                        rowOpacity: state.opacity,
                        rowScale: CGFloat(state.scale),
                        reduceMotion: reduceMotion,
                        onTap: {
                            guard isInteractive, let t = line.time else { return }
                            exitBrowseMode()
                            scene.player.seek(to: t)
                            scene.player.commitSeek()
                        },
                        onHoverChanged: { hovering in
                            if hovering && isInteractive {
                                hoveredIndex = idx
                            } else if hoveredIndex == idx {
                                hoveredIndex = nil
                            }
                        }
                    )
                    .allowsHitTesting(isInteractive)
                    .padding(.horizontal, Self.horizontalInset)
                    .background {
                        GeometryReader { geo in
                            Color.clear
                                .onAppear { updateRowHeight(geo.size.height, for: line.id) }
                                .onChange(of: geo.size.height) { _, newHeight in
                                    updateRowHeight(newHeight, for: line.id)
                                }
                        }
                    }
                    .offset(y: CGFloat(state.offset))
                }
            }
            .fixedSize(horizontal: false, vertical: true)

            // Song Intro Breathing Dots positioned cleanly above line 0.
            if let intro = introState, !isBrowsing {
                InstrumentalDotsView(
                    progress: intro.progress,
                    time: liveTime,
                    reduceMotion: reduceMotion
                )
                .padding(.horizontal, Self.horizontalInset + 10)
                .offset(y: focalY - 2)
            }

            // Mid-song Instrumental Interlude Dots tracking afterIndex's live spring position.
            if let interlude = midInterlude, !isBrowsing, interlude.afterIndex < naturalYs.count {
                let anchorOffset = CGFloat(rowStates[interlude.afterIndex].offset)
                let dotsY = naturalYs[interlude.afterIndex] + heights[interlude.afterIndex] + anchorOffset + 10
                InstrumentalDotsView(
                    progress: interlude.progress,
                    time: liveTime,
                    reduceMotion: reduceMotion
                )
                .padding(.horizontal, Self.horizontalInset + 10)
                .offset(y: dotsY)
            }
        }
        .frame(width: PlayerLayout.width, height: Self.viewportHeight, alignment: .topLeading)
        .clipShape(Rectangle())
        .contentShape(Rectangle())
        .mask {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: .black, location: 0.13),
                    .init(color: .black, location: 0.79),
                    .init(color: .clear, location: 1.0),
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .overlay(alignment: .bottomTrailing) {
            if isSynced && isBrowsing && abs(manualScrollY - autoScrollY) > 22 {
                Button {
                    exitBrowseMode()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "waveform")
                            .font(.system(size: 10, weight: .semibold))
                        Text("Sync")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(Color.primary.opacity(0.92))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay {
                        Capsule().strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.5)
                    }
                }
                .buttonStyle(.plain)
                .padding(.trailing, 16)
                .padding(.bottom, 10)
            }
        }
    }

    // MARK: - Timing & Height Helpers

    private func estimatedVocalEnd(lines: [LyricLine], index: Int, songDuration: Double) -> Double {
        let line = lines[index]
        guard let start = line.time else { return songDuration }
        let nextLineStart = (index + 1 < lines.count) ? (lines[index + 1].time ?? songDuration) : songDuration
        let explicitEnd = line.endTime.map { min($0, nextLineStart) } ?? nextLineStart
        let slot = max(0.4, explicitEnd - start)
        if !line.words.isEmpty, let lastWord = line.words.last {
            return min(explicitEnd, max(lastWord.time + 0.45, start + 0.5))
        }
        let natural = max(1.35, min(Double(line.text.count) * 0.088 + 0.65, 7.2))
        if slot > natural + 2.8 {
            return start + natural
        }
        return max(start + 0.4, explicitEnd - 0.06)
    }

    private func introInterludeState(lines: [LyricLine], liveTime: Double) -> InterludeState? {
        guard let firstTime = lines.first?.time, firstTime >= 2.2 else { return nil }
        guard liveTime < firstTime - 0.14 else { return nil }
        return InterludeState(afterIndex: -1, progress: max(0, min(1, liveTime / firstTime)))
    }

    private func midSongInterludeState(
        lines: [LyricLine],
        activeIndex: Int,
        liveTime: Double,
        songDuration: Double
    ) -> InterludeState? {
        guard activeIndex + 1 < lines.count,
              let nextStart = lines[activeIndex + 1].time else {
            return nil
        }
        let vocalEnd = estimatedVocalEnd(lines: lines, index: activeIndex, songDuration: songDuration)
        let gapStart = vocalEnd + 0.45
        let gapEnd = nextStart - 0.14
        guard gapEnd - gapStart >= 3.2 else { return nil }
        guard liveTime >= gapStart && liveTime < gapEnd else { return nil }
        let progress = (liveTime - gapStart) / max(0.1, gapEnd - gapStart)
        return InterludeState(afterIndex: activeIndex, progress: max(0, min(1, progress)))
    }

    private func resolvedRowHeight(for line: LyricLine) -> CGFloat {
        if let measured = rowHeights[line.id], measured > 10 {
            return measured
        }
        let attrs: [NSAttributedString.Key: Any] = [.font: Self.measureFont]
        let rect = (line.text as NSString).boundingRect(
            with: CGSize(width: Self.textColumnWidth, height: 400),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attrs
        )
        let approxLines = max(1, ceil(rect.height / 21.5))
        return ceil(rect.height + (approxLines - 1) * LyricTypography.lineSpacing) + 12
    }

    private func updateRowHeight(_ height: CGFloat, for id: Int) {
        guard height > 10 else { return }
        if let existing = rowHeights[id], abs(existing - height) < 0.5 { return }
        rowHeights[id] = height
    }

    private func computeNaturalYs(heights: [CGFloat]) -> [CGFloat] {
        var result: [CGFloat] = []
        result.reserveCapacity(heights.count)
        var y: CGFloat = 0
        for h in heights {
            result.append(y)
            y += h + Self.rowSpacing
        }
        return result
    }

    // MARK: - Manual Trackpad / Wheel Browsing

    private func installScrollHandler() {
        scene.handleLyricsScroll = { deltaY, phase, momentumPhase in
            let lines = scene.player.song.lines
            guard !lines.isEmpty else { return false }

            let heights = lines.map { resolvedRowHeight(for: $0) }
            let naturalYs = computeNaturalYs(heights: heights)
            let totalHeight = (naturalYs.last ?? 0) + (heights.last ?? 0)
            let focalY = Self.focalY
            let minY: CGFloat = scene.player.hasSyncedLyrics ? -focalY * 0.65 : -8
            let maxY: CGFloat = max(minY, totalHeight - Self.viewportHeight * 0.68)

            if !isBrowsing {
                let liveTime = scene.player.livePlaybackTime(at: Date())
                if scene.player.hasSyncedLyrics,
                   let active = scene.player.activeLyricIndex(at: liveTime),
                   active < naturalYs.count {
                    manualScrollY = naturalYs[active] - focalY
                } else {
                    manualScrollY = max(minY, min(maxY, manualScrollY))
                }
                isBrowsing = true
            }

            var proposed = manualScrollY - CGFloat(deltaY)
            if proposed < minY {
                proposed = minY - (minY - proposed) * 0.22
            } else if proposed > maxY {
                proposed = maxY + (proposed - maxY) * 0.22
            }
            manualScrollY = proposed

            if phase.contains(.ended) || momentumPhase.contains(.ended) || phase.contains(.cancelled) {
                let clamped = max(minY, min(maxY, manualScrollY))
                manualScrollY = clamped
            }

            if scene.player.hasSyncedLyrics {
                scheduleBrowseResume()
            }
            return true
        }
    }

    private func scheduleBrowseResume() {
        browseResumeTask?.cancel()
        browseResumeTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(3.4))
            guard !Task.isCancelled else { return }
            exitBrowseMode()
        }
    }

    private func exitBrowseMode() {
        browseResumeTask?.cancel()
        browseResumeTask = nil
        isBrowsing = false
        wakeUntil = Date().addingTimeInterval(1.2)
    }

    private func resetForNewSong() {
        engine.reset()
        rowHeights.removeAll()
        hoveredIndex = nil
        manualScrollY = 0
        exitBrowseMode()
    }
}
