import SwiftUI

public struct QueueView: View {
    @EnvironmentObject var playerVM: PlayerViewModel

    public var body: some View {
        VStack(spacing: 12) {
            // Queue Action Header
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(playerVM.isJukeboxMode ? "Navidrome Jukebox Queue" : "Playing Next")
                        .font(.headline)
                        .foregroundColor(.white)
                    Text("\(playerVM.activeQueue.count) tracks • \(playerVM.activeDeviceName)")
                        .font(.caption)
                        .foregroundColor(playerVM.isJukeboxMode ? .green : .white.opacity(0.6))
                }

                Spacer()

                if playerVM.isJukeboxMode {
                    Button(action: {
                        playerVM.jukeboxService.refreshFullState()
                    }) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(8)
                            .background(Color.white.opacity(0.14))
                            .clipShape(Circle())
                    }
                }

                Button(action: {
                    playerVM.toggleShuffle()
                }) {
                    Image(systemName: "shuffle")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(playerVM.isShuffleEnabled ? .black : .white)
                        .padding(8)
                        .background(playerVM.isShuffleEnabled ? Color.white : Color.white.opacity(0.14))
                        .clipShape(Circle())
                }

                Button(action: {
                    playerVM.clearQueue()
                }) {
                    Text("Clear")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.white.opacity(0.85))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Color.white.opacity(0.14))
                        .clipShape(Capsule())
                }
            }
            .padding(.horizontal, 22)
            .padding(.top, 8)

            if playerVM.activeQueue.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 40))
                        .foregroundColor(.white.opacity(0.3))
                    Text("Queue is Empty")
                        .font(.headline)
                        .foregroundColor(.white.opacity(0.8))
                    Text("Pick an album, track, or Smart Mix to start playing.")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.55))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(Array(playerVM.activeQueue.enumerated()), id: \.offset) { index, song in
                            let isCurrent = (index == playerVM.activeQueueIndex)
                            HStack(spacing: 12) {
                                ArtworkImage(urlString: song.coverArt, cornerRadius: 6)
                                    .frame(width: 42, height: 42)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(song.title)
                                        .font(.system(size: 15, weight: isCurrent ? .bold : .medium))
                                        .foregroundColor(isCurrent ? (playerVM.isJukeboxMode ? .green : .pink) : .white)
                                        .lineLimit(1)
                                    Text(song.artist)
                                        .font(.system(size: 12))
                                        .foregroundColor(.white.opacity(0.6))
                                        .lineLimit(1)
                                }

                                Spacer()

                                if isCurrent {
                                    Image(systemName: playerVM.isPlaying ? "waveform" : "pause.fill")
                                        .font(.system(size: 13))
                                        .foregroundColor(playerVM.isJukeboxMode ? .green : .pink)
                                } else {
                                    Text(song.formattedDuration)
                                        .font(.caption2)
                                        .foregroundColor(.white.opacity(0.5))
                                }

                                Button(action: {
                                    playerVM.removeFromQueue(at: index)
                                }) {
                                    Image(systemName: "minus.circle")
                                        .font(.system(size: 16))
                                        .foregroundColor(.white.opacity(0.45))
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 7)
                            .background(isCurrent ? Color.white.opacity(0.1) : Color.clear)
                            .cornerRadius(10)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                playerVM.jumpToQueueIndex(index)
                            }
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 24)
                }
            }
        }
    }
}
