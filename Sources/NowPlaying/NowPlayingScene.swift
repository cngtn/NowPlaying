import AppKit
import SwiftUI

@MainActor @Observable final class NowPlayingScene {
    let player = Player()
    let audioOutputs = AudioOutputManager()
    let settings = AppSettings()
    var glyphNamespace: Namespace.ID?
    var glyph = Handoff()
    var sourceTint = Color.white
    var menuBarDark = true
    @ObservationIgnored weak var checkedGlyph: NSView?
    var reveal = 0.0
    var expansion = 0.0
    var travel = PlayerLayout.expandedHeight - PlayerLayout.compactHeight

    var cardWidth: CGFloat { PlayerLayout.width }
    var compact: Double { PlayerLayout.compactHeight }
    var expanded: Double { PlayerLayout.expandedHeight }
    var height: Double { compact + travel * expansion }
    var expand: () -> Void = {}
    var dismiss: () -> Void = {}
    var openSettings: () -> Void = {}
    @ObservationIgnored var handleLyricsScroll: ((Double, NSEvent.Phase, NSEvent.Phase) -> Bool)?

    func selectSource(_ source: MediaSource, directionForward: Bool? = nil) {
        settings.preferredSource = source
        player.selectSource(source, directionForward: directionForward)
    }

    func cycleSource(forward: Bool = true) {
        let sessions = player.activeSessions
        guard sessions.count > 1 else { return }
        let currentIdx = sessions.firstIndex(where: { $0.source == player.source }) ?? 0
        let nextIdx = (currentIdx + (forward ? 1 : sessions.count - 1)) % sessions.count
        selectSource(sessions[nextIdx].source, directionForward: forward)
    }
}

struct SharedCoverGlyph: View {
    let scene: NowPlayingScene
    let handoff: Handoff
    var inline = false

    var body: some View {
        let lift = handoff.lift
        let side = PlayerLayout.coverSize
        let visible = 17 + (side - 17) * lift
        let scale = visible / side
        if inline && scene.settings.menuBarStyle == .symbol {
            Image(systemName: "music.note")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(scene.sourceTint)
                .frame(width: 17, height: 17)
        } else {
            // Portal scales the destination from 17 points to its actual 57-point size during flight.
            TrackCover(player: scene.player, size: side, animate: lift == 1)
                .frame(width: side, height: side)
                .scaleEffect(inline ? scale : 1)
        }
    }
}

struct WaveformMenu: View {
    let scene: NowPlayingScene

    var body: some View {
        Menu {
            if scene.player.isLiveActive {
                Text("Connected to \(scene.player.source.rawValue)")
                if scene.player.activeSessions.count > 1 {
                    Menu("Active Source") {
                        Button {
                            scene.settings.preferredSource = nil
                            scene.player.refreshLiveNow()
                        } label: {
                            Label(
                                "Automatic",
                                systemImage: scene.settings.preferredSource == nil ? "checkmark" : "sparkles"
                            )
                        }
                        Divider()
                        ForEach(scene.player.activeSessions) { session in
                            Button {
                                scene.selectSource(session.source)
                            } label: {
                                let titleSnippet = session.title.isEmpty ? "" : " · \(session.title)"
                                Label(
                                    "\(session.source.rawValue)\(titleSnippet)",
                                    systemImage: scene.player.source == session.source ? "checkmark" : session.source.symbolName
                                )
                            }
                        }
                    }
                }
                Divider()
            }
            Button {
                scene.player.toggle()
            } label: {
                Label(
                    scene.player.playing ? "Pause" : "Play",
                    systemImage: scene.player.playing ? "pause.fill" : "play.fill"
                )
            }
            Button {
                scene.player.lyrics = false
                if scene.expansion < 0.5 { scene.expand() }
            } label: {
                Label("Show Queue", systemImage: "list.bullet")
            }
            Button {
                scene.player.lyrics = true
                if scene.expansion < 0.5 { scene.expand() }
            } label: {
                Label("Show Lyrics", systemImage: "quote.bubble")
            }
            if scene.expansion > 0.5 {
                Button {
                    scene.expand()
                } label: {
                    Label("Compact View", systemImage: "chevron.up")
                }
            }
            Divider()
            Button {
                scene.player.refreshLiveNow()
            } label: {
                Label("Refresh Now Playing", systemImage: "arrow.clockwise")
            }
            Divider()
            Button {
                scene.openSettings()
            } label: {
                Label("Settings…", systemImage: "gearshape")
            }
            .keyboardShortcut(",")
            Button("Quit NowPlaying") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        } label: {
            PlaybackBars(playing: scene.player.playing && scene.reveal > 0)
                .foregroundStyle(Color.primary.opacity(0.35))
                .frame(width: 34, height: 34)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .frame(width: 36, height: 36)
        .glassEffect(.identity, in: Circle())
        .help("Playback & settings menu")
        .accessibilityLabel("Playback & settings menu")
    }
}

struct Card: View {
    let scene: NowPlayingScene

    var body: some View {
        let progress = scene.reveal
        ZStack(alignment: .top) {
            NowPlaying(scene: scene)
            WaveformMenu(scene: scene)
                .offset(x: 140, y: 21.5)
        }
        .frame(width: scene.cardWidth, height: scene.height, alignment: .top)
        .overlay(alignment: .bottom) {
            FloatingSourcePageControl(scene: scene)
                .padding(.bottom, scene.expansion > 0.5 ? 9 : 4)
                .zIndex(3)
        }
        .clipShape(RoundedRectangle(cornerRadius: 23.5, style: .continuous))
        .buttonStyle(.plain)
        .foregroundStyle(.primary)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 23.5, style: .continuous))
        .scaleEffect(0.06 + 0.94 * progress, anchor: .top)
        .opacity(min(1, progress * 1.35))
    }
}
