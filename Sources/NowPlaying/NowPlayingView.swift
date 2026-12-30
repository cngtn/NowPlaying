import CoreText
import SwiftUI

// Keep the outgoing glyph quicker than the one springing into place.
private enum TransportMotion {
    static let enter = Animation.interpolatingSpring(mass: 2, stiffness: 300, damping: 30)
    static let fade = Animation.interpolatingSpring(mass: 2, stiffness: 300, damping: 50)
    static let exit = Animation.interpolatingSpring(stiffness: 845.74, damping: 58.1632)
}

private struct TransportPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                Circle()
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.12 : 0))
                    .frame(width: 52, height: 52)
            }
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.9 : 1)
            .animation(
                configuration.isPressed ? .easeOut(duration: 0.08) : TransportMotion.enter,
                value: configuration.isPressed
            )
    }
}

private struct PlayPauseGlyph: View {
    let playing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private func glyph(_ symbol: String, visible: Bool, fade: Animation) -> some View {
        Image(systemName: symbol)
            .resizable()
            .scaledToFit()
            .scaleEffect(visible || reduceMotion ? 1 : 0)
            .animation(visible ? TransportMotion.enter : TransportMotion.exit, value: visible)
            .opacity(visible ? 1 : 0)
            .animation(
                reduceMotion ? .linear(duration: 0.1) : (visible ? fade : TransportMotion.exit),
                value: visible
            )
    }

    var body: some View {
        ZStack {
            glyph("play.fill", visible: !playing, fade: TransportMotion.fade)
            glyph("pause.fill", visible: playing, fade: TransportMotion.enter)
                .scaleEffect(x: 1.007, y: 1.004)
                .offset(x: 0.35, y: 0)
        }
    }
}

private struct SkipGlyph: View {
    let direction: CGFloat
    let step: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Four persistent layers cycle through left, right, waiting, and exiting.
        ZStack {
            ForEach(0..<4, id: \.self) { i in
                // Rotate right → exiting → waiting → left → right.
                let slot = [[0, 1, 2, 3], [1, 3, 0, 2], [3, 2, 1, 0], [2, 0, 3, 1]][step % 4][i]
                let x = [-26.0, 22, step % 4 == 0 ? -50 : -60, 70][slot]
                let opacity = step % 4 == 3
                    ? Animation.interpolatingSpring(stiffness: 1311.13, damping: 72.4189)
                    : step % 4 == 2 ? TransportMotion.fade : TransportMotion.exit
                Image(systemName: "play.fill")
                    .resizable()
                    .frame(width: PlayerLayout.arrowWidth, height: PlayerLayout.arrowHeight)
                    .scaleEffect(slot < 2 ? 1 : 0)
                    .animation(reduceMotion ? nil : (slot == 3 ? TransportMotion.exit : TransportMotion.enter), value: slot)
                    .opacity(slot < 2 ? 1 : 0)
                    .animation(reduceMotion ? nil : (slot == 3 ? TransportMotion.exit : opacity), value: slot)
                    .offset(x: (x + 2) * PlayerLayout.arrowWidth / 48)
                    .animation(reduceMotion ? nil : TransportMotion.enter, value: slot)
            }
        }
        .scaleEffect(x: direction * 1.006, y: 1.046)
    }
}

// Let both secondary controls pick up the glass beneath them.
private let secondaryControl = Color.primary.opacity(0.5)

// Measured from the full glass reference at 3x, relative to its top edge.
enum PlayerLayout {
    static let width = 350.0
    static let compactHeight = 167.0
    static let expandedHeight = 432.0
    static let coverSize = 57.0
    static let coverOffset = CGPoint(x: -132.5, y: 42.5)
    static let railWidth = 709.0 / 3
    static let starSize = 76.0 / 3
    static let arrowWidth = 17.5
    static let arrowHeight = 20.0
    static let playSize = 100.0 / 3
}

private struct FavoriteGlyph: View {
    let selected: Bool
    let pulse: Int

