import SwiftUI

public struct MiniPlayerView: View {
    @EnvironmentObject var playerVM: PlayerViewModel
    @EnvironmentObject var progress: PlaybackProgressModel

    private var activeBorderColor: Color {
        switch playerVM.outputMode {
        case .local: return Color.white.opacity(0.12)
        case .jukebox: return Color.green.opacity(0.55)
        case .pcCast: return Color.cyan.opacity(0.5)
        }
    }

    public var body: some View {
        if let song = playerVM.displayedSong {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    ArtworkImage(urlString: song.coverArt, cornerRadius: 8)
                        .frame(width: 44, height: 44)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(song.title)
                            .font(.system(size: 14, weight: .semibold))
                            .lineLimit(1)

                        HStack(spacing: 5) {
                            if playerVM.isJukeboxMode {
                                Image(systemName: "hifispeaker.2.fill")
                                    .font(.system(size: 10))
                                    .foregroundColor(.green)
                                Text("Jukebox • \(song.artist)")
                                    .font(.system(size: 12))
                                    .foregroundColor(.green)
                                    .lineLimit(1)
                            } else if playerVM.isCasting {
                                Image(systemName: "desktopcomputer")
                                    .font(.system(size: 10))
                                    .foregroundColor(.cyan)
                                Text("\(playerVM.activeDeviceName) • \(song.artist)")
                                    .font(.system(size: 12))
                                    .foregroundColor(.cyan)
                                    .lineLimit(1)
                            } else {
                                Text(song.artist)
                                    .font(.system(size: 12))
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    }

                    Spacer()

                    Button(action: {
                        HapticFeedback.tap(intensity: 0.55)
                        playerVM.isDevicePickerPresented = true
                    }) {
                        Image(systemName: playerVM.isJukeboxMode ? "hifispeaker.2.fill" : (playerVM.isCasting ? "desktopcomputer" : "airplayaudio"))
                            .font(.system(size: 17))
                            .foregroundColor(playerVM.isJukeboxMode ? .green : (playerVM.isCasting ? .cyan : .primary))
                            .padding(6)
                    }

                    Button(action: {
                        HapticFeedback.playPause()
                        playerVM.togglePlayPause()
                    }) {
                        Image(systemName: playerVM.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 20))
                            .foregroundColor(.primary)
                            .padding(6)
                    }

                    Button(action: {
                        HapticFeedback.tap()
                        playerVM.next()
                    }) {
                        Image(systemName: "forward.fill")
                            .font(.system(size: 17))
                            .foregroundColor(.primary)
                            .padding(6)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8)

                // Thin live progress bar
                GeometryReader { geo in
                    let pct = progress.duration > 0 ? min(1, max(0, progress.currentTime / progress.duration)) : 0
                    ZStack(alignment: .leading) {
                        Rectangle().fill(Color.white.opacity(0.08))
                        Rectangle()
                            .fill(playerVM.isJukeboxMode ? Color.green : Color.pink)
                            .frame(width: geo.size.width * pct)
                    }
                }
                .frame(height: 2)
            }
            .background(.ultraThinMaterial)
            .cornerRadius(14)
            .overlay(
                RoundedRectangle(cornerRadius: 14)
                    .stroke(activeBorderColor, lineWidth: 1)
            )
            .shadow(color: Color.black.opacity(0.35), radius: 12, x: 0, y: 5)
            .padding(.horizontal, 10)
            .onTapGesture {
                playerVM.isNowPlayingSheetPresented = true
            }
        }
    }
}
