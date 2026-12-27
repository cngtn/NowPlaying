<p align="center">
  <img src="assets/icon.png" alt="NowPlaying Liquid Glass App Icon" width="128" height="128">
</p>

<h1 align="center">NowPlaying</h1>

<p align="center">
  A native macOS 26 Liquid Glass menu bar mini player powered by <a href="https://github.com/Aeastr/Portal">Portal</a>.<br>
  Cross-window shared-element artwork flight, Apple Music–style 60Hz animated lyrics, Liquid Glass HIG controls &amp; Settings, multi-source media switching, and live CoreAudio output control.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-26%2B-007AFF?style=flat" alt="macOS 26+">
  <img src="https://img.shields.io/badge/Swift-6.2-F05138?style=flat" alt="Swift 6.2">
  <a href="https://github.com/cngtn/NowPlaying/actions/workflows/ci.yml"><img src="https://github.com/cngtn/NowPlaying/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="https://github.com/cngtn/NowPlaying/releases/latest"><img src="https://img.shields.io/github/v/release/cngtn/NowPlaying?style=flat&color=5856D6" alt="Latest Release"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-34C759?style=flat" alt="MIT License"></a>
</p>

<p align="center">
  <img src="assets/demo.gif" alt="NowPlaying macOS 26 Liquid Glass Menu Bar Demo" width="540">
</p>

---

## Highlights

- **Portal Shared-Element Transitions**: The live 17×17 album cover in the macOS menu bar morphs smoothly across windows into the 57×57 Liquid Glass panel artwork via `Portal`'s `.sharedElementSource`, `.sharedElementDestination`, and `.sharedElementTransition(progress:in:)`, paired with `Portal.StatusItemSelection` for a progress-driven highlight capsule and 125 ms chevron crossfade.
- **Apple Music–Style Animated Lyrics**:
  - Driven by an explicit **60Hz critically-damped spring physics engine** (`LyricsSpringEngine`) for silky, collision-free staggered cascade transitions.
  - Optical **depth-of-field blur & scale falloff** by line distance, **word-by-word karaoke luminance sweep & buoyant float**, **breathing intro & mid-song instrumental dots (`• • •`)**, and a live **artwork-tinted ambient glow**.
  - **Hover to unblur** any line with a zero-reflow floating timestamp pill, **click to seek**, or **two-finger scroll** inside lyrics to browse freely (auto-unblurring all lines with a floating **Sync** pill and automatic resync).
- **Native macOS 26 Liquid Glass HIG Components**:
  - Floating interactive **Liquid Glass capsule tab bar** (`Queue | Lyrics`) built with `GlassEffectContainer` + `.glassEffectID` morphing and drag-to-switch.
  - Redesigned **Liquid Glass Settings (`⌘,`)** window featuring a transparent unified titlebar, floating Liquid Glass tabs, concentric translucent cards, inline Liquid Glass segmented controls, and keyboard keycap badges.
- **Multi-Source Media Sync & Floating Page-Control Switcher**:
  - **Native Players**: Apple Music, Spotify, Apple TV, VLC, QuickTime Player.
  - **Web Browsers**: Google Chrome, Google Chrome Canary, Safari, Microsoft Edge, Brave, Arc, Vivaldi, Opera (YouTube, YouTube Music, SoundCloud, Spotify Web, Apple Music Web, Zing MP3, NhacCuaTui, Twitch, Vimeo, Netflix, Bilibili, Bandcamp, Tidal, Deezer).
  - **Floating Liquid Glass Source Pill (`[ • • ]`)**: Automatically appears at the bottom center only when 2+ media players are active (softly dimmed when idle). Clicking a dot or pressing `Tab` / `⇧Tab` switches players with a 3D cover flip and smoothly morphs the active dot into `[ ♪ Source ]` before breathing back into dots.