    // Sample each layer on the same clock. Delays are relative to the tap,
    // so an interrupted burst cannot fire a delayed change on another track.
    nonisolated private func burst(at t: Double) -> some View {
        func response(_ stiffness: Double, _ damping: Double, mass: Double = 1, delay: Double = 0) -> Double {
            Spring(mass: mass, stiffness: stiffness, damping: damping, allowOverDamping: true)
                .value(target: 1.0, time: max(0, t - delay))
        }
        let rise = response(300, 50, mass: 2)
        let settle = 1 - 0.311 * response(600, 30, mass: 2, delay: 0.53)
        let fade = UnitCurve.bezier(
            startControlPoint: .init(x: 0.13682, y: 0.17662),
            endControlPoint: .init(x: 0.46517, y: 0.99751)
        )
        let halo = 1 - fade.value(at: min(1, max(0, (t - 0.01) / 1.06)))
        let flash = response(21115.5, 290.623, delay: 0.0725)
            * (1 - response(4677.97, 136.791, delay: 0.735))
        let filled = Image(systemName: "star.fill").resizable().scaledToFit()
        return ZStack {
            Image(systemName: "star")
                .resizable()
                .scaledToFit()
                .fontWeight(.medium)
                .foregroundStyle(secondaryControl)
                .opacity(1 - response(23682.2, 307.78, delay: 0.105))
            filled
                .scaleEffect(settle)
                .opacity(response(12526, 223, delay: 0.445))
            filled
                .blur(radius: 4)
                .scaleEffect(1 + 1.2 * response(75.8775, 17.4215))
                .opacity(rise * halo)
            filled
                .scaleEffect(settle)
                .opacity(flash)
        }
        .scaleEffect(1 + 0.45 * rise)
    }

    var body: some View {
        Image(systemName: selected ? "star.fill" : "star")
            .resizable()
            .scaledToFit()
            .fontWeight(.medium)
            .keyframeAnimator(initialValue: 1.51, trigger: pulse) { star, time in
                if selected && time < 1.51 {
                    burst(at: time)
                } else {
                    star
                }
            } keyframes: { _ in
                MoveKeyframe(0)
                LinearKeyframe(1.51, duration: 1.51)
            }
            .scaleEffect(1.012)
    }
}

// Keep the native font metrics and accessibility label. Disable macOS's extra
// stroke smoothing only in this drawing context, matching the iOS text weight.
private struct PlayerLabel: View {
    let value: String
    let font: NSFont

    init(_ value: String, weight: NSFont.Weight = .regular, time: Bool = false) {
        self.value = value
        font = time
            ? .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
            : .systemFont(ofSize: 14, weight: weight)
    }

    var body: some View {
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.white]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: value, attributes: attributes))
        let token = CTLineCreateWithAttributedString(NSAttributedString(string: "…", attributes: attributes))
        let baseline = font.ascender
        Text(value)
            .font(Font(font))
            .lineLimit(1)
            .hidden()
            .overlay {
                Rectangle().fill(.foreground).mask {
                    Canvas { context, size in
                        context.withCGContext { cg in
                            cg.setShouldSmoothFonts(false)
                            cg.setAllowsFontSmoothing(false)
                            cg.textMatrix = .identity
                            cg.translateBy(x: 0, y: baseline)
                            cg.scaleBy(x: 1, y: -1)
                            CTLineDraw(
                                CTLineCreateTruncatedLine(line, size.width + 0.5, .end, token) ?? line,
                                cg
                            )
                        }
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(value)
    }
}

// Explicit ink keeps Core Text masks legible in an inactive panel, too.
private func playerSecondaryInk(_ scheme: ColorScheme) -> Color {
    scheme == .dark ? Color(red: 0.92, green: 0.92, blue: 0.96).opacity(0.60) : .black.opacity(0.62)
}

struct TrackMetadata: View {
    @Environment(\.colorScheme) private var scheme
    let song: Player.Song

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PlayerLabel(song.title, weight: .semibold)
                .foregroundStyle(scheme == .dark ? Color.white : .black)
            PlayerLabel(song.artist)
                .foregroundStyle(playerSecondaryInk(scheme))
        }
    }
}

struct PlaybackBars: View {
    let playing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var startedAt = Date.now

