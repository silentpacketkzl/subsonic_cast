import SwiftUI

public struct SongDetailSheet: View {
    @EnvironmentObject var playerVM: PlayerViewModel
    @EnvironmentObject var libraryVM: LibraryViewModel
    @EnvironmentObject var cacheService: OfflineCacheService
    @EnvironmentObject var networkMonitor: NetworkMonitorService
    @Environment(\.dismiss) var dismiss

    let initialSong: Song
    @State private var song: Song
    @State private var mbInfo: MusicBrainzInfo?
    @State private var isLoadingMB: Bool = false

    public init(song: Song) {
        self.initialSong = song
        self._song = State(initialValue: song)
    }

    private var isStarred: Bool {
        playerVM.isStarred(song)
    }

    private var isDownloaded: Bool {
        cacheService.isDownloaded(song.id)
    }

    private var isCached: Bool {
        cacheService.isCached(song.id)
    }

    public var body: some View {
        NavigationStack {
            List {
                headerSection
                trackInfoSection
                technicalAudioSection
                musicBrainzSection
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Song Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                if let fresh = try? await libraryVM.subsonicService.getSong(songId: initialSong.id) {
                    self.song = fresh
                }
                isLoadingMB = true
                self.mbInfo = await ExternalIntegrationsService.shared.lookupMusicBrainz(song: song)
                isLoadingMB = false
            }
        }
    }

    private var headerSection: some View {
        Section {
            HStack(spacing: 14) {
                ArtworkImage(urlString: song.coverArt, cornerRadius: 12)
                    .frame(width: 76, height: 76)

                VStack(alignment: .leading, spacing: 4) {
                    Text(song.title)
                        .font(.headline)
                        .lineLimit(2)

                    Button(action: {
                        dismiss()
                        playerVM.navigateToLibrarySearch(query: song.artist, scope: .artist)
                    }) {
                        Text(song.artist)
                            .font(.subheadline.weight(.medium))
                            .foregroundColor(.pink)
                    }
                    .buttonStyle(.plain)

                    if let album = song.album, !album.isEmpty {
                        Button(action: {
                            dismiss()
                            playerVM.navigateToLibrarySearch(query: album, scope: .album)
                        }) {
                            Text(album)
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.vertical, 4)

            HStack(spacing: 10) {
                Button(action: {
                    playerVM.playTrack(song)
                    dismiss()
                }) {
                    Label("Play", systemImage: "play.fill")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(.pink)

                Button(action: {
                    playerVM.toggleStar(song: song)
                }) {
                    Label(isStarred ? "Favorited" : "Favorite", systemImage: isStarred ? "heart.fill" : "heart")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .tint(isStarred ? .pink : .secondary)

                Button(action: {
                    if isDownloaded {
                        cacheService.removeTrack(songId: song.id)
                    } else {
                        playerVM.downloadSong(song)
                    }
                }) {
                    Image(systemName: isDownloaded ? "trash" : "arrow.down.circle.fill")
                        .font(.title3)
                }
                .buttonStyle(.bordered)
                .tint(isDownloaded ? .red : .blue)
            }
        }
    }

    private var trackInfoSection: some View {
        Section(header: Text("Track Information")) {
            detailRow("Duration", song.formattedDuration)
            if let genre = song.genre, !genre.isEmpty {
                detailRow("Genre", genre)
            }
            if let year = song.year, year > 0 {
                detailRow("Year", String(year))
            }
            if let track = song.track {
                detailRow("Track #", "\(track)\(song.discNumber.map { " (Disc \($0))" } ?? "")")
            }
            if let playCount = song.playCount {
                detailRow("Play Count", "\(playCount)")
            }
            detailRow("Navidrome ID", song.id)
        }
    }

    private var technicalAudioSection: some View {
        Section(header: Text("Technical Audio & Offline")) {
            Group {
                let codec = song.suffix?.uppercased() ?? playerVM.localPlayer.liveAudioSpecs.codec ?? "Unknown"
                detailRow("Codec / Format", "\(codec)\(song.isLosslessCodec ? " (Lossless)" : "")")
                if let bd = song.bitDepth ?? playerVM.localPlayer.liveAudioSpecs.bitDepth, bd > 0 {
                    detailRow("Bit Depth", "\(bd)-bit")
                }
                if let sr = song.samplingRate ?? playerVM.localPlayer.liveAudioSpecs.sampleRateHz, sr > 0 {
                    detailRow("Sample Rate", "\(sr) Hz")
                }
                if let ch = song.channelCount ?? playerVM.localPlayer.liveAudioSpecs.channels, ch > 0 {
                    detailRow("Channels", ch == 2 ? "2 (Stereo)" : "\(ch)")
                }
                if let br = song.bitRate, br > 0 {
                    detailRow("Bitrate", "\(br) kbps")
                }
            }
            Group {
                if let mime = song.contentType {
                    detailRow("Content Type", mime)
                }
                if let size = song.sizeBytes, size > 0 {
                    let mb = Double(size) / (1024.0 * 1024.0)
                    detailRow("File Size", String(format: "%.2f MB", mb))
                }
                detailRow("Stream Profile", "\(networkMonitor.connectionType.rawValue) • \(networkMonitor.activeQuality.shortLabel)")
                detailRow("Offline Status", isDownloaded ? "Downloaded (Pinned)" : (isCached ? "Auto-Cached" : "Streaming Only"))
            }
        }
    }

    private var musicBrainzSection: some View {
        Section(header: Text("MusicBrainz Metadata")) {
            if isLoadingMB {
                HStack {
                    Text("Fetching MusicBrainz credits & tags...")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                    Spacer()
                    ProgressView()
                }
            } else if let mb = mbInfo, !mb.isEmpty {
                Group {
                    if let rec = mb.recordingMBID {
                        detailRow("Recording MBID", rec)
                    }
                    if let art = mb.artistMBID {
                        detailRow("Artist MBID", art)
                    }
                    if let rel = mb.releaseMBID {
                        detailRow("Release MBID", rel)
                    }
                    if let isrc = mb.isrc {
                        detailRow("ISRC", isrc)
                    }
                    if let label = mb.label {
                        detailRow("Record Label", label)
                    }
                }
                Group {
                    if let type = mb.artistType {
                        detailRow("Artist Type", type)
                    }
                    if let country = mb.artistCountry {
                        detailRow("Artist Country", country)
                    }
                    if let life = mb.lifeSpan {
                        detailRow("Active Years", life)
                    }
                    if let date = mb.releaseDate {
                        detailRow("Release Date", date)
                    }
                    if let relCountry = mb.releaseCountry {
                        detailRow("Release Country", relCountry)
                    }
                    if !mb.tags.isEmpty {
                        detailRow("Tags / Styles", mb.tags.joined(separator: ", "))
                    }
                }
            } else {
                Text("No MusicBrainz match found for this track.")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
        }
    }

    private func detailRow(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top) {
            Text(label)
                .foregroundColor(.secondary)
            Spacer()
            Text(value)
                .multilineTextAlignment(.trailing)
                .font(.subheadline)
                .textSelection(.enabled)
        }
    }
}
