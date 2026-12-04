import SwiftUI

private struct NowPlayingScrubberView: View {
    @EnvironmentObject var playerVM: PlayerViewModel
    @EnvironmentObject var progress: PlaybackProgressModel

    @State private var isDraggingScrubber: Bool = false
    @State private var dragScrubberValue: Double = 0

    var body: some View {
        VStack(spacing: 6) {
            Slider(
                value: Binding(
                    get: { isDraggingScrubber ? dragScrubberValue : min(progress.currentTime, max(1, progress.duration)) },
                    set: { newValue in
                        isDraggingScrubber = true
                        dragScrubberValue = newValue
                    }
                ),
                in: 0...max(1, progress.duration),
                onEditingChanged: { isEditing in
                    if !isEditing {
                        playerVM.seek(to: dragScrubberValue)
                        isDraggingScrubber = false
                    }
                }
            )
            .tint(.white)

            HStack {
                Text(formatSeconds(isDraggingScrubber ? dragScrubberValue : progress.currentTime))
                    .font(.caption.monospacedDigit())
                    .foregroundColor(.white.opacity(0.6))
                Spacer()
                if playerVM.isJukeboxMode {
                    Text("SERVER JUKEBOX")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.green)
                } else if playerVM.isPlayingFromOfflineCache {
                    Text("OFFLINE CACHED")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.blue)
                } else if playerVM.localPlayer.isGaplessArmed {
                    Text("GAPLESS READY")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.cyan.opacity(0.9))
                }
                Spacer()
                Text("-" + formatSeconds(max(0, progress.duration - (isDraggingScrubber ? dragScrubberValue : progress.currentTime))))
                    .font(.caption.monospacedDigit())
                    .foregroundColor(.white.opacity(0.6))
            }
        }
        .padding(.horizontal, 26)
    }

    private func formatSeconds(_ seconds: Double) -> String {
        guard seconds > 0 && !seconds.isNaN && !seconds.isInfinite else { return "0:00" }
        let total = Int(seconds)
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }
}

public struct NowPlayingSheet: View {
    public enum PanelMode {
        case player
        case lyrics
        case queue
    }

    @EnvironmentObject var playerVM: PlayerViewModel
    @EnvironmentObject var cacheService: OfflineCacheService
    @EnvironmentObject var networkMonitor: NetworkMonitorService
    @Environment(\.dismiss) var dismiss

    @State private var panelMode: PanelMode = .player
    @State private var isDraggingVolume: Bool = false
    @State private var dragVolumeValue: Float = 0.8
    @State private var artworkDragOffset: CGFloat = 0

    private var song: Song? {
        playerVM.displayedSong
    }