    var body: some View {
        let active = playing && !reduceMotion
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !active)) { timeline in
            let t = max(0, timeline.date.timeIntervalSince(startedAt))
            // Six equally spaced bars, with occasional quiet passages.
            let energy = pow(sin(t * 1.6), 2)
            HStack(spacing: 5.0 / 3) {
                ForEach(0..<6, id: \.self) { i in
                    let wave = sin(t * 7 - Double(i) * 0.82) + 0.5 * sin(t * 11 + Double(i))
                    let quiet = [2.0, 2.2, 4, 2.7, 2, 2][i]
                    let height = reduceMotion ? quiet : quiet + energy * (9 + 4.2 * wave)
                    Capsule()
                        .frame(width: 2, height: playing ? height : 2)
                        .animation(
                            reduceMotion ? nil : .easeOut(duration: 0.45).delay(Double(5 - i) * 0.035),
                            value: playing
                        )
                }
            }
        }
        .onChange(of: playing) { _, active in
            if active { startedAt = .now }
        }
    }
}

// Apple HIG macOS 26 Liquid Glass floating capsule tab bar.
// Applies .glassEffect directly to the active tab inside GlassEffectContainer
// so the label renders inside NSGlassEffectView's contentView (never occluded)
// and morphs natively via glassEffectID.
private struct LiquidGlassTabBar: View {
    @Binding var showLyrics: Bool
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var glassNamespace
    @State private var hoveredTab: Bool?
    @State private var isDragging = false
    @State private var dragTargetLyrics: Bool?

    private static let barWidth: CGFloat = 212
    private static let barHeight: CGFloat = 32
    private static let inset: CGFloat = 3

    private var thumbWidth: CGFloat {
        (Self.barWidth - Self.inset * 2) / 2
    }

    private var thumbHeight: CGFloat {
        Self.barHeight - Self.inset * 2
    }

    private var activeLyrics: Bool {
        dragTargetLyrics ?? showLyrics
    }

    var body: some View {
        GlassEffectContainer(spacing: 0) {
            HStack(spacing: 0) {
                tabItem(title: "Queue", symbol: "list.bullet", isLyricsTab: false)
                tabItem(title: "Lyrics", symbol: "quote.bubble", isLyricsTab: true)
            }
            .padding(Self.inset)
        }
        .frame(width: Self.barWidth, height: Self.barHeight)
        .background {
            let isDark = scheme == .dark
            Capsule()
                .fill(isDark ? Color.black.opacity(0.22) : Color.black.opacity(0.075))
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
                    let candidate = value.location.x >= Self.barWidth / 2
                    if abs(value.translation.width) > 4 {
                        if !isDragging {
                            withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.78)) {
                                isDragging = true
                            }
                        }
                        if dragTargetLyrics != candidate {
                            withAnimation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.78)) {
                                dragTargetLyrics = candidate
                            }
                        }
                    }
                }
                .onEnded { value in
                    let targetLyrics = dragTargetLyrics ?? (value.location.x >= Self.barWidth / 2)
                    withAnimation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.78)) {
                        isDragging = false
                        dragTargetLyrics = nil
                        if showLyrics != targetLyrics {
                            showLyrics = targetLyrics
                        }
                    }
                }
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Details tabs")
    }

    @ViewBuilder
    private func tabItem(title: String, symbol: String, isLyricsTab: Bool) -> some View {
        let isDark = scheme == .dark
        let ink = isDark ? Color.white : Color.black
        let isSelected = activeLyrics == isLyricsTab
        let isHovered = hoveredTab == isLyricsTab
        let fgOpacity = isSelected ? (isDark ? 1.0 : 0.92) : (isHovered ? 0.84 : (isDark ? 0.64 : 0.56))

        let label = HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
            Text(title)
                .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
        }
        .foregroundStyle(ink.opacity(fgOpacity))
        .frame(width: thumbWidth, height: thumbHeight)
        .contentShape(Capsule())

        Group {
            if isSelected {
                label
                    .glassEffect(
                        .regular
                            .tint(.white.opacity(isDark ? (isDragging ? 0.22 : 0.14) : (isDragging ? 0.68 : 0.50)))
                            .interactive(),
                        in: .capsule
                    )
                    .glassEffectID("liquidTabLens", in: glassNamespace)
                    .scaleEffect(isDragging && !reduceMotion ? 1.04 : 1.0)
            } else {
                label
            }
        }
        .onHover { hovering in
            if hovering {
                hoveredTab = isLyricsTab
            } else if hoveredTab == isLyricsTab {
                hoveredTab = nil
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: fgOpacity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction {
            withAnimation(reduceMotion ? nil : .spring(response: 0.36, dampingFraction: 0.78)) {
                showLyrics = isLyricsTab
            }
        }
    }
}

