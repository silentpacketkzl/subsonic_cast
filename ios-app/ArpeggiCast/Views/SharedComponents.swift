import SwiftUI

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b) = (250, 45, 72)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255.0,
            green: Double(g) / 255.0,
            blue: Double(b) / 255.0,
            opacity: 1.0
        )
    }
}

public struct ArtworkImage: View {
    let urlString: String?
    var cornerRadius: CGFloat = 10
    var fallbackIcon: String = "music.note"

    public init(urlString: String?, cornerRadius: CGFloat = 10, fallbackIcon: String = "music.note") {
        self.urlString = urlString
        self.cornerRadius = cornerRadius
        self.fallbackIcon = fallbackIcon
    }

    public var body: some View {
        Group {
            if let urlString = urlString, let url = URL(string: urlString) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                    case .failure(_), .empty:
                        placeholder
                    @unknown default:
                        placeholder
                    }
                }
            } else {
                placeholder
            }
        }
        .cornerRadius(cornerRadius)
        .clipped()
    }

    private var placeholder: some View {
        ZStack {
            LinearGradient(
                colors: [Color.white.opacity(0.12), Color.white.opacity(0.04)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Image(systemName: fallbackIcon)
                .foregroundColor(.white.opacity(0.35))
        }
    }
}

public struct SongRowView: View {
    @EnvironmentObject var playerVM: PlayerViewModel
    @EnvironmentObject var libraryVM: LibraryViewModel

    let song: Song
    var showArtwork: Bool = true
    var trackNumber: Int? = nil
    var onTap: () -> Void
    var onStartRadio: ((Song) -> Void)? = nil

    private var isCurrent: Bool {
        playerVM.displayedSong?.id == song.id
    }

    public var body: some View {
        HStack(spacing: 12) {
            if showArtwork {
                ArtworkImage(urlString: song.coverArt, cornerRadius: 8)
                    .frame(width: 48, height: 48)
            } else if let num = trackNumber {
                Text("\(num)")
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundColor(isCurrent ? .pink : .secondary)
                    .frame(width: 26, alignment: .center)
            }

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    if isCurrent {
                        Image(systemName: playerVM.isPlaying ? "waveform" : "pause.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(playerVM.isJukeboxMode ? .green : .pink)
                    }
                    Text(song.title)
                        .font(.system(size: 15, weight: isCurrent ? .semibold : .medium))
                        .foregroundColor(isCurrent ? (playerVM.isJukeboxMode ? .green : .pink) : .primary)
                        .lineLimit(1)
                }

                HStack(spacing: 6) {
                    Text(song.artist)
                        .font(.system(size: 13))
                        .foregroundColor(.secondary)
                        .lineLimit(1)

                    if let genre = song.genre, !genre.isEmpty {
                        Text("• \(genre)")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary.opacity(0.75))
                            .lineLimit(1)
                    }
                }
            }

            Spacer()

            if song.starred {
                Image(systemName: "heart.fill")
                    .font(.system(size: 12))
                    .foregroundColor(.pink)
            }

            Text(song.formattedDuration)
                .font(.caption)
                .foregroundColor(.secondary)
                .monospacedDigit()

            Menu {
                Button {
                    onTap()
                } label: {
                    Label("Play Now", systemImage: "play.fill")
                }

                Button {
                    playerVM.playNext(song)
                } label: {
                    Label("Play Next", systemImage: "text.insert")
                }

                Button {
                    playerVM.addToQueue(song)
                } label: {
                    Label(playerVM.isJukeboxMode ? "Add to Jukebox Queue" : "Add to Queue", systemImage: "text.append")
                }

                Button {
                    playerVM.playOnJukebox([song], startIndex: 0)
                } label: {
                    Label("Play on Navidrome Jukebox", systemImage: "hifispeaker.fill")
                }

                if let onStartRadio = onStartRadio {
                    Button {
                        onStartRadio(song)
                    } label: {
                        Label("Create Song Radio", systemImage: "dot.radiowaves.left.and.right")
                    }
                }

                Button {
                    playerVM.toggleStar(song: song)
                } label: {
                    Label(song.starred ? "Remove Favorite" : "Favorite", systemImage: song.starred ? "heart.slash" : "heart")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.secondary)
                    .frame(width: 28, height: 28)
            }
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 12)
        .background(isCurrent ? Color.white.opacity(0.07) : Color.clear)
        .cornerRadius(10)
        .contentShape(Rectangle())
        .onTapGesture {
            onTap()
        }
    }
}
