# 📱 ArpeggiCast — Native iOS Navidrome Player & Jukebox Controller

A **pure native iOS application** written in **Swift & SwiftUI** inspired by **Apple Music**, **Arpeggi**, **Cassette**, **Amperfy**, and **Yuzic**'s Navidrome Jukebox engine.

---

## 🌟 Architecture & Features

- **Apple Music / Arpeggi / Cassette UI Language**:
  - 5-tab layout: **Listen Now**, **Library** (Playlists, Artists, Albums, Music Types, Favorites), **Auto Mix**, **Search** (with genre browse grid), and **Settings**.
  - Full drill-down views (`AlbumDetailView`, `ArtistDetailView`, `PlaylistDetailView`, `GenreDetailView`).
  - Dynamic album-artwork ambient color extraction (`ArtworkColorExtractor`) powering the full-screen `NowPlayingSheet`.
- **Stable Navidrome Jukebox Engine (`JukeboxService`, Yuzic-inspired)**:
  - Serializes `jukeboxControl.view` mutations (`set`, `start`, `stop`, `skip`, `add`, `remove`, `clear`, `shuffle`, `setGain`) with a mutation-epoch race guard so rapid controls never desync.
  - Smooth 0.25s local position interpolation between server `status` polls with automatic queue reconciliation.
  - Full playback control (play/pause, skip, seek via `skip&offset=`, volume/gain debounced, queue add/remove/play-next/shuffle/clear) plus seamless handoff between **This iPhone**, **Navidrome Jukebox**, **AirPlay**, and **PC Speakers**.
- **Synced & Unsynced Lyrics View (`LyricsView`)**:
  - Uses OpenSubsonic `getLyricsBySongId` (`structuredLyrics`) with LRC `[mm:ss.xx]` parsing and legacy `getLyrics` fallback.
  - Auto-scrolling Apple Music typography with tap-to-seek on any lyric line (works both locally and on Navidrome Jukebox).
- **Auto Playlist Creation (`AutoPlaylistView` & `LibraryViewModel`)**:
  - Curate mixes by **Music Type / Genre**, **Era / Year Range**, and strategy (**Genre Blend**, **Discovery Mix**, **Deep Cuts**, **Favorites Mix**, **Time Machine**, **Instant Radio** via `getSimilarSongs2` + genre fallback).
  - One-tap **Play on iPhone**, **Send to Jukebox**, or **Save to Navidrome Playlists** (`createPlaylist`).

---

## 🛠️ How to Build & Run on iPhone

### Option 1: Open in Xcode (on any Mac)
1. Open `ios-app/` in **Xcode 15+** (or run `xcodegen generate` in `ios-app/`).
2. Select your connected iPhone or an iOS Simulator.
3. Click **Run (Cmd + R)**.

### Option 2: Automatic Cloud Build (from Windows via GitHub Actions)
1. Commit and push to GitHub.
2. The workflow in [`.github/workflows/build-ios.yml`](../.github/workflows/build-ios.yml) runs `xcodegen generate` and builds `ArpeggiCast.ipa` on `macos-14`.
3. Download the `ArpeggiCast-IPA` artifact from the GitHub Actions tab and sideload via **Sideloadly**, **AltStore**, or **SideStore**.
