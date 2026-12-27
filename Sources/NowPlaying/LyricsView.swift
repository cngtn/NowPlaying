import AppKit
import SwiftUI

// MARK: - Ambient Artwork Aura

private struct LyricsAmbientGlow: View {
    let palette: ArtworkPalette
    let playing: Bool
    let reduceMotion: Bool
    @State private var startedAt = Date.now

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 24, paused: !playing || reduceMotion)) { timeline in
            let t = reduceMotion ? 0 : timeline.date.timeIntervalSince(startedAt)
            let dx1 = sin(t * 0.34) * 34
            let dy1 = cos(t * 0.27) * 20
            let dx2 = cos(t * 0.29 + 1.4) * 38
            let dy2 = sin(t * 0.23 + 0.8) * 22
            let breathe = 0.92 + 0.08 * sin(t * 0.65)

            ZStack {
                Ellipse()
                    .fill(palette.primary.opacity(0.28 * breathe))
                    .frame(width: 230, height: 150)
                    .offset(x: -56 + dx1, y: -30 + dy1)
                    .blur(radius: 42)

                Ellipse()
                    .fill(palette.secondary.opacity(0.24 * breathe))
                    .frame(width: 220, height: 145)
                    .offset(x: 68 + dx2, y: 24 + dy2)
                    .blur(radius: 44)

                Circle()
                    .fill(palette.accent.opacity(0.16 * breathe))
                    .frame(width: 130, height: 130)
                    .offset(x: -12 - dx2 * 0.5, y: 42 - dy1 * 0.6)
                    .blur(radius: 36)
            }
            .animation(.easeInOut(duration: 0.95), value: palette)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Apple Music Breathing Instrumental Dots

private struct InstrumentalDotsView: View {
    let progress: Double
    let time: Double
    let reduceMotion: Bool

    var body: some View {
        let clamped = max(0, min(1, progress))
        // Gently shrink out right before vocals return.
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
                    .fill(.white.opacity(opacity))
                    .frame(width: 7.5, height: 7.5)
                    .shadow(color: .white.opacity(0.45 * fill * overall), radius: 5)
                    .scaleEffect(scale * (0.65 + 0.35 * exitFade))
                    .offset(y: yBob)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 6)
    }
}

// MARK: - Word Flow Layout for Active-Line Progressive Illumination

private struct LyricWordFlowLayout: Layout {
    let wordSpacing: CGFloat
    let lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? 310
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

// MARK: - Active Line Word-by-Word Karaoke Glow & Float

private struct TimedWordToken: Identifiable {
    let id: Int
    let text: String
    let start: Double
    let end: Double
}

private struct ActiveLyricLineView: View {
    let line: LyricLine
    let lineStart: Double
    let vocalEnd: Double
    let liveTime: Double
    let fontSize: CGFloat
    let reduceMotion: Bool
    let softened: Bool

    private var isSpacelessScript: Bool {
        !line.text.contains(" ") && line.text.count > 6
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

        let rawPieces: [String]
        if isSpacelessScript {
            var chunks: [String] = []
            var current = ""
            for ch in line.text {
                current.append(ch)
                if current.count >= 2 {
                    chunks.append(current)
                    current = ""
                }
            }
            if !current.isEmpty { chunks.append(current) }
            rawPieces = chunks
        } else {
            rawPieces = line.text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        }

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
        let spacing: CGFloat = isSpacelessScript ? 0 : 4.8
        let font = Font.system(size: fontSize, weight: .bold, design: .default)

        LyricWordFlowLayout(wordSpacing: spacing, lineSpacing: 2.5) {
            ForEach(tokens) { token in
                let progress = max(0, min(1, (liveTime - token.start) / max(0.08, token.end - token.start)))
                wordView(token.text, progress: progress, font: font)
            }
        }
        .opacity(softened ? 0.68 : 1.0)
    }