// Animatable slot that morphs smoothly between a dainty page-control dot (progress = 0)
// and a concentric source label pill [ ♪ Music • ] (progress = 1) with zero mid-letter clipping.
private struct MorphingSourceSlot: View, @MainActor Animatable {
    let session: MediaSessionSummary
    let isActive: Bool
    let isHovered: Bool
    let expandedWidth: CGFloat
    var progress: CGFloat
    @Environment(\.colorScheme) private var scheme

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    private static let collapsedWidth: CGFloat = 12
    private static let slotHeight: CGFloat = 15

    var body: some View {
        let isDark = scheme == .dark
        let ink = isDark ? Color.white : Color.black
        let p = max(0, min(1, progress))
        let width = Self.collapsedWidth + (expandedWidth - Self.collapsedWidth) * p
        // Dissolve label out before capsule narrows so text is never clipped mid-character.
        let labelOpacity = max(0, min(1, (p - 0.30) / 0.60))
        let labelScale = 0.82 + 0.18 * p
        let labelBlur = (1 - p) * 2.4
        let dotOpacity = max(0, min(1, (0.42 - p) / 0.42))
        let dotScale = isHovered && !isActive ? 1.38 : (0.55 + 0.45 * (1 - p))

        let dotColor: Color = {
            if isActive { return ink }
            if isHovered { return ink.opacity(0.92) }
            if session.isPlaying {
                return isDark
                    ? Color(red: 0.52, green: 0.94, blue: 0.67).opacity(0.82)
                    : Color(red: 0.10, green: 0.64, blue: 0.30).opacity(0.90)
            }
            return ink.opacity(0.42)
        }()

        ZStack {
            // Concentric active inner highlight while expanded
            if p > 0.01 {
                Capsule()
                    .fill(isDark ? Color.white.opacity(0.15 * p) : Color.black.opacity(0.08 * p))
                    .overlay {
                        Capsule()
                            .strokeBorder(
                                LinearGradient(
                                    colors: isDark
                                        ? [.white.opacity(0.28 * p), .white.opacity(0.06 * p)]
                                        : [.black.opacity(0.14 * p), .black.opacity(0.04 * p)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 0.5
                            )
                    }
            }

            // Collapsed dot state
            if dotOpacity > 0.01 {
                Circle()
                    .fill(dotColor)
                    .frame(width: isActive ? 5.2 : 4.4, height: isActive ? 5.2 : 4.4)
                    .shadow(
                        color: isActive
                            ? (isDark ? .white.opacity(0.55 * dotOpacity) : .black.opacity(0.18 * dotOpacity))
                            : (session.isPlaying ? Color.green.opacity(0.40 * dotOpacity) : .clear),
                        radius: isActive ? 3.5 : 2.5
                    )
                    .scaleEffect(dotScale)
                    .opacity(dotOpacity)
            }

            // Expanded source label state (optically centered icon, text, and playing dot)
            if labelOpacity > 0.01 {
                HStack(alignment: .center, spacing: 3.5) {
                    Image(systemName: session.source.symbolName)
                        .font(.system(size: 8.2, weight: .semibold))
                        .frame(width: 9, height: 10)
                        .offset(y: -0.3)
                    Text(session.source.shortName)
                        .font(.system(size: 9.8, weight: .semibold))
                        .lineLimit(1)
                        .offset(y: -0.3)
                    if session.isPlaying {
                        Circle()
                            .fill(isDark ? Color(red: 0.30, green: 0.88, blue: 0.50) : Color(red: 0.10, green: 0.66, blue: 0.30))
                            .frame(width: 3.8, height: 3.8)
                            .shadow(color: .green.opacity(isDark ? 0.65 : 0.30), radius: 2.5)
                    }
                }
                .foregroundStyle(ink.opacity(0.95))
                .fixedSize()
                .scaleEffect(labelScale)
                .blur(radius: labelBlur)
                .opacity(labelOpacity)
            }
        }
        .frame(width: width, height: Self.slotHeight)
        .clipped()
        .contentShape(Capsule())
    }
}

// Option 3: Delicate concentric Liquid Glass page-control pill [ • • ] anchored at bottom center.
// Softly dimmed when idle, brightens on hover or switch, morphs smoothly to [ ♪ Source ] for ~1.7s,
// and stays completely hidden whenever fewer than 2 media sources are active.
struct FloatingSourcePageControl: View {
    let scene: NowPlayingScene
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hoveredSource: MediaSource?
    @State private var isHoveringPill = false
    @State private var showActiveLabel = false
    @State private var collapseTask: Task<Void, Never>?

    private static let labelFont = NSFont.systemFont(ofSize: 9.8, weight: .semibold)

    private func expandedWidth(for session: MediaSessionSummary) -> CGFloat {
        let textW = (session.source.shortName as NSString).size(withAttributes: [.font: Self.labelFont]).width
        // Symmetric 6pt left + 6pt right padding + 9pt icon + 3.5pt spacing + optional 7.3pt dot
        let dotExtra: CGFloat = session.isPlaying ? 7.3 : 0
        return ceil(12 + 9 + 3.5 + textW + dotExtra)
    }

    var body: some View {
        let isDark = scheme == .dark
        let sessions = scene.player.activeSessions
        let activeSource = scene.player.source
        let pillOpacity: Double = (isHoveringPill || showActiveLabel) ? 1.0 : (isDark ? 0.45 : 0.62)

        if sessions.count > 1 {
            HStack(spacing: 3) {
                ForEach(sessions) { session in
                    let isActive = session.source == activeSource
                    let isHovered = hoveredSource == session.source
                    let targetProgress: CGFloat = (isActive && showActiveLabel) ? 1.0 : 0.0

                    Button {
                        if isActive {
                            revealLabelTemporarily()
                        } else {
                            if reduceMotion {
                                scene.selectSource(session.source)
                            } else {
                                withAnimation(.spring(response: 0.44, dampingFraction: 0.84)) {
                                    scene.selectSource(session.source)
                                }
                            }
                            revealLabelTemporarily()
                        }
                    } label: {
                        MorphingSourceSlot(
                            session: session,
                            isActive: isActive,
                            isHovered: isHovered,
                            expandedWidth: expandedWidth(for: session),
                            progress: targetProgress
                        )
                        .animation(
                            reduceMotion
                                ? nil
                                : (targetProgress > 0.5
                                    ? .spring(response: 0.42, dampingFraction: 0.82)
                                    : .spring(response: 0.58, dampingFraction: 0.90)),
                            value: targetProgress
                        )
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isHovered)
                    }
                    .buttonStyle(.plain)
                    .onHover { hovering in
                        if hovering {
                            hoveredSource = session.source
                        } else if hoveredSource == session.source {
                            hoveredSource = nil
                        }
                    }
                    .help("\(session.source.rawValue) · \(session.title)\(session.artist.isEmpty ? "" : " — \(session.artist)")")
                    .accessibilityLabel("\(session.source.rawValue): \(session.title)")
                    .accessibilityAddTraits(isActive ? [.isButton, .isSelected] : .isButton)
                }
            }
            // Uniform 2.5pt padding on all sides guarantees mathematically concentric inner & outer capsules.
            .padding(2.5)
            .glassEffect(
                .regular
                    .tint(isDark ? .black.opacity(0.22) : .white.opacity(0.38))
                    .interactive(),
                in: .capsule
            )
            .overlay {
                Capsule()
                    .strokeBorder(
                        LinearGradient(
                            colors: isDark
                                ? [.white.opacity(0.20), .white.opacity(0.05)]
                                : [.black.opacity(0.12), .black.opacity(0.04)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.5
                    )
                    .allowsHitTesting(false)
            }
            .shadow(color: .black.opacity(isDark ? 0.24 : 0.12), radius: 6, y: 1.5)
            .opacity(pillOpacity)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.24), value: pillOpacity)
            .onHover { hovering in
                isHoveringPill = hovering
                if hovering {
                    collapseTask?.cancel()
                } else if showActiveLabel {
                    scheduleCollapse(after: 0.85)
                }
            }
            .onChange(of: activeSource) { oldSrc, newSrc in
                guard oldSrc != .none, newSrc != .none, oldSrc != newSrc else { return }
                revealLabelTemporarily()
            }
            .onDisappear {
                collapseTask?.cancel()
                collapseTask = nil
                showActiveLabel = false
            }
            .transition(.opacity.combined(with: .scale(scale: 0.86)))
        }
    }

    private func revealLabelTemporarily() {
        collapseTask?.cancel()
        if reduceMotion {
            showActiveLabel = true
        } else {
            withAnimation(.spring(response: 0.40, dampingFraction: 0.82)) {
                showActiveLabel = true
            }
        }
        scheduleCollapse(after: 1.7)
    }

    private func scheduleCollapse(after seconds: Double) {
        collapseTask?.cancel()
        collapseTask = Task { @MainActor in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, !isHoveringPill else { return }
            if reduceMotion {
                showActiveLabel = false
            } else {
                withAnimation(.spring(response: 0.56, dampingFraction: 0.90)) {
                    showActiveLabel = false
                }
            }
        }
    }
}

struct NowPlaying: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var dragging = false
    @State private var pulse = 0
    let scene: NowPlayingScene