    public var body: some View {
        ZStack {
            // Dynamic Apple Music-style ambient glow
            ZStack {
                Color.black
                RadialGradient(
                    colors: [
                        playerVM.colorExtractor.primaryColor.opacity(0.72),
                        playerVM.colorExtractor.secondaryColor.opacity(0.45),
                        Color.black.opacity(0.95)
                    ],
                    center: .topLeading,
                    startRadius: 20,
                    endRadius: 560
                )
                RadialGradient(
                    colors: [
                        playerVM.colorExtractor.secondaryColor.opacity(0.55),
                        Color.clear
                    ],
                    center: .bottomTrailing,
                    startRadius: 20,
                    endRadius: 460
                )
            }
            .ignoresSafeArea()

            VStack(spacing: 14) {
                // Drag Handle
                Capsule()
                    .fill(Color.white.opacity(0.3))
                    .frame(width: 38, height: 5)
                    .padding(.top, 10)

                // Top Header Bar
                HStack {
                    Button(action: { dismiss() }) {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundColor(.white.opacity(0.8))
                            .frame(width: 36, height: 36)
                    }

                    Spacer()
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
                                    .foregroundColor(.white.opacity(0.75))
                                    .lineLimit(1)
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer()
                        Button(action: { playerVM.togglePlayPause() }) {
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

                // Bottom Apple Music-Style Action Bar (Lyrics | Signal Path | Output | Queue)
                HStack(spacing: 30) {
                    Button(action: {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            panelMode = (panelMode == .lyrics) ? .player : .lyrics
                        }
                    }) {
                        Image(systemName: panelMode == .lyrics ? "quote.bubble.fill" : "quote.bubble")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundColor(panelMode == .lyrics ? .black : .white.opacity(0.85))
                            .frame(width: 42, height: 34)
                            .background(panelMode == .lyrics ? Color.white : Color.clear)
                            .cornerRadius(10)
                    }

                    Button(action: {
                        playerVM.isSignalPathPresented = true
                    }) {
                        Image(systemName: "waveform.path.ecg")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundColor(.cyan.opacity(0.9))
                            .frame(width: 42, height: 34)
                    }

                    Button(action: {
                        playerVM.isDevicePickerPresented = true
                    }) {
                        Image(systemName: outputIconName)
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundColor(playerVM.isRemoteOutput ? outputAccentColor : .white.opacity(0.85))
                            .frame(width: 42, height: 34)
                    }

                    Button(action: {
                        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                            panelMode = (panelMode == .queue) ? .player : .queue
                        }
                    }) {
                        Image(systemName: "list.bullet")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundColor(panelMode == .queue ? .black : .white.opacity(0.85))
                            .frame(width: 42, height: 34)
                            .background(panelMode == .queue ? Color.white : Color.clear)
                            .cornerRadius(10)
                    }
                }
                .padding(.bottom, 16)
            }
        }
        .sheet(isPresented: $playerVM.isDevicePickerPresented) {
            DevicePickerSheet()
        }
        .sheet(isPresented: $playerVM.isSignalPathPresented) {
            SignalPathSheet()
        }
        .sheet(item: $playerVM.inspectedSong) { inspected in
            SongDetailSheet(song: inspected)
        }
        .onAppear {
            dragVolumeValue = playerVM.volume
            if let s = song {
                playerVM.colorExtractor.updateColors(from: s.coverArt)
                playerVM.loadLyricsIfNeeded(for: s)
            }
        }
    }