    @ViewBuilder
    private func wordView(_ text: String, progress: Double, font: Font) -> some View {
        let baseOpacity = 0.34
        if progress <= 0.001 {
            Text(text)
                .font(font)
                .tracking(-0.2)
                .foregroundStyle(.white.opacity(baseOpacity))
        } else if progress >= 0.999 {
            let glow = softened ? 0.08 : 0.22
            Text(text)
                .font(font)
                .tracking(-0.2)
                .foregroundStyle(.white)
                .shadow(color: .white.opacity(glow), radius: 5.5)
                .offset(y: reduceMotion ? 0 : -0.45)
        } else {
            let wave = sin(progress * .pi)
            let lift = reduceMotion ? 0 : (-1.65 * wave - 0.45 * progress)
            let glow = (0.48 * wave + 0.16 * progress) * (softened ? 0.5 : 1.0)

            Text(text)
                .font(font)
                .tracking(-0.2)
                .foregroundStyle(.white.opacity(baseOpacity))
                .overlay {
                    Text(text)
                        .font(font)
                        .tracking(-0.2)
                        .foregroundStyle(.white)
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
                .shadow(color: .white.opacity(glow), radius: 7)
                .scaleEffect(reduceMotion ? 1.0 : (1.0 + 0.02 * wave))
                .offset(y: lift)
        }
    }
}

// MARK: - Single Lyric Row (Optical Depth-of-Field Blur + Hover + Tactile Seek)

private struct AppleMusicLyricRow: View {
    let line: LyricLine
    let index: Int
    let activeIndex: Int?
    let isSynced: Bool
    let isBrowsing: Bool
    let isHovered: Bool
    let liveTime: Double
    let vocalEnd: Double
    let inInterludeAfterLine: Bool
    let reduceMotion: Bool
    let onTap: () -> Void
    let onHoverChanged: (Bool) -> Void

    @State private var isPressed = false

    private static let fontSize: CGFloat = 18.0

    private var isActive: Bool {
        isSynced && activeIndex == index
    }

    private var signedDistance: Int {
        guard isSynced else { return 0 }
        // During song intro (activeIndex == nil), treat focal anchor as -1
        // so line 0 sits softly poised (+1) right below the breathing intro dots.
        let anchor = activeIndex ?? -1
        return index - anchor
    }

    private var blurRadius: CGFloat {
        guard isSynced, !reduceMotion else { return 0 }
        if isBrowsing || isHovered || isActive { return 0 }
        let d = abs(signedDistance)
        switch d {
        case 0: return 0
        case 1: return signedDistance < 0 ? 1.95 : 1.25
        case 2: return signedDistance < 0 ? 3.15 : 2.45
        default: return min(4.8, 2.1 + CGFloat(d) * 0.78)
        }
    }

    private var textOpacity: Double {
        if !isSynced {
            return isHovered ? 0.96 : 0.78
        }
        if isActive { return 1.0 }
        if isHovered { return 0.94 }
        if isBrowsing { return 0.68 }
        let d = abs(signedDistance)
        switch d {
        case 1: return signedDistance < 0 ? 0.27 : 0.44
        case 2: return signedDistance < 0 ? 0.16 : 0.27
        default: return signedDistance < 0 ? 0.11 : 0.16
        }
    }

    private var scaleFactor: CGFloat {
        guard isSynced, !reduceMotion else { return isPressed ? 0.97 : 1.0 }
        let base: CGFloat
        if isActive {
            base = 1.0
        } else if isHovered {
            base = 0.975
        } else if isBrowsing {
            base = 0.95
        } else {
            switch abs(signedDistance) {
            case 1: base = 0.935
            case 2: base = 0.905
            default: base = 0.885
            }
        }
        return isPressed ? base * 0.965 : base
    }