- **Non-Blocking Multi-API Artwork & Synced Lyrics**:
  - Instant live metadata updates (`< 0.4s`) with async background enrichment so UI playback never stalls.
  - **Artwork**: Native Apple Music artwork, Spotify remote art, YouTube HD thumbnails, plus **iTunes Search API (`600×600`)** and **Deezer (`500×500`)** fallbacks.
  - **Synced Lyrics (5-Tier Pipeline)**: Prioritizes native Apple Music lyrics first, then automatically cleans messy browser/YouTube titles (`Title - Artist`, `Title | Artist | st: ...`, video tags) and resolves time-synced LRC via **LRCLIB** (exact, structured, and full-text fuzzy search), **iTunes catalog canonicalization**, and **NetEase Cloud Music** public synced LRC fallback (supporting multi-timestamp & enhanced word-level LRC).
- **Real CoreAudio Output Switcher**: Detects all macOS output devices in real time (`AirPods`, `Headphones`, `Speakers`, `HDMI`, etc.) and switches the system default output directly from the player or Settings.

---

## Requirements

- **macOS 26.0+** (Liquid Glass `.glassEffect`)
- **Swift 6.2+ / Xcode 26+**

---

## Installation & Usage

### Install with Homebrew *(Recommended)*

```sh
brew install --cask cngtn/tap/nowplaying
```

*(Automatically installs the Universal macOS app and clears the Gatekeeper quarantine flag.)*

### Download Pre-Built DMG (GitHub Releases)

