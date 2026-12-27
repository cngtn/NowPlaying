<p align="center">
  <img src="assets/icon.png" alt="NowPlaying Liquid Glass App Icon" width="128" height="128">
</p>

<h1 align="center">NowPlaying</h1>

<p align="center">
  A native macOS 26 Liquid Glass menu bar mini player powered by <a href="https://github.com/Aeastr/Portal">Portal</a>.<br>
  Seamless cross-window artwork transitions, spring physics, live multi-app &amp; browser media sync, time-synced lyrics, and CoreAudio output switching.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-26%2B-007AFF?style=flat" alt="macOS 26+">
  <img src="https://img.shields.io/badge/Swift-6.2-F05138?style=flat" alt="Swift 6.2">
  <a href="https://github.com/cngtn/NowPlaying/actions/workflows/ci.yml"><img src="https://github.com/cngtn/NowPlaying/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="https://github.com/cngtn/NowPlaying/releases/latest"><img src="https://img.shields.io/github/v/release/cngtn/NowPlaying?style=flat&color=5856D6" alt="Latest Release"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-34C759?style=flat" alt="MIT License"></a>
</p>

<p align="center">
  <img src="assets/demo.gif" alt="NowPlaying macOS 26 Liquid Glass Menu Bar Demo" width="640">
</p>

---

## Highlights

- **Portal Shared-Element Transitions**: The live 17×17 album cover in the macOS menu bar morphs smoothly across windows into the 57×57 Liquid Glass panel artwork via `Portal`'s `.sharedElementSource`, `.sharedElementDestination`, and `.sharedElementTransition(progress:in:)`, paired with `Portal.StatusItemSelection` for a progress-driven highlight capsule and 125 ms chevron crossfade.
- **Native Liquid Glass & Spring Choreography**: Borderless non-activating `NSPanel` driven at display refresh rate (`CADisplayLink`), reversible two-finger trackpad pull gestures (expand to Queue/Lyrics or pull up to dismiss), 3D Y-axis keyframe cover flips, CoreText non-smoothed typography, 6-bar waveform animation, and multi-layer Spring/Bezier transport animations.
- **Live Multi-App & Web Browser Media Sync**:
  - **Native Players**: Apple Music, Spotify, Apple TV, VLC, QuickTime Player.
  - **Web Browsers**: Google Chrome, Google Chrome Canary, Safari, Microsoft Edge, Brave, Arc, Vivaldi, Opera (YouTube, YouTube Music, SoundCloud, Spotify Web, Apple Music Web, Zing MP3, NhacCuaTui, Twitch, Vimeo, Netflix, Bilibili, Bandcamp, Tidal, Deezer).
  - **Multi-Source Switcher**: Automatically tracks the actively playing source and lets you switch or pin any active source from the top-right waveform menu.
- **Real Album Artwork & Time-Synced Lyrics**:
  - Reads embedded artwork from Apple Music, remote artwork from Spotify, HD thumbnails from YouTube, with automatic **iTunes Search API** (`600×600`) and **Deezer API** (`500×500`) fallback.
  - Reads embedded lyrics and automatically fetches time-synced LRC lyrics from **LRCLIB** with live active-line highlight, smooth auto-scroll, and **tap-to-seek**.
- **Real CoreAudio Output Switcher**: Detects all macOS output devices in real time (`AirPods`, `Headphones`, `Speakers`, `HDMI`, etc.) and switches the system default output directly from the player or Settings.
- **Native macOS Settings (`⌘,`)**: Includes **Launch at Login** (`~/Library/LaunchAgents/com.cngtnn.nowplaying.plist`), pin/outside-click dismiss mode, keyboard shortcut toggle, per-source toggles, menu bar icon style (*Album Artwork* or *Minimal Music Note*), default Queue/Lyrics tab, cache reset, and **Portal Demo Mode**.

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

Open the `.dmg`, drag **NowPlaying** into **Applications**, and launch it.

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

# Launch the installed app
open /Applications/NowPlaying.app
```

### Triggering a Release (CI/CD)

GitHub Actions automatically builds styled `.dmg` installers for `arm64`, `x86_64`, and `universal` + `SHA256SUMS.txt` and publishes them to **GitHub Releases** whenever a `v*` tag is pushed (or via *Actions → Release → Run workflow*):

```sh
git tag v1.0.1
git push origin v1.0.1
```

### Other Commands

```sh
# Build debug bundle and launch from .build/NowPlaying.app
./run.sh