    var body: some View {
        let focusAnim: Animation? = reduceMotion ? nil : .spring(response: 0.46, dampingFraction: 0.84)

        Group {
            if isActive, let start = line.time {
                ActiveLyricLineView(
                    line: line,
                    lineStart: start,
                    vocalEnd: vocalEnd,
                    liveTime: liveTime,
                    fontSize: Self.fontSize,
                    reduceMotion: reduceMotion,
                    softened: inInterludeAfterLine
                )
            } else {
                Text(line.text)
                    .font(.system(size: Self.fontSize, weight: .bold, design: .default))
                    .tracking(-0.2)
                    .lineSpacing(2.5)
                    .foregroundStyle(.white.opacity(textOpacity))
                    .multilineTextAlignment(.leading)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(.white.opacity(isPressed ? 0.13 : (isHovered && line.time != nil ? 0.08 : 0)))
        }
        .overlay(alignment: .bottomTrailing) {
            if isHovered, let t = line.time {
                Text(clockText(Int(t.rounded())))
                    .font(.system(size: 10, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.72))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.black.opacity(0.42), in: Capsule())
                    .overlay {
                        Capsule().strokeBorder(.white.opacity(0.14), lineWidth: 0.5)
                    }
                    .padding(.trailing, 6)
                    .padding(.bottom, 4)
                    .allowsHitTesting(false)
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
        }
        .scaleEffect(scaleFactor, anchor: .leading)
        .blur(radius: blurRadius)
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
        .animation(focusAnim, value: blurRadius)
        .animation(focusAnim, value: textOpacity)
        .animation(reduceMotion ? nil : .spring(response: 0.44, dampingFraction: 0.78), value: scaleFactor)
        .animation(.easeOut(duration: 0.16), value: isHovered)
    }
}

// MARK: - Apple Music Lyrics Stage

struct AppleMusicLyricsView: View {
    let scene: NowPlayingScene

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var measuredHeights: [Int: CGFloat] = [:]
    @State private var hoveredID: Int?
    @State private var isBrowsing = false
    @State private var manualScrollY: CGFloat = 0
    @State private var browseResumeTask: Task<Void, Never>?
    @State private var lastActiveIndex: Int?
    @State private var cascadeDirection = 1 // 1 = forward (wave downward), -1 = backward

    private static let viewportHeight: CGFloat = 216
    private static let horizontalInset: CGFloat = 12
    private static let textColumnWidth: CGFloat = PlayerLayout.width - 44 // 350 - 2*(12+10)
    private static let lineGap: CGFloat = 5
    private static let focalAnchorRatio: CGFloat = 0.23
    private static let measureFont = NSFont.systemFont(ofSize: 18.0, weight: .bold)

    var body: some View {
        let player = scene.player
        let song = player.song
        let lines = song.lines
        let isSynced = player.hasSyncedLyrics
        let shouldTick = player.playing && scene.expansion > 0.05 && scene.reveal > 0.05

        ZStack {
            // Subtle breathing artwork color glow behind the lyrics.
            LyricsAmbientGlow(
                palette: player.currentPalette,
                playing: shouldTick,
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
                TimelineView(.animation(minimumInterval: 1 / 60, paused: !shouldTick)) { timeline in
                    let liveTime = player.livePlaybackTime(at: timeline.date)
                    let activeIndex = player.activeLyricIndex(at: liveTime)
                    lyricsStage(
                        song: song,
                        lines: lines,
                        isSynced: isSynced,
                        liveTime: liveTime,
                        activeIndex: activeIndex,
                        songDuration: player.duration
                    )
                }
                .id(song.id)
                .transition(.opacity)
            }
        }
        .frame(width: PlayerLayout.width, height: Self.viewportHeight)
        .clipped()
        .onChange(of: song.id) { _, _ in
            resetForNewSong()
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
                .foregroundStyle(.white.opacity(0.32))
            Text("Lyrics Unavailable")
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(.white.opacity(0.55))
            Text("Time-synced lyrics will appear here when available")
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.32))
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 28)
    }

    // MARK: - Core Lyrics Stage & Spring Cascade