Download the latest `.dmg` installer from [GitHub Releases](https://github.com/cngtn/NowPlaying/releases/latest):
- **`NowPlaying-<version>-universal.dmg`** — Universal binary (Apple Silicon + Intel x64) *(Recommended)*
- **`NowPlaying-<version>-arm64.dmg`** — Apple Silicon (M1 / M2 / M3 / M4)
- **`NowPlaying-<version>-x86_64.dmg`** — Intel (x64)

Open the `.dmg`, drag **NowPlaying** into **Applications**, and launch it from **Spotlight** or **Finder**.

> **Gatekeeper notice:** Because pre-built releases are ad-hoc signed (not notarized with a paid Apple Developer ID), macOS may warn *"NowPlaying is damaged / Apple cannot verify"* on first launch. Clear the quarantine attribute once:
> ```sh
> xattr -cr /Applications/NowPlaying.app
> ```

### Build from Source

```sh
git clone https://github.com/cngtn/NowPlaying.git
cd NowPlaying

# Build Release bundle and install to /Applications/NowPlaying.app
./run.sh --install
```

Then open **NowPlaying** from **Spotlight** or **Finder (`/Applications/NowPlaying.app`)**.

### Triggering a Release (CI/CD)

GitHub Actions automatically builds styled `.dmg` installers for `arm64`, `x86_64`, and `universal` + `SHA256SUMS.txt` and publishes them to **GitHub Releases** whenever a `v*` tag is pushed (or via *Actions → Release → Run workflow*):

```sh
git tag -a v1.1.0 -m "NowPlaying v1.1.0"
git push origin main v1.1.0
```

### Other Commands

```sh
# Build debug bundle and launch from .build/NowPlaying.app
./run.sh

# Compile app bundle only
./run.sh --build

# Run automated Portal shared-element, highlight, gesture, and playback checks
./run.sh --release --check

# Print live detected media sources, artwork bytes, synced lyrics, and CoreAudio outputs
"$(swift build -c release --show-bin-path)/NowPlaying" --probe-live
```

---

## Controls & Shortcuts

| Action | Input |
| --- | --- |
| Open / dismiss panel | Click menu bar artwork |
| Expand / collapse Queue & Lyrics | Click track title/artist, or two-finger pull on the top header |
| Switch Queue / Lyrics tab | Click or drag the Liquid Glass `Queue \| Lyrics` capsule, or press `⌘L` |
| Scroll Lyrics / Queue | Two-finger scroll inside the expanded Lyrics or Queue pane |
| Scrub track position | Drag progress bar, or click any synced lyric line |
| Switch active media source (2+ apps) | Click a dot in the bottom `[ • • ]` pill, press `Tab` / `⇧Tab`, or use the top-right waveform menu |
| Switch audio output | Click bottom-right output icon |
| Play / Pause | `Space` (while panel is open) |
| Previous / Next track | `←` / `→` (while panel is open) |
| Open Settings | `⌘,` or top-right waveform menu → *Settings…* |
| Dismiss panel | `Esc` or click outside |
| Quit NowPlaying | `⌘Q` or Option-click the menu bar icon |

---

## macOS Permissions & Notes

- **Automation Permission**: On first launch when Apple Music, Spotify, or a browser is running, grant permission in **System Settings → Privacy & Security → Automation** so `NowPlaying` (`com.cngtnn.NowPlayingBar`) can read live playback info and control playback.
- **Accessibility Permission (Browser & System Media Keys)**: To control Play/Pause/Next/Previous on browsers (when JavaScript from Apple Events is off) or other media apps via hardware media keys (`IOHIDPostEvent`), allow **NowPlaying** in **System Settings → Privacy & Security → Accessibility** (also accessible directly from *Settings → General → Accessibility…*).
- **Menu Bar Visibility (macOS 26)**: Always launch `/Applications/NowPlaying.app` via **Spotlight** or **Finder** (not from inside an IDE terminal) so macOS 26 Control Center registers it independently. If macOS 26 hides newly installed menu bar apps by default, enable **NowPlaying** under **System Settings → Menu Bar → Allow in the Menu Bar**.
- **Launch at Login**: Managed via a clean per-user LaunchAgent at `~/Library/LaunchAgents/com.cngtnn.NowPlayingBar.plist` (`--background` quiet startup).
- **Exact Browser Progress & Seeking**: For Chrome, Chrome Canary, Edge, Brave, or Safari, enable **View → Developer → Allow JavaScript from Apple Events** (or **Develop → Allow JavaScript from Apple Events** in Safari) to unlock exact live `currentTime`, `duration`, `navigator.mediaSession.metadata`, and in-tab seeking. Without it, `NowPlaying` automatically falls back to smart tab title/URL parsing, YouTube HD thumbnails, multi-API synced lyrics, and macOS media keys.
- **Apple Music Streaming Lyrics & Queue**: Because `Music.app` DRM-protects streaming catalog lyrics and dynamic Up Next queues from third-party AppleScript queries, `NowPlaying` reads native `lyrics of current track` first when present and seamlessly falls back to synced LRC lookup (LRCLIB / iTunes matching / NetEase) and Recently Played queue entries with cached artwork.

---

## Credits, Libraries & Attributions

This project builds on and gratefully credits the following open-source libraries, APIs, and Apple frameworks:

- **[Portal](https://github.com/Aeastr/Portal)** by **Aeastr** ([MIT License](https://github.com/Aeastr/Portal/blob/main/LICENSE)) — SwiftUI/AppKit shared-element transitions (`sharedElementSource`, `sharedElementDestination`, `sharedElementTransition`) and `StatusItemSelection`. The Now Playing Liquid Glass layout, spring physics (`Motion` / `Handoff`), `PanelPresentation`, and transport micro-animations are directly modeled after Portal's [MenuBar guide](https://github.com/Aeastr/Portal/blob/main/Sources/Portal/Documentation.docc/MenuBar.md) and [Examples/MenuBar](https://github.com/Aeastr/Portal/tree/main/Examples/MenuBar).
- **[LRCLIB](https://lrclib.net)** — Free, open-source community database used as the primary synced LRC and plain lyrics provider.
- **[Apple iTunes Search API](https://developer.apple.com/library/archive/documentation/AudioVideo/Conceptual/iTuneSearchAPI/)** & **[Deezer Public Search API](https://developers.deezer.com/api)** — Used for catalog album artwork fallbacks and browser track canonicalization.
- **[NetEase Cloud Music Public Lyrics API](https://music.163.com)** — Secondary synced-LRC fallback provider for international and Asian catalogs.
- **Apple macOS Frameworks** — `SwiftUI` (macOS 26 Liquid Glass `GlassEffectContainer` & `.glassEffect`), `AppKit`, `CoreAudio`, `CoreText`, `IOKit`, and Apple Events (`NSAppleScript`).

---

## License

Released under the [MIT License](LICENSE).
