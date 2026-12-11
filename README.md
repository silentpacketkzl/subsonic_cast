# SubMusic — Native iOS Navidrome Player, Jukebox & Parametric EQ Controller

A **pure native iOS application** written in **Swift & SwiftUI** for **Navidrome / Subsonic / OpenSubsonic** servers, featuring local playback, server-side **Jukebox (`mpv` → DAC)** control, and live **Parametric EQ** tuning.

---

## Features

- **Modern 5-Tab SwiftUI Interface**:
  - **Listen Now**, **Library** (Playlists, Artists, Albums, Genres, Favorites), **Auto Mix**, **Search** (with genre browse grid), and **Settings**.
  - Full drill-down views (`AlbumDetailView`, `ArtistDetailView`, `PlaylistDetailView`, `GenreDetailView`).
  - Dynamic album-artwork ambient color extraction (`ArtworkColorExtractor`) powering the full-screen `NowPlayingSheet` with a 3-card swipeable artwork carousel.
- **Navidrome Jukebox Mode (`JukeboxService`)**:
  - Control your Navidrome server's local `mpv` → DAC → Amp → Speaker chain directly from iOS.
  - Serializes `jukeboxControl.view` mutations (`set`, `start`, `stop`, `skip`, `add`, `remove`, `clear`, `shuffle`, `setGain`) with a mutation-epoch race guard so rapid controls never desync.
  - Smooth 0.25s local position interpolation between server `status` polls with automatic queue reconciliation.
  - Seamless handoff between **This iPhone** and **Navidrome Jukebox**.
- **Live Server-Side Parametric EQ (`ParametricEQView`)**:
  - Controls Navidrome's `mpv` `lavfi` DSP chain in real time before DAC output via `/rest/jukeboxEQ.view`.
  - **Master Bypass / Enable** toggle and **Preamp** slider (`-18 dB` to `+12 dB`).
  - **6 Parametric Bands** supporting **Peaking**, **Low Shelf**, **High Shelf**, **Low Pass**, and **High Pass** filters with logarithmic **Frequency** (`20 Hz – 20 kHz`), **Gain** (`-15 dB – +15 dB`), and **Q-Factor** (`0.2 – 10.0`) controls.
  - Real-time **Biquad Frequency Response Curve** canvas.
  - Built-in presets (`Flat`, `Bass Boost`, `Warm`, `Vocal`, `Treble Boost`, `Harman Target`) plus saving and deleting custom presets.
- **Roon-Style Signal Path (`SignalPathSheet`)**:
  - Visualizes the full audio pipeline: **Source** → **Server `mpv` Engine** → **Parametric EQ (`mpv lavfi DSP`)** → **Server DAC / Hardware** (or iOS CoreAudio path for local playback).
- **Synced & Unsynced Lyrics (`LyricsView`)**:
  - Uses OpenSubsonic `getLyricsBySongId` (`structuredLyrics`) with LRC `[mm:ss.xx]` parsing and legacy `getLyrics` fallback.
  - Auto-scrolling lyrics with tap-to-seek (works both locally and in Jukebox mode).
- **Auto Playlist / Mixes (`AutoPlaylistView`)**:
  - Curate mixes by **Genre**, **Era / Year Range**, and strategy (**Genre Blend**, **Discovery Mix**, **Deep Cuts**, **Favorites Mix**, **Time Machine**, **Instant Radio**).
  - One-tap **Play on iPhone**, **Send to Jukebox**, or **Save to Navidrome Playlists**.
- **Offline Cache & Network-Aware Streaming (`OfflineCacheService`, `NetworkMonitorService`)**:
  - Separate Wi-Fi and Cellular transcode quality presets (`Original` lossless, `High`, `Medium`, `Low`) plus local track downloads for offline playback.
- **External Integrations & Diagnostics (`ExternalIntegrationsService`, `DiagnosticLogView`)**:
  - MusicBrainz / metadata enrichment and built-in diagnostic log viewer for Jukebox & playback troubleshooting.

---

## How to Build & Run on iPhone

### Option 1: Open in Xcode (macOS)
1. Install [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`) and run `xcodegen generate` inside `ios-app/`.
2. Open `ios-app/SubMusic.xcodeproj` in **Xcode 15+**.
3. Select your connected iPhone or an iOS Simulator and click **Run (`Cmd + R`)**.

### Option 2: Automatic Cloud Build (GitHub Actions)
1. Push to `main`.
2. The workflow in [`.github/workflows/build-ios.yml`](.github/workflows/build-ios.yml) runs `xcodegen generate` and archives `SubMusic.ipa`.
3. Download the **`SubMusic-IPA`** artifact from the GitHub Actions tab and sideload via **AltStore**, **SideStore**, or **Sideloadly**.