    @ViewBuilder
    private func lyricsStage(
        song: Player.Song,
        lines: [LyricLine],
        isSynced: Bool,
        liveTime: Double,
        activeIndex: Int?,
        songDuration: Double
    ) -> some View {
        let heights = lines.map { rowHeight(for: $0) }
        let positions = computePositions(heights: heights)
        let totalContentHeight = (positions.last ?? 0) + (heights.last ?? 0)

        let introState = introInterludeState(lines: lines, liveTime: liveTime)
        let midInterlude = activeIndex.flatMap { idx in
            midSongInterludeState(lines: lines, activeIndex: idx, liveTime: liveTime, songDuration: songDuration)
        }

        let focalY = Self.viewportHeight * Self.focalAnchorRatio
        let autoScrollY: CGFloat = {
            guard isSynced else { return 0 }
            if introState != nil {
                // During song intro, place line 0 cleanly below the intro dots (dots sit at focalY, ~20pt tall).
                return -(focalY + 34)
            }
            guard let activeIndex, activeIndex < positions.count else { return 0 }
            let extraShift: CGFloat = midInterlude != nil ? 14 : 0
            return positions[activeIndex] - focalY + extraShift
        }()

        let minScroll: CGFloat = -(focalY + 34)
        let maxScroll: CGFloat = max(0, totalContentHeight - Self.viewportHeight * 0.68)
        let activeScrollY = isBrowsing ? manualScrollY : autoScrollY

        // Render a generous window around the visible scroll region for silky 120 Hz Liquid Glass.
        let visibleIndices = Array(visibleIndexRange(
            positions: positions,
            heights: heights,
            scrollY: activeScrollY,
            count: lines.count
        ))

        ZStack(alignment: .topLeading) {
            // Song Intro Breathing Dots (cleanly above line 0 before vocals enter)
            if let intro = introState, !isBrowsing {
                InstrumentalDotsView(
                    progress: intro.progress,
                    time: liveTime,
                    reduceMotion: reduceMotion
                )
                .padding(.horizontal, Self.horizontalInset + 10)
                .offset(y: focalY - 2)
                .transition(.opacity.combined(with: .scale(scale: 0.72, anchor: .leading)))
            }

            ForEach(visibleIndices, id: \.self) { idx in
                let line = lines[idx]
                let baseY = positions[idx] - activeScrollY
                // Push upcoming lines cleanly down when an inline instrumental interlude opens.
                let interludeOffset: CGFloat = {
                    guard !isBrowsing, let interlude = midInterlude, idx > interlude.afterIndex else { return 0 }
                    return 34
                }()
                let targetY = baseY + interludeOffset
                let rowH = heights[idx]
                // Only allow hover/tap for rows safely inside the visible lyrics viewport
                // so partially scrolled-out lines can never overlap LiquidGlassTabBar or transport controls.
                let isInteractive = targetY >= -4 && (targetY + rowH) <= (Self.viewportHeight + 14)
                let vocalEnd = estimatedVocalEnd(lines: lines, index: idx, songDuration: songDuration)
                let inInterludeAfter = midInterlude?.afterIndex == idx

                AppleMusicLyricRow(
                    line: line,
                    index: idx,
                    activeIndex: activeIndex,
                    isSynced: isSynced,
                    isBrowsing: isBrowsing,
                    isHovered: isInteractive && hoveredID == line.id,
                    liveTime: liveTime,
                    vocalEnd: vocalEnd,
                    inInterludeAfterLine: inInterludeAfter,
                    reduceMotion: reduceMotion,
                    onTap: {
                        guard isInteractive, let t = line.time else { return }
                        exitBrowseMode(immediate: false)
                        scene.player.seek(to: t)
                        scene.player.commitSeek()
                    },
                    onHoverChanged: { hovering in
                        if hovering && isInteractive {
                            hoveredID = line.id
                        } else if hoveredID == line.id {
                            hoveredID = nil
                        }
                    }
                )
                .allowsHitTesting(isInteractive)
                .padding(.horizontal, Self.horizontalInset)
                .background {
                    GeometryReader { geo in
                        Color.clear
                            .onAppear {
                                updateMeasuredHeight(geo.size.height, for: line.id)
                            }
                            .onChange(of: geo.size.height) { _, newHeight in
                                updateMeasuredHeight(newHeight, for: line.id)
                            }
                    }
                }
                .offset(y: targetY)
                .animation(
                    cascadeAnimation(for: idx, activeIndex: activeIndex, isBrowsing: isBrowsing),
                    value: targetY
                )
            }

            // Mid-song Instrumental Interlude Dots centered inside the 39pt gap between verses
            if let interlude = midInterlude, !isBrowsing, interlude.afterIndex < positions.count {
                let dotsY = positions[interlude.afterIndex] + heights[interlude.afterIndex] - activeScrollY + 9
                InstrumentalDotsView(
                    progress: interlude.progress,
                    time: liveTime,
                    reduceMotion: reduceMotion
                )
                .padding(.horizontal, Self.horizontalInset + 10)
                .offset(y: dotsY)
                .transition(.opacity.combined(with: .scale(scale: 0.72, anchor: .leading)))
                .animation(
                    reduceMotion ? nil : .spring(response: 0.55, dampingFraction: 0.84),
                    value: dotsY
                )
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
                    exitBrowseMode(immediate: false)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "waveform")
                            .font(.system(size: 10, weight: .semibold))
                        Text("Sync")
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(.white.opacity(0.92))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay {
                        Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 0.5)
                    }
                }
                .buttonStyle(.plain)
                .padding(.trailing, 16)
                .padding(.bottom, 10)
                .transition(.opacity.combined(with: .scale(scale: 0.86)))
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.82), value: isBrowsing)
        .onChange(of: activeIndex) { oldVal, newVal in
            if let oldVal, let newVal, oldVal != newVal {
                cascadeDirection = newVal > oldVal ? 1 : -1
            }
            lastActiveIndex = newVal
        }
        .onAppear {
            lastActiveIndex = activeIndex
            manualScrollY = max(minScroll, min(maxScroll, autoScrollY))
        }
    }

    // MARK: - Animation & Timing Helpers

    private func cascadeAnimation(for index: Int, activeIndex: Int?, isBrowsing: Bool) -> Animation? {
        if reduceMotion { return nil }
        if isBrowsing {
            // Track user scroll 1:1 with zero elastic lag.
            return .interactiveSpring(response: 0.16, dampingFraction: 0.94)
        }
        guard let activeIndex else {
            return .spring(response: 0.56, dampingFraction: 0.85)
        }
        let delta = index - activeIndex
        let delay: Double
        if cascadeDirection >= 0 {
            if delta < 0 {
                delay = 0
            } else if delta == 0 {
                delay = 0.016
            } else {
                delay = min(0.24, 0.02 + Double(delta) * 0.036)
            }
        } else {
            delay = min(0.14, Double(abs(delta)) * 0.020)
        }
        return .spring(response: 0.62, dampingFraction: 0.84).delay(delay)
    }

    private func estimatedVocalEnd(lines: [LyricLine], index: Int, songDuration: Double) -> Double {
        let line = lines[index]
        guard let start = line.time else { return songDuration }
        let nextLineStart = (index + 1 < lines.count) ? (lines[index + 1].time ?? songDuration) : songDuration
        let explicitEnd = line.endTime.map { min($0, nextLineStart) } ?? nextLineStart
        let slot = max(0.4, explicitEnd - start)
        if !line.words.isEmpty, let lastWord = line.words.last {
            return min(explicitEnd, max(lastWord.time + 0.45, start + 0.5))
        }
        // Cap vocal duration to natural singing cadence so instrumental breaks aren't stretched.
        let natural = max(1.35, min(Double(line.text.count) * 0.088 + 0.65, 7.2))
        if slot > natural + 2.8 {
            return start + natural
        }
        return max(start + 0.4, explicitEnd - 0.06)
    }

    private struct InterludeState {
        let afterIndex: Int
        let progress: Double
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

    // MARK: - Height Measurement & Windowing

    private func rowHeight(for line: LyricLine) -> CGFloat {
        if let measured = measuredHeights[line.id], measured > 10 {
            return measured
        }
        let attrs: [NSAttributedString.Key: Any] = [.font: Self.measureFont]
        let rect = (line.text as NSString).boundingRect(
            with: CGSize(width: Self.textColumnWidth, height: 400),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attrs
        )
        // Account for lineSpacing(2.5) + vertical row padding (12)
        let approxLines = max(1, ceil(rect.height / 21.5))
        return ceil(rect.height + (approxLines - 1) * 2.5) + 12
    }

    private func updateMeasuredHeight(_ height: CGFloat, for id: Int) {
        guard height > 10 else { return }
        if let existing = measuredHeights[id], abs(existing - height) < 0.75 { return }
        measuredHeights[id] = height
    }

    private func computePositions(heights: [CGFloat]) -> [CGFloat] {
        var result: [CGFloat] = []
        result.reserveCapacity(heights.count)
        var y: CGFloat = 0
        for h in heights {
            result.append(y)
            y += h + Self.lineGap
        }
        return result
    }

    private func visibleIndexRange(
        positions: [CGFloat],
        heights: [CGFloat],
        scrollY: CGFloat,
        count: Int
    ) -> Range<Int> {
        guard count > 0 else { return 0..<0 }
        let topLimit = scrollY - 160
        let bottomLimit = scrollY + Self.viewportHeight + 220

        var start = 0
        while start < count && positions[start] + heights[start] < topLimit {
            start += 1
        }
        var end = start
        while end < count && positions[end] <= bottomLimit {
            end += 1
        }
        let paddedStart = max(0, start - 2)
        let paddedEnd = min(count, end + 3)
        return paddedStart..<paddedEnd
    }

    // MARK: - Manual Trackpad / Wheel Browsing

    private func installScrollHandler() {
        scene.handleLyricsScroll = { deltaY, phase, momentumPhase in
            let lines = scene.player.song.lines
            guard !lines.isEmpty else { return false }

            let heights = lines.map { rowHeight(for: $0) }
            let positions = computePositions(heights: heights)
            let totalHeight = (positions.last ?? 0) + (heights.last ?? 0)
            let focalY = Self.viewportHeight * Self.focalAnchorRatio
            let minY: CGFloat = scene.player.hasSyncedLyrics ? -focalY * 0.65 : -8
            let maxY: CGFloat = max(minY, totalHeight - Self.viewportHeight * 0.68)

            if !isBrowsing {
                // Seed manual scroll from the current auto-synced anchor so there is zero jump.
                let liveTime = scene.player.livePlaybackTime(at: Date())
                if scene.player.hasSyncedLyrics,
                   let active = scene.player.activeLyricIndex(at: liveTime),
                   active < positions.count {
                    manualScrollY = positions[active] - focalY
                } else {
                    manualScrollY = max(minY, min(maxY, manualScrollY))
                }
                isBrowsing = true
            }

            // macOS scrollingDeltaY already respects Natural Scrolling.
            var proposed = manualScrollY - CGFloat(deltaY)
            if proposed < minY {
                proposed = minY - (minY - proposed) * 0.22
            } else if proposed > maxY {
                proposed = maxY + (proposed - maxY) * 0.22
            }
            manualScrollY = proposed

            // Snap rubber-band edges softly on gesture end.
            if phase.contains(.ended) || momentumPhase.contains(.ended) || phase.contains(.cancelled) {
                let clamped = max(minY, min(maxY, manualScrollY))
                if abs(clamped - manualScrollY) > 0.5 {
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.82)) {
                        manualScrollY = clamped
                    }
                }
            }

            // For synced lyrics, auto-return to live active tracking after ~3.4s of idle reading.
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
            exitBrowseMode(immediate: false)
        }
    }

    private func exitBrowseMode(immediate: Bool) {
        browseResumeTask?.cancel()
        browseResumeTask = nil
        if immediate || reduceMotion {
            isBrowsing = false
        } else {
            withAnimation(.spring(response: 0.52, dampingFraction: 0.86)) {
                isBrowsing = false
            }
        }
    }

    private func resetForNewSong() {
        measuredHeights.removeAll()
        hoveredID = nil
        lastActiveIndex = nil
        cascadeDirection = 1
        manualScrollY = 0
        exitBrowseMode(immediate: true)
    }
}
