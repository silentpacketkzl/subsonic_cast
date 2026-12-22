import SwiftUI
import UIKit

private struct NowPlayingScrubberView: View {
    @EnvironmentObject var playerVM: PlayerViewModel
    @EnvironmentObject var progress: PlaybackProgressModel

    @State private var isDraggingScrubber: Bool = false
    @State private var dragScrubberValue: Double = 0
    @State private var lastScrubStep: Int = -1
    @State private var lastScrubHapticAt: Date = .distantPast

    var body: some View {
        VStack(spacing: 6) {
            Slider(
                value: Binding(
                    get: { isDraggingScrubber ? dragScrubberValue : min(progress.currentTime, max(1, progress.duration)) },
                    set: { newValue in
                        if !isDraggingScrubber {
                            HapticFeedback.tap(intensity: 0.45)
                        }
                        isDraggingScrubber = true
                        dragScrubberValue = newValue

                        let safeDuration = max(1, progress.duration)
                        let step = Int((newValue / safeDuration) * 28.0)
                        let now = Date()
                        if step != lastScrubStep && now.timeIntervalSince(lastScrubHapticAt) >= 0.055 {
                            lastScrubStep = step
                            lastScrubHapticAt = now
                            HapticFeedback.scrubTick()
                        }
                    }
                ),
                in: 0...max(1, progress.duration),
                onEditingChanged: { isEditing in
                    if !isEditing {
                        HapticFeedback.tap(intensity: 0.55)
                        playerVM.seek(to: dragScrubberValue)
                        isDraggingScrubber = false
                        lastScrubStep = -1
                    }
                }
            )
            .tint(.white)

            HStack {
                Text(formatSeconds(isDraggingScrubber ? dragScrubberValue : progress.currentTime))
                    .font(.caption.monospacedDigit())
                    .foregroundColor(.white.opacity(0.6))
                Spacer()
                if let modeLabel = activeStatusLabel {
                    Text(modeLabel)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.white.opacity(0.65))
                }
                Spacer()
                Text("-" + formatSeconds(max(0, progress.duration - (isDraggingScrubber ? dragScrubberValue : progress.currentTime))))
                    .font(.caption.monospacedDigit())
                    .foregroundColor(.white.opacity(0.6))
            }
        }
        .padding(.horizontal, 26)
    }

    private var activeStatusLabel: String? {
        if playerVM.isJukeboxMode { return "JUKEBOX" }
        if playerVM.isPlayingFromOfflineCache { return "OFFLINE" }
        if playerVM.localPlayer.isGaplessArmed { return "GAPLESS" }
        return nil
    }

    private func formatSeconds(_ seconds: Double) -> String {
        guard seconds > 0 && !seconds.isNaN && !seconds.isInfinite else { return "0:00" }
        let total = Int(seconds)
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }
}

private struct MarqueeContainer<Content: View>: View {
    let key: String
    var minHeight: CGFloat = 20
    var spacing: CGFloat = 44
    var speed: Double = 28
    var pauseDuration: Double = 1.6
    @ViewBuilder let content: () -> Content

    @State private var containerWidth: CGFloat = 0
    @State private var contentWidth: CGFloat = 0
    @State private var contentHeight: CGFloat = 0
    @State private var startDate: Date = Date()

    private var shouldScroll: Bool {
        contentWidth > containerWidth + 2 && containerWidth > 0
    }