    private var playerPanel: some View {
        VStack(spacing: 16) {
            Spacer(minLength: 4)

            if let current = song {
                ArtworkImage(urlString: current.coverArt, cornerRadius: 18)
                    .frame(width: 280, height: 280)
                    .shadow(color: Color.black.opacity(0.55), radius: 26, x: 0, y: 14)
                    .scaleEffect(playerVM.isPlaying ? 1.0 : 0.88)
                    .offset(x: artworkDragOffset)
                    .opacity(1.0 - min(0.45, abs(Double(artworkDragOffset)) / 320.0))
                    .animation(.spring(response: 0.45, dampingFraction: 0.72), value: playerVM.isPlaying)
                    .gesture(
                        DragGesture(minimumDistance: 20)
                            .onChanged { value in
                                if abs(value.translation.width) > abs(value.translation.height) {
                                    artworkDragOffset = value.translation.width * 0.75
                                }
                            }
                            .onEnded { value in
                                let dx = value.translation.width
                                let predicted = value.predictedEndTranslation.width
                                if abs(dx) > abs(value.translation.height) {
                                    if dx < -70 || predicted < -140 {
                                        playerVM.next()
                                    } else if dx > 70 || predicted > 140 {
                                        playerVM.prev()
                                    }
                                }
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.78)) {
                                    artworkDragOffset = 0
                                }
                            }
                    )

                // Below Album Art: Favorite (Left) | Format & Bitrate (Middle) | Song Info (Right)
                HStack(spacing: 10) {
                    Button(action: {
                        playerVM.toggleStar(song: current)
                    }) {
                        Image(systemName: playerVM.isStarred(current) ? "heart.fill" : "heart")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundColor(playerVM.isStarred(current) ? .pink : .white.opacity(0.85))
                            .frame(width: 36, height: 36)
                    }

                    Spacer()

                    Button(action: {
                        playerVM.isSignalPathPresented = true
                    }) {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(current.isLosslessCodec ? Color.cyan : Color.green)
                                .frame(width: 6, height: 6)
                            Text(streamBadgeText(for: current))
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(.white.opacity(0.92))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.white.opacity(0.14))
                        .clipShape(Capsule())
                    }

                    Spacer()

                    Button(action: {
                        playerVM.inspectedSong = current
                    }) {
                        Image(systemName: "info.circle")
                            .font(.system(size: 20, weight: .semibold))
                            .foregroundColor(.white.opacity(0.85))
                            .frame(width: 36, height: 36)
                    }
                }
                .padding(.horizontal, 26)
                .padding(.top, 2)
            } else {
                ArtworkImage(urlString: nil, cornerRadius: 18)
                    .frame(width: 270, height: 270)
            }

            Spacer(minLength: 4)

            // Title, Tappable Artist & Album, Download Button
            if let current = song {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(current.title)
                            .font(.system(size: 22, weight: .bold))
                            .foregroundColor(.white)
                            .lineLimit(1)

                        HStack(spacing: 6) {
                            Button(action: {
                                playerVM.navigateToArtist(for: current)
                            }) {
                                Text(current.artist)
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundColor(.pink)
                                    .lineLimit(1)
                            }
                            .buttonStyle(.plain)

                            if let album = current.album, !album.isEmpty {
                                Text("•")
                                    .foregroundColor(.white.opacity(0.45))

                                Button(action: {
                                    playerVM.navigateToAlbum(for: current)
                                }) {
                                    Text(album)
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundColor(.white.opacity(0.78))
                                        .lineLimit(1)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Spacer()

                    Button(action: {
                        if cacheService.isDownloaded(current.id) {
                            cacheService.removeTrack(songId: current.id)
                        } else {
                            playerVM.downloadSong(current)
                        }
                    }) {
                        Image(systemName: cacheService.isDownloaded(current.id) ? "arrow.down.circle.fill" : "arrow.down.circle")
                            .font(.system(size: 21))
                            .foregroundColor(cacheService.isDownloaded(current.id) ? .blue : .white.opacity(0.78))
                    }
                }
                .padding(.horizontal, 26)
            }

            // Isolated Scrubber View
            NowPlayingScrubberView()

            // Main Transport Controls
            HStack(spacing: 30) {
                Button(action: { playerVM.toggleShuffle() }) {
                    Image(systemName: "shuffle")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(playerVM.isShuffleEnabled ? .pink : .white.opacity(0.55))
                }

                Button(action: { playerVM.prev() }) {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 28))
                        .foregroundColor(.white)
                }

                Button(action: { playerVM.togglePlayPause() }) {
                    Image(systemName: playerVM.isPlaying ? "pause.fill" : "play.fill")
                        .font(.system(size: 36))
                        .foregroundColor(.black)
                        .frame(width: 72, height: 72)
                        .background(Color.white)
                        .clipShape(Circle())
                        .shadow(color: Color.white.opacity(0.22), radius: 12)
                }

                Button(action: { playerVM.next() }) {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 28))
                        .foregroundColor(.white)
                }

                Button(action: { playerVM.cycleRepeatMode() }) {
                    Image(systemName: playerVM.repeatMode.systemImage)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(playerVM.repeatMode == .off ? .white.opacity(0.55) : .pink)
                }
            }

            // Volume / Jukebox Gain Slider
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
                            if playerVM.isJukeboxMode {
                                playerVM.setVolume(newVal)
                            }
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
                .tint(.white.opacity(0.8))

                Image(systemName: "speaker.wave.3.fill")
                    .foregroundColor(.white.opacity(0.5))
                    .font(.system(size: 12))
            }
            .padding(.horizontal, 28)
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
        case .pcCast: return "desktopcomputer"
        }
    }

    private var outputAccentColor: Color {
        switch playerVM.outputMode {
        case .local: return .white.opacity(0.9)
        case .jukebox: return .green
        case .pcCast: return .cyan
        }
    }
}