    private var scrubber: some View {
        let player = scene.player
        let elapsed = Int(player.elapsed)
        let fraction = max(0, min(1, player.elapsed / max(1, player.duration)))
        return HStack(spacing: 0) {
            PlayerLabel(clockText(elapsed), time: true)
                .offset(y: -0.5)
                .frame(width: 40, alignment: .trailing)
            Capsule()
                .fill(Color.primary.opacity(0.14))
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(dragging ? Color.primary : playerSecondaryInk(scheme))
                        .frame(width: PlayerLayout.railWidth * fraction)
                }
                .clipShape(Capsule())
                .frame(width: PlayerLayout.railWidth, height: dragging && !reduceMotion ? 13 : 7)
                .animation(reduceMotion ? nil : TransportMotion.exit, value: dragging)
                .frame(height: 26)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .updating($dragging) { _, active, _ in active = true }
                        .onChanged { value in
                            player.scrubbing = true
                            player.seek(to: value.location.x / PlayerLayout.railWidth * player.duration)
                        }
                )
                .onChange(of: dragging) { _, active in
                    if !active {
                        player.scrubbing = false
                        player.lastTick = Date()
                        player.commitSeek()
                    }
                }
                .onDisappear { player.scrubbing = false }
                .accessibilityLabel("Track position")
                .accessibilityValue(clockText(elapsed))
                .accessibilityAdjustableAction { direction in
                    player.seek(to: player.elapsed + (direction == .increment ? 5 : -5))
                    player.commitSeek()
                }
                .padding(.horizontal, 8)
            PlayerLabel("−" + clockText(max(0, player.song.duration - elapsed)), time: true)
                .offset(x: 0.5, y: -0.5)
                .frame(width: 48, alignment: .leading)
        }
        .foregroundStyle(playerSecondaryInk(scheme))
        .frame(width: PlayerLayout.width, height: 26)
    }

    private func transport<Glyph: View>(
        _ label: String,
        _ width: Double,
        _ height: Double,
        muted: Bool = false,
        action: @escaping () -> Void,
        @ViewBuilder glyph: () -> Glyph
    ) -> some View {
        Button(action: action) {
            glyph()
                .frame(width: width, height: height)
                .foregroundStyle(muted ? secondaryControl : .primary)
                .frame(width: PlayerLayout.width / 5, height: 52)
                .contentShape(Rectangle())
        }
        .buttonStyle(TransportPress())
        .accessibilityLabel(label)
        .help(label)
    }

    private var outputControl: some View {
        let outputs = scene.audioOutputs
        return Menu {
            if outputs.devices.isEmpty {
                Text("No output devices")
            } else {
                ForEach(outputs.devices) { device in
                    Button {
                        outputs.select(device)
                    } label: {
                        Label(
                            device.name,
                            systemImage: device.id == outputs.currentDeviceID ? "checkmark" : device.symbolName
                        )
                    }
                }
            }
        } label: {
            Image(systemName: outputs.currentSymbolName)
                .resizable()
                .scaledToFit()
                .scaleEffect(x: 1.014, y: 0.984)
                .offset(x: -0.88, y: 0.15)
                .contentTransition(.symbolEffect(.replace))
                .animation(reduceMotion ? nil : .default, value: outputs.currentSymbolName)
                .frame(width: 28, height: 21)
                .foregroundStyle(secondaryControl)
                .frame(width: PlayerLayout.width / 5, height: 52)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(TransportPress())
        .menuIndicator(.hidden)
        .accessibilityLabel("Audio output: \(outputs.currentDeviceName)")
        .help("Audio output · \(outputs.currentDeviceName)")
    }

    private var controls: some View {
        let player = scene.player
        let favorite = player.isCurrentFavorited
        return HStack(spacing: 0) {
            transport(favorite ? "Unfavorite" : "Favorite", PlayerLayout.starSize, PlayerLayout.starSize, muted: true) {
                let added = player.toggleFavorite()
                if added && !reduceMotion { pulse += 1 }
            } glyph: {
                FavoriteGlyph(selected: favorite, pulse: pulse)
                    .id(player.song.id)
                    .offset(x: 1, y: 0)
            }
            transport("Previous track", PlayerLayout.arrowWidth * 2, PlayerLayout.arrowHeight) {
                player.previousTrack()
            } glyph: {
                SkipGlyph(direction: -1, step: player.previousStep)
            }
            transport(player.playing ? "Pause" : "Play", PlayerLayout.playSize, PlayerLayout.playSize) {
                player.toggle()
            } glyph: {
                PlayPauseGlyph(playing: player.playing)
            }
            transport("Next track", PlayerLayout.arrowWidth * 2, PlayerLayout.arrowHeight) {
                player.nextTrack()
            } glyph: {
                SkipGlyph(direction: 1, step: player.nextStep)
            }
            outputControl
        }
        .frame(height: 52)
    }

    private var expandedDetails: some View {
        @Bindable var player = scene.player
        return VStack(spacing: 8) {
            LiquidGlassTabBar(showLyrics: $player.lyrics)
                .zIndex(2)

            if player.lyrics {
                AppleMusicLyricsView(scene: scene)
                    .zIndex(0)
                    .transition(.opacity)
            } else {
                let entries = player.displayedQueue
                if entries.isEmpty {
                    Text("No upcoming tracks")
                        .foregroundStyle(.secondary)
                        .padding(.top, 36)
                        .padding(.horizontal, 20)
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        if !player.hasLivePlaylistQueue {
                            Text("Recently Played · Streaming Up Next isn't exposed by \(player.source.rawValue)")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        ScrollView {
                            VStack(spacing: 12) {
                                ForEach(entries) { entry in
                                    let isCurrent = entry.id == player.liveTrackID
                                    Button {
                                        player.selectLiveQueueEntry(entry)
                                    } label: {
                                        HStack(spacing: 12) {
                                            Cover(
                                                size: 40,
                                                artwork: player.artwork(for: entry.id) ?? (isCurrent ? player.currentArtwork : nil)
                                            )
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(entry.title).fontWeight(.medium).lineLimit(1)
                                                Text(entry.artist).foregroundStyle(.secondary).lineLimit(1)
                                            }
                                            Spacer()
                                            if isCurrent { Image(systemName: "waveform") }
                                            Text(clockText(entry.duration)).foregroundStyle(.secondary)
                                        }
                                        .contentShape(Rectangle())
                                    }
                                    .disabled(entry.playlistIndex == nil)
                                }
                            }
                            .padding(.bottom, 16)
                        }
                        .scrollIndicators(.never)
                        .frame(maxHeight: player.hasLivePlaylistQueue ? 205 : 184)
                    }
                    .padding(.horizontal, 20)
                }
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: player.lyrics)
        .opacity(scene.expansion)
    }

    var body: some View {
        let compactMultiSource = scene.player.activeSessions.count > 1 && scene.expansion < 0.5
        VStack(spacing: 0) {
            Button(action: scene.expand) {
                TrackMetadata(song: scene.player.song)
                    .frame(width: 206, height: 56, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .help("Queue & lyrics")
            .frame(width: PlayerLayout.width, height: 77)
            .offset(x: 9, y: 3.5)
            .zIndex(2)
            scrubber.offset(x: 0.5, y: compactMultiSource ? -1.5 : 0)
                .zIndex(2)
            controls.offset(y: compactMultiSource ? -3.5 : 2)
                .zIndex(2)
            Color.clear.frame(height: PlayerLayout.compactHeight - 155)
            expandedDetails
                .zIndex(1)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