    var body: some View {
        TimelineView(.animation(paused: !shouldScroll)) { context in
            let offset = currentOffset(at: context.date)

            Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: max(minHeight, contentHeight))
                .background(
                    GeometryReader { geo in
                        Color.clear
                            .onAppear { containerWidth = geo.size.width }
                            .onChange(of: geo.size.width) { newWidth in
                                containerWidth = newWidth
                            }
                    }
                )
                .overlay(alignment: .leading) {
                    HStack(spacing: spacing) {
                        content()
                            .fixedSize(horizontal: true, vertical: false)
                            .background(
                                GeometryReader { geo in
                                    Color.clear
                                        .onAppear {
                                            contentWidth = geo.size.width
                                            contentHeight = geo.size.height
                                        }
                                        .onChange(of: geo.size) { newSize in
                                            contentWidth = newSize.width
                                            contentHeight = newSize.height
                                        }
                                }
                            )

                        if shouldScroll {
                            content()
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                    .offset(x: offset)
                }
                .clipped()
                .mask(
                    LinearGradient(
                        stops: edgeMaskStops(offset: offset),
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
        }
        .onChange(of: key) { _ in
            startDate = Date()
        }
    }

    private func currentOffset(at date: Date) -> CGFloat {
        guard shouldScroll else { return 0 }
        let cycleWidth = contentWidth + spacing
        let scrollDuration = Double(cycleWidth) / speed
        let totalCycle = pauseDuration + scrollDuration
        guard totalCycle > 0, scrollDuration > 0 else { return 0 }
        let elapsed = max(0, date.timeIntervalSince(startDate))
        let phase = elapsed.truncatingRemainder(dividingBy: totalCycle)
        guard phase > pauseDuration else { return 0 }
        let progress = min(1.0, (phase - pauseDuration) / scrollDuration)
        return -CGFloat(progress) * cycleWidth
    }

    private func edgeMaskStops(offset: CGFloat) -> [Gradient.Stop] {
        guard shouldScroll else {
            return [
                .init(color: .black, location: 0),
                .init(color: .black, location: 1)
            ]
        }
        return [
            .init(color: offset < -2 ? .clear : .black, location: 0.0),
            .init(color: .black, location: 0.05),
            .init(color: .black, location: 0.93),
            .init(color: .clear, location: 1.0)
        ]
    }
}

public struct NowPlayingSheet: View {
    public enum PanelMode {
        case player
        case lyrics
        case queue
    }

    private enum NowPlayingSubSheet: Identifiable {
        case signalPath
        case devicePicker
        case eq
        case songDetail(Song)
        case youtubeComments
        case addToYouTubePlaylist(videoId: String, title: String)

        var id: String {
            switch self {
            case .signalPath: return "signalPath"
            case .devicePicker: return "devicePicker"
            case .eq: return "eq"
            case .songDetail(let s): return "song-\(s.id)"
            case .youtubeComments: return "youtubeComments"
            case .addToYouTubePlaylist(let vid, _): return "addYT-\(vid)"
            }
        }
    }

    @EnvironmentObject var playerVM: PlayerViewModel
    @EnvironmentObject var cacheService: OfflineCacheService
    @EnvironmentObject var networkMonitor: NetworkMonitorService
    @Environment(\.dismiss) var dismiss

    @State private var panelMode: PanelMode = .player
    @State private var isDraggingVolume: Bool = false
    @State private var dragVolumeValue: Float = 0.8
    @State private var artworkDragOffset: CGFloat = 0
    @State private var isTransitioningArtwork: Bool = false
    @State private var isFullscreenVideoPresented: Bool = false
    @State private var activeSubSheet: NowPlayingSubSheet? = nil

    private let artworkSize: CGFloat = 280
    private let carouselStep: CGFloat = 310

    private var song: Song? {
        playerVM.displayedSong
    }

    private var prevSong: Song? {
        let q = playerVM.activeQueue
        let idx = playerVM.activeQueueIndex
        guard q.count > 1 else { return nil }
        let prevIdx = (idx - 1 + q.count) % q.count
        return q.indices.contains(prevIdx) ? q[prevIdx] : nil
    }

    private var nextSong: Song? {
        let q = playerVM.activeQueue
        let idx = playerVM.activeQueueIndex
        guard q.count > 1 else { return nil }
        let nextIdx = (idx + 1) % q.count
        return q.indices.contains(nextIdx) ? q[nextIdx] : nil
    }

    public var body: some View {
        ZStack {
            // Clean, velvety artwork-tinted background
            ZStack {
                Color(white: 0.05)
                LinearGradient(
                    colors: [
                        playerVM.colorExtractor.primaryColor.opacity(0.75),
                        playerVM.colorExtractor.secondaryColor.opacity(0.55),
                        Color.black.opacity(0.92)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
            .ignoresSafeArea()

            VStack(spacing: 14) {
                // Drag Handle
                Capsule()
                    .fill(Color.white.opacity(0.28))
                    .frame(width: 38, height: 5)
                    .padding(.top, 10)

                // Minimal Top Bar (Source-Aware: YouTube gets Video/Audio-Only toggle pill)
                HStack {
                    Button(action: { dismiss() }) {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundColor(.white.opacity(0.78))
                            .frame(width: 36, height: 36)
                    }
                    Spacer()

                    if song?.source == .youtube {
                        HStack(spacing: 0) {
                            Button(action: {
                                HapticFeedback.tap(intensity: 0.45)
                                playerVM.setYouTubeAudioOnlyMode(true)
                            }) {
                                Text("Song")
                                    .font(.caption.weight(.bold))
                                    .foregroundColor(playerVM.youtubeAudioOnlyMode ? .black : .white.opacity(0.85))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 6)
                                    .background(playerVM.youtubeAudioOnlyMode ? Color.white : Color.clear)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)

                            Button(action: {
                                HapticFeedback.tap(intensity: 0.45)
                                playerVM.setYouTubeAudioOnlyMode(false)
                            }) {
                                Text("Video")
                                    .font(.caption.weight(.bold))
                                    .foregroundColor(!playerVM.youtubeAudioOnlyMode ? .black : .white.opacity(0.85))
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 6)
                                    .background(!playerVM.youtubeAudioOnlyMode ? Color.white : Color.clear)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(3)
                        .background(Color.white.opacity(0.16))
                        .clipShape(Capsule())

                        Spacer()
                        Color.clear.frame(width: 36, height: 36)
                    }
                }
                .padding(.horizontal, 20)

                // Compact Header when in Lyrics or Queue mode
                if panelMode != .player, let current = song {
                    HStack(spacing: 12) {
                        ArtworkImage(urlString: current.coverArt, cornerRadius: 8)
                            .frame(width: 48, height: 48)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(current.title)
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                            Button(action: {
                                playerVM.navigateToArtist(for: current)
                            }) {
                                Text(current.artist)
                                    .font(.system(size: 13))
                                    .foregroundColor(.white.opacity(0.72))
                                    .lineLimit(1)
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer()
                        Button(action: {
                            HapticFeedback.playPause()
                            playerVM.togglePlayPause()
                        }) {
                            Image(systemName: playerVM.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                                .font(.system(size: 34))
                                .foregroundColor(.white)
                        }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, 4)
                    .onTapGesture {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            panelMode = .player
                        }
                    }
                }

                // Main Content Panel
                Group {
                    switch panelMode {
                    case .player:
                        playerPanel
                    case .lyrics:
                        LyricsView()
                    case .queue:
                        QueueView()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Clean Monochrome Bottom Action Bar (Lyrics | Output | EQ | Queue)
                HStack(spacing: 32) {
                    Button(action: {
                        HapticFeedback.tap(intensity: 0.55)
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            panelMode = (panelMode == .lyrics) ? .player : .lyrics
                        }
                    }) {
                        Image(systemName: panelMode == .lyrics ? "quote.bubble.fill" : "quote.bubble")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundColor(panelMode == .lyrics ? .black : .white.opacity(0.78))
                            .frame(width: 42, height: 34)
                            .background(panelMode == .lyrics ? Color.white : Color.clear)
                            .cornerRadius(10)
                    }

                    Button(action: {
                        HapticFeedback.tap(intensity: 0.55)
                        activeSubSheet = .devicePicker
                    }) {
                        Image(systemName: outputIconName)
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundColor(playerVM.isRemoteOutput ? .black : .white.opacity(0.78))
                            .frame(width: 42, height: 34)
                            .background(playerVM.isRemoteOutput ? Color.white : Color.clear)
                            .cornerRadius(10)
                    }

                    Button(action: {
                        HapticFeedback.tap(intensity: 0.55)
                        activeSubSheet = .eq
                    }) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundColor(playerVM.eqState.enabled ? .black : .white.opacity(0.78))
                            .frame(width: 42, height: 34)
                            .background(playerVM.eqState.enabled ? Color.white : Color.clear)
                            .cornerRadius(10)
                    }

                    Button(action: {
                        HapticFeedback.tap(intensity: 0.55)
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            panelMode = (panelMode == .queue) ? .player : .queue
                        }
                    }) {
                        Image(systemName: "list.bullet")
                            .font(.system(size: 19, weight: .semibold))
                            .foregroundColor(panelMode == .queue ? .black : .white.opacity(0.78))
                            .frame(width: 42, height: 34)
                            .background(panelMode == .queue ? Color.white : Color.clear)
                            .cornerRadius(10)
                    }
                }
                .padding(.bottom, 16)
            }
        }
        .sheet(item: $activeSubSheet) { sheet in
            switch sheet {
            case .signalPath:
                SignalPathSheet()
            case .devicePicker:
                DevicePickerSheet()
            case .eq:
                ParametricEQView()
            case .songDetail(let inspected):
                SongDetailSheet(song: inspected)
            case .youtubeComments:
                YouTubeCommentsDrawerView()
            case .addToYouTubePlaylist(let videoId, let title):
                AddToYouTubePlaylistSheet(videoId: videoId, title: title)
            }
        }
        .onAppear {
            dragVolumeValue = playerVM.volume
            playerVM.refreshServerVolumeIfNeeded()
            if playerVM.isJukeboxMode {
                playerVM.refreshEQ()
            }
            if let s = song {
                playerVM.colorExtractor.updateColors(from: s.coverArt)
                playerVM.loadLyricsIfNeeded(for: s)
            }
        }
        .fullScreenCover(isPresented: $isFullscreenVideoPresented) {
            YouTubeFullscreenPlayerContainer(
                player: playerVM.localPlayer.activePlayer,
                onDismiss: { isFullscreenVideoPresented = false }
            )
        }
    }

    private var playerPanel: some View {
        VStack(spacing: 16) {
            Spacer(minLength: 4)

            if let current = song {
                if current.source == .youtube && !playerVM.youtubeAudioOnlyMode {
                    // YouTube Video Surface + Overlay Controls (Quality Menu, Captions, Fullscreen/Landscape Rotate)
                    ZStack(alignment: .bottomTrailing) {
                        YouTubeVideoLayerView(player: playerVM.localPlayer.activePlayer)
                            .aspectRatio(16.0 / 9.0, contentMode: .fit)
                            .frame(maxWidth: .infinity)
                            .cornerRadius(14)
                            .shadow(color: .black.opacity(0.45), radius: 14, y: 8)

                        HStack(spacing: 8) {
                            // Video Quality Menu Popover (4K down to all available qualities)
                            Menu {
                                ForEach(playerVM.youtubeAvailableQualities) { option in
                                    Button {
                                        playerVM.selectYouTubeVideoQuality(option)
                                    } label: {
                                        HStack {
                                            Text(option.label)
                                            if playerVM.selectedYouTubeQuality == option {
                                                Image(systemName: "checkmark")
                                            }
                                        }
                                    }
                                }
                            } label: {
                                Text(playerVM.selectedYouTubeQuality.label)
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 6)
                                    .background(Color.black.opacity(0.68))
                                    .clipShape(Capsule())
                            }

                            // Captions / Subtitles Toggle
                            Button(action: {
                                HapticFeedback.tap(intensity: 0.45)
                                playerVM.toggleYouTubeCaptions()
                            }) {
                                Image(systemName: playerVM.youtubeCaptionsEnabled ? "captions.bubble.fill" : "captions.bubble")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(playerVM.youtubeCaptionsEnabled ? .yellow : .white)
                                    .padding(8)
                                    .background(Color.black.opacity(0.68))
                                    .clipShape(Circle())
                            }

                            // Fullscreen + Landscape Rotation Button
                            Button(action: {
                                HapticFeedback.tap(intensity: 0.5)
                                isFullscreenVideoPresented = true
                            }) {
                                Image(systemName: "arrow.up.left.and.arrow.down.right")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(.white)
                                    .padding(8)
                                    .background(Color.black.opacity(0.68))
                                    .clipShape(Circle())
                            }
                        }
                        .padding(10)
                    }
                    .padding(.horizontal, 18)
                    .frame(height: artworkSize)
                } else {
                    // Pure Artwork Carousel (Navidrome always, or YouTube when in Audio-Only mode)
                    artworkCarousel(current: current)
                }

                // Source-Aware Action Row below Artwork / Video
                if current.source == .youtube {
                    HStack(spacing: 10) {
                        // Like Button + Count
                        Button(action: {
                            HapticFeedback.tap()
                            playerVM.toggleYouTubeLike()
                        }) {
                            HStack(spacing: 5) {
                                Image(systemName: playerVM.youtubeIsLiked ? "hand.thumbsup.fill" : "hand.thumbsup")
                                    .font(.system(size: 14, weight: .semibold))
                                if let likes = playerVM.youtubeLikeCountText, !likes.isEmpty {
                                    Text(likes)
                                        .font(.caption.weight(.semibold))
                                } else {
                                    Text("Like")
                                        .font(.caption.weight(.semibold))
                                }
                            }
                            .foregroundColor(playerVM.youtubeIsLiked ? .pink : .white.opacity(0.9))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.14))
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)

                        // Comments Drawer Button
                        Button(action: {
                            HapticFeedback.tap(intensity: 0.5)
                            activeSubSheet = .youtubeComments
                        }) {
                            HStack(spacing: 5) {
                                Image(systemName: "text.bubble")
                                    .font(.system(size: 14, weight: .semibold))
                                Text(playerVM.youtubeComments.isEmpty ? "Comments" : "\(playerVM.youtubeComments.count)")
                                    .font(.caption.weight(.semibold))
                            }
                            .foregroundColor(.white.opacity(0.9))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.white.opacity(0.14))
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        // Hi-Res / Signal Path Badge (tappable)
                        Button(action: {
                            HapticFeedback.tap(intensity: 0.5)
                            activeSubSheet = .signalPath
                        }) {
                            Text(streamBadgeText(for: current))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(.white.opacity(0.9))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Color.white.opacity(0.14))
                                .clipShape(Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)

                        // Add to YouTube Playlist
                        if let vid = current.youtubeVideoId {
                            Button(action: {
                                HapticFeedback.tap(intensity: 0.5)
                                activeSubSheet = .addToYouTubePlaylist(videoId: vid, title: current.title)
                            }) {
                                Image(systemName: "text.badge.plus")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundColor(.white.opacity(0.85))
                                    .frame(width: 34, height: 34)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 22)
                    .padding(.top, 2)
                } else {
                    // Pure Navidrome Audio Row: Favorite (Left) | Hi-Res Signal Path Badge (Middle) | Song Info (Right)
                    HStack(spacing: 10) {
                        Button(action: {
                            HapticFeedback.tap()
                            playerVM.toggleStar(song: current)
                        }) {
                            Image(systemName: playerVM.isStarred(current) ? "heart.fill" : "heart")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundColor(playerVM.isStarred(current) ? .white : .white.opacity(0.7))
                                .frame(width: 36, height: 36)
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        Button(action: {
                            HapticFeedback.tap(intensity: 0.5)
                            activeSubSheet = .signalPath
                        }) {
                            Text(streamBadgeText(for: current))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(.white.opacity(0.9))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Color.white.opacity(0.14))
                                .clipShape(Capsule())
                                .contentShape(Capsule())
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        Button(action: {
                            HapticFeedback.tap(intensity: 0.5)
                            activeSubSheet = .songDetail(current)
                        }) {
                            Image(systemName: "info.circle")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundColor(.white.opacity(0.75))
                                .frame(width: 36, height: 36)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 26)
                    .padding(.top, 2)
                }
            } else {
                ArtworkImage(urlString: nil, cornerRadius: 18)
                    .frame(width: 270, height: 270)
            }

            Spacer(minLength: 4)

            // Title, Tappable Artist & Album (auto-scrolling when too long), Download Button
            if let current = song {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        MarqueeContainer(key: "title-\(current.id)-\(current.title)", minHeight: 27) {
                            Text(current.title)
                                .font(.system(size: 22, weight: .bold))
                                .foregroundColor(.white)
                                .lineLimit(1)
                        }

                        MarqueeContainer(key: "meta-\(current.id)-\(current.artist)-\(current.album ?? "")", minHeight: 20) {
                            HStack(spacing: 6) {
                                Button(action: {
                                    playerVM.navigateToArtist(for: current)
                                }) {
                                    Text(current.artist)
                                        .font(.system(size: 16, weight: .medium))
                                        .foregroundColor(.white.opacity(0.82))
                                        .lineLimit(1)
                                }
                                .buttonStyle(.plain)

                                if let album = current.album, !album.isEmpty {
                                    Text("•")
                                        .foregroundColor(.white.opacity(0.4))

                                    Button(action: {
                                        playerVM.navigateToAlbum(for: current)
                                    }) {
                                        Text(album)
                                            .font(.system(size: 15, weight: .regular))
                                            .foregroundColor(.white.opacity(0.6))
                                            .lineLimit(1)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Button(action: {
                        HapticFeedback.tap()
                        if cacheService.isDownloaded(current.id) {
                            cacheService.removeTrack(songId: current.id)
                        } else {
                            playerVM.downloadSong(current)
                        }
                    }) {
                        Image(systemName: cacheService.isDownloaded(current.id) ? "arrow.down.circle.fill" : "arrow.down.circle")
                            .font(.system(size: 21))
                            .foregroundColor(cacheService.isDownloaded(current.id) ? .white : .white.opacity(0.68))
                    }
                    .zIndex(1)
                }
                .padding(.horizontal, 26)
            }

            // Isolated Scrubber View
            NowPlayingScrubberView()

            // Main Transport Controls
            HStack(spacing: 30) {
                Button(action: {
                    HapticFeedback.tap()
                    playerVM.toggleShuffle()
                }) {
                    Image(systemName: "shuffle")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(playerVM.isShuffleEnabled ? .black : .white.opacity(0.6))
                        .frame(width: 34, height: 30)
                        .background(playerVM.isShuffleEnabled ? Color.white : Color.clear)
                        .cornerRadius(8)
                }

                Button(action: {
                    HapticFeedback.tap()
                    playerVM.prev()
                }) {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 28))
                        .foregroundColor(.white)
                }

                Button(action: {
                    HapticFeedback.playPause()
                    playerVM.togglePlayPause()
                }) {
                    Image(systemName: playerVM.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 36))
                        .foregroundColor(.black)
                        .frame(width: 72, height: 72)
                        .background(Color.white)
                        .clipShape(Circle())
                        .shadow(color: Color.black.opacity(0.25), radius: 12)
                }

                Button(action: {
                    HapticFeedback.tap()
                    playerVM.next()
                }) {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 28))
                        .foregroundColor(.white)
                }

                Button(action: {
                    HapticFeedback.tap()
                    playerVM.cycleRepeatMode()
                }) {
                    Image(systemName: playerVM.repeatMode.systemImage)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(playerVM.repeatMode == .off ? .white.opacity(0.6) : .black)
                        .frame(width: 34, height: 30)
                        .background(playerVM.repeatMode == .off ? Color.clear : Color.white)
                        .cornerRadius(8)
                }
            }

            // Volume / Server DAC / Jukebox Gain Slider
            VStack(spacing: 4) {
                if playerVM.isJukeboxMode {
                    HStack(spacing: 4) {
                        Image(systemName: playerVM.serverVolumeActive ? "hifispeaker.fill" : "server.rack")
                            .font(.system(size: 10))
                        Text(playerVM.serverVolumeActive
                             ? "DAC: \(playerVM.serverVolumeDeviceName ?? "Server Master Volume")"
                             : "Server Jukebox Volume")
                            .font(.system(size: 10, weight: .medium))
                            .lineLimit(1)
                    }
                    .foregroundColor(.white.opacity(0.55))
                }

                HStack(spacing: 12) {
                    Image(systemName: "speaker.fill")
                        .foregroundColor(.white.opacity(0.5))
                        .font(.system(size: 12))

                    Slider(
                        value: Binding(
                            get: { isDraggingVolume ? dragVolumeValue : playerVM.volume },
                            set: { newVal in
                                isDraggingVolume = true
                                dragVolumeValue = newVal
                                playerVM.setVolume(newVal)
                            }
                        ),
                        in: 0...1,
                        onEditingChanged: { editing in
                            if !editing {
                                playerVM.setVolume(dragVolumeValue)
                                isDraggingVolume = false
                            }
                        }
                    )
                    .tint(.white.opacity(0.85))

                    Image(systemName: "speaker.wave.3.fill")
                        .foregroundColor(.white.opacity(0.5))
                        .font(.system(size: 12))
                }
                .padding(.horizontal, 28)
            }
        }
    }

    // MARK: - 3-Card Animated Artwork Carousel

    @ViewBuilder
    private func artworkCarousel(current: Song) -> some View {
        ZStack {
            if let prev = prevSong, artworkDragOffset > 2 {
                carouselCard(urlString: prev.coverArt, offset: -carouselStep + artworkDragOffset, isPlayingScale: 1.0)
            }

            carouselCard(
                urlString: current.coverArt,
                offset: artworkDragOffset,
                isPlayingScale: playerVM.isPlaying ? 1.0 : 0.90
            )
            .animation(.spring(response: 0.42, dampingFraction: 0.76), value: playerVM.isPlaying)

            if let next = nextSong, artworkDragOffset < -2 {
                carouselCard(urlString: next.coverArt, offset: carouselStep + artworkDragOffset, isPlayingScale: 1.0)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 296)
        .clipped()
        .overlay(
            HorizontalPanOverlay(
                onChanged: { dx in
                    guard !isTransitioningArtwork else { return }
                    artworkDragOffset = dx
                },
                onEnded: { dx, vx in
                    guard !isTransitioningArtwork else { return }
                    if (dx < -65 || vx < -380) && nextSong != nil {
                        commitSwipeTransition(targetOffset: -carouselStep) {
                            playerVM.next()
                        }
                    } else if (dx > 65 || vx > 380) && prevSong != nil {
                        commitSwipeTransition(targetOffset: carouselStep) {
                            playerVM.prev()
                        }
                    } else {
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                            artworkDragOffset = 0
                        }
                    }
                }
            )
        )
    }

    private func carouselCard(urlString: String?, offset: CGFloat, isPlayingScale: CGFloat) -> some View {
        let progress = min(1.0, abs(offset) / carouselStep)
        let scale = isPlayingScale * (1.0 - 0.14 * progress)
        let opacity = 1.0 - 0.45 * Double(progress)
        let tiltAngle = -Double(offset / carouselStep) * 8.0

        return ArtworkImage(urlString: urlString, cornerRadius: 18)
            .frame(width: artworkSize, height: artworkSize)
            .shadow(color: Color.black.opacity(0.45), radius: 22, x: 0, y: 12)
            .scaleEffect(scale)
            .opacity(opacity)
            .rotation3DEffect(.degrees(tiltAngle), axis: (x: 0, y: 1, z: 0), perspective: 0.45)
            .offset(x: offset)
    }

    private func commitSwipeTransition(targetOffset: CGFloat, action: @escaping () -> Void) {
        isTransitioningArtwork = true
        HapticFeedback.tap()

        withAnimation(.easeOut(duration: 0.20)) {
            artworkDragOffset = targetOffset
        }

        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 210_000_000)
            var tx = Transaction()
            tx.disablesAnimations = true
            withTransaction(tx) {
                action()
                artworkDragOffset = 0
            }
            isTransitioningArtwork = false
        }
    }

    private func streamBadgeText(for song: Song) -> String {
        if networkMonitor.activeQuality == .original || playerVM.isPlayingFromOfflineCache || playerVM.isJukeboxMode {
            let codec = (song.suffix ?? playerVM.localPlayer.liveAudioSpecs.codec ?? "AUDIO").uppercased()
            var parts: [String] = [codec]
            if let bd = song.bitDepth ?? playerVM.localPlayer.liveAudioSpecs.bitDepth,
               let sr = song.formattedSampleRate {
                parts.append("\(bd)-bit/\(sr)")
            } else if let sr = song.formattedSampleRate {
                parts.append(sr)
            }
            if let br = song.bitRate, br > 0 {
                parts.append("\(br) kbps")
            }
            return parts.joined(separator: " • ")
        }
        return "\(networkMonitor.connectionType.rawValue) • \(networkMonitor.activeQuality.shortLabel)"
    }

    private var outputIconName: String {
        switch playerVM.outputMode {
        case .local: return "airplayaudio"
        case .jukebox: return "hifispeaker.2.fill"
        }
    }
}

private struct HorizontalPanOverlay: UIViewRepresentable {
    var onChanged: (CGFloat) -> Void
    var onEnded: (_ translationX: CGFloat, _ velocityX: CGFloat) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onChanged: onChanged, onEnded: onEnded)
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePan(_:)))
        pan.delegate = context.coordinator
        pan.cancelsTouchesInView = true
        view.addGestureRecognizer(pan)
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        context.coordinator.onChanged = onChanged
        context.coordinator.onEnded = onEnded
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onChanged: (CGFloat) -> Void
        var onEnded: (_ translationX: CGFloat, _ velocityX: CGFloat) -> Void

        init(
            onChanged: @escaping (CGFloat) -> Void,
            onEnded: @escaping (_ translationX: CGFloat, _ velocityX: CGFloat) -> Void
        ) {
            self.onChanged = onChanged
            self.onEnded = onEnded
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let v = pan.velocity(in: pan.view)
            return abs(v.x) > abs(v.y) * 1.15
        }

        @objc func handlePan(_ pan: UIPanGestureRecognizer) {
            let translationX = pan.translation(in: pan.view).x
            let velocityX = pan.velocity(in: pan.view).x
            switch pan.state {
            case .began, .changed:
                onChanged(translationX)
            case .ended, .cancelled, .failed:
                onEnded(translationX, velocityX)
            default:
                break
            }
        }
    }
}
