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
                    .fill(.white.opacity(configuration.isPressed ? 0.12 : 0))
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
private let secondaryControl = Color.white.opacity(0.5)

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

struct TrackMetadata: View {
    let song: Player.Song

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PlayerLabel(song.title, weight: .semibold)
                .foregroundStyle(Color.white)
            PlayerLabel(song.artist)
                .foregroundStyle(Color(red: 0.92, green: 0.92, blue: 0.96).opacity(0.60))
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
            Capsule()
                .fill(.black.opacity(0.22))
                .overlay {
                    Capsule()
                        .fill(.white.opacity(0.05))
                }
                .overlay {
                    Capsule()
                        .strokeBorder(
                            LinearGradient(
                                colors: [.white.opacity(0.18), .white.opacity(0.05)],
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
        let isSelected = activeLyrics == isLyricsTab
        let isHovered = hoveredTab == isLyricsTab
        let fgOpacity = isSelected ? 1.0 : (isHovered ? 0.90 : 0.64)

        let label = HStack(spacing: 5) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: isSelected ? .semibold : .medium))
            Text(title)
                .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
        }
        .foregroundStyle(Color.white.opacity(fgOpacity))
        .frame(width: thumbWidth, height: thumbHeight)
        .contentShape(Capsule())

        Group {
            if isSelected {
                label
                    .glassEffect(
                        .regular
                            .tint(.white.opacity(isDragging ? 0.22 : 0.14))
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

struct NowPlaying: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var dragging = false
    @State private var pulse = 0
    let scene: NowPlayingScene
    private let primary = Color.white
    private let secondary = Color(red: 0.92, green: 0.92, blue: 0.96).opacity(0.60)

    private var scrubber: some View {
        let player = scene.player
        let elapsed = Int(player.elapsed)
        let fraction = max(0, min(1, player.elapsed / max(1, player.duration)))
        return HStack(spacing: 0) {
            PlayerLabel(clockText(elapsed), time: true)
                .offset(y: -0.5)
                .frame(width: 40, alignment: .trailing)
            Capsule()
                .fill(.white.opacity(0.14))
                .overlay(alignment: .leading) {
                    Rectangle()
                        .fill(dragging ? .white : secondary)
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
        .foregroundStyle(secondary)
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
                .foregroundStyle(muted ? secondaryControl : primary)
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
            } else if player.isLiveActive {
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
                                .foregroundStyle(.white.opacity(0.45))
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
                                                index: abs(entry.id.hashValue) % 3,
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
            } else {
                VStack(spacing: 12) {
                    ForEach(player.songs.indices, id: \.self) { i in
                        Button {
                            player.select(i)
                        } label: {
                            HStack(spacing: 12) {
                                Cover(index: i, size: 40)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(player.songs[i].title).fontWeight(.medium)
                                    Text(player.songs[i].artist).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if i == player.index { Image(systemName: "waveform") }
                                Text(clockText(player.songs[i].duration)).foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                    }
                }
                .padding(.horizontal, 20)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: player.lyrics)
        .opacity(scene.expansion)
    }

    var body: some View {
        VStack(spacing: 0) {
            Button(action: scene.expand) {
                TrackMetadata(song: scene.player.song)
                    .frame(width: 206, height: 56, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .help("Queue & lyrics")
            .frame(width: PlayerLayout.width, height: 77)
            .offset(x: 9, y: 3.5)
            scrubber.offset(x: 0.5)
                .zIndex(2)
            controls.offset(y: 2)
                .zIndex(2)
            Color.clear.frame(height: PlayerLayout.compactHeight - 155)
            expandedDetails
                .zIndex(1)
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