# Compile app bundle only
./run.sh --build

# Run automated Portal shared-element, highlight, gesture, and playback checks
./run.sh --release --check

# Print live detected media source, artwork bytes, synced lyrics, and CoreAudio outputs
/Applications/NowPlaying.app/Contents/MacOS/NowPlaying --probe-live
```

---

## Controls & Shortcuts

| Action | Input |
| --- | --- |
| Open / dismiss panel | Click menu bar artwork |
| Expand / collapse Queue & Lyrics | Click track title/artist, or two-finger pull down / up |
| Scrub track position | Drag progress bar, or tap any synced lyric line |
| Switch audio output | Click bottom-right output icon |
| Source switcher, Demo Mode & Settings | Click top-right waveform icon |
| Play / Pause | `Space` (while panel is open) |
| Previous / Next track | `←` / `→` (while panel is open) |
| Toggle Queue / Lyrics | `⌘L` |
| Open Settings | `⌘,` |
| Dismiss panel | `Esc` or click outside |
| Quit NowPlaying | `⌘Q` or Option-click the menu bar icon |

---

## macOS Permissions & Notes

- **Automation Permission**: On first launch when Apple Music, Spotify, or a browser is running, grant permission in **System Settings → Privacy & Security → Automation** so `NowPlaying` (`com.cngtnn.nowplaying`) can read live playback info and control playback.
- **Accessibility Permission (Browser & System Media Keys)**: To control Play/Pause/Next/Previous on browsers (when JavaScript from Apple Events is off) or other media apps via hardware media keys (`IOHIDPostEvent`), allow **NowPlaying** in **System Settings → Privacy & Security → Accessibility** (also accessible directly from *Settings → General → Accessibility…*).
- **Menu Bar Visibility (macOS 26)**: If macOS 26 hides newly installed menu bar apps by default, enable **NowPlaying** under **System Settings → Menu Bar → Allow in the Menu Bar**.
- **Exact Browser Progress & Seeking**: For Chrome, Chrome Canary, Edge, Brave, or Safari, enable **View → Developer → Allow JavaScript from Apple Events** (or **Develop → Allow JavaScript from Apple Events** in Safari) to unlock exact live `currentTime`, `duration`, `navigator.mediaSession.metadata`, and in-tab seeking. Without it, `NowPlaying` automatically falls back to tab title/URL parsing, YouTube HD thumbnails, LRCLIB lyrics, and macOS media keys.
- **Apple Music Streaming Queue**: Library playlists expose full clickable **Up Next** tracks. For Apple Music streaming catalog / Autoplay tracks, `Music.app` does not expose its dynamic "Playing Next" queue via AppleScript, so the Queue tab displays **Recently Played** tracks with cached album artwork.

---

## Credits, Libraries & Attributions

This project builds on and gratefully credits the following open-source libraries, APIs, and Apple frameworks:

- **[Portal](https://github.com/Aeastr/Portal)** by **Aeastr** ([MIT License](https://github.com/Aeastr/Portal/blob/main/LICENSE)) — SwiftUI/AppKit shared-element transitions (`sharedElementSource`, `sharedElementDestination`, `sharedElementTransition`) and `StatusItemSelection`. The Now Playing Liquid Glass layout, spring physics (`Motion` / `Handoff`), `PanelPresentation`, and transport micro-animations are directly modeled after Portal's [MenuBar guide](https://github.com/Aeastr/Portal/blob/main/Sources/Portal/Documentation.docc/MenuBar.md) and [Examples/MenuBar](https://github.com/Aeastr/Portal/tree/main/Examples/MenuBar).
- **[LRCLIB](https://lrclib.net)** — Free, open-source community database used for time-synced LRC and plain lyrics lookups.
- **[Apple iTunes Search API](https://developer.apple.com/library/archive/documentation/AudioVideo/Conceptual/iTuneSearchAPI/)** & **[Deezer Public Search API](https://developers.deezer.com/api)** — Used as catalog album artwork fallbacks when streaming tracks omit embedded artwork.
- **Apple macOS Frameworks** — `SwiftUI` (macOS 26 Liquid Glass), `AppKit`, `CoreAudio`, `CoreText`, and Apple Events (`NSAppleScript`).

---

## License

Released under the [MIT License](LICENSE).
