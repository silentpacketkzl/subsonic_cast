import SwiftUI

public struct AlbumDetailView: View {
    @EnvironmentObject var libraryVM: LibraryViewModel
    @EnvironmentObject var playerVM: PlayerViewModel

    let album: Album
    @State private var songs: [Song] = []
    @State private var isLoading: Bool = true

    public var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                // Hero Artwork Header
                VStack(spacing: 14) {
                    ArtworkImage(urlString: album.coverArt, cornerRadius: 16)
                        .frame(width: 220, height: 220)
                        .shadow(color: Color.black.opacity(0.45), radius: 20, x: 0, y: 10)

                    VStack(spacing: 4) {
                        Text(album.title)
                            .font(.title2.bold())
                            .multilineTextAlignment(.center)
                            .padding(.horizontal)

                        if let artistId = album.artistId {
                            NavigationLink(destination: ArtistDetailView(artist: Artist(id: artistId, name: album.artist, coverArt: album.coverArt))) {
                                Text(album.artist)
                                    .font(.headline)
                                    .foregroundColor(.pink)
                            }
                        } else {
                            Text(album.artist)
                                .font(.headline)
                                .foregroundColor(.pink)
                        }

                        HStack(spacing: 8) {
                            if let genre = album.genre, !genre.isEmpty {
                                Text(genre.uppercased())
                            }
                            if let year = album.year, year > 0 {
                                Text("• \(String(year))")
                            }
                            if !album.formattedDuration.isEmpty {
                                Text("• \(album.formattedDuration)")
                            }
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.secondary)
                    }

                    // Play & Shuffle & Jukebox Action Row
                    HStack(spacing: 12) {
                        Button(action: {
                            if let first = songs.first {
                                playerVM.playTrack(first, queue: songs, index: 0)
                            }
                        }) {
                            Label("Play", systemImage: "play.fill")
                                .font(.subheadline.weight(.bold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Color.pink)
                                .foregroundColor(.white)
                                .cornerRadius(12)
                        }
                        .disabled(songs.isEmpty)

                        Button(action: {
                            playerVM.playShuffled(songs)
                        }) {
                            Label("Shuffle", systemImage: "shuffle")
                                .font(.subheadline.weight(.bold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Color.white.opacity(0.12))
                                .foregroundColor(.pink)
                                .cornerRadius(12)
                        }
                        .disabled(songs.isEmpty)

                        Button(action: {
                            playerVM.playOnJukebox(songs, startIndex: 0)
                        }) {
                            Image(systemName: "hifispeaker.2.fill")
                                .font(.subheadline.weight(.bold))
                                .padding(12)
                                .background(Color.green.opacity(0.18))
                                .foregroundColor(.green)
                                .cornerRadius(12)
                        }
                        .disabled(songs.isEmpty)

                        Button(action: {
                            playerVM.downloadSongs(songs)
                        }) {
                            Image(systemName: "arrow.down.circle.fill")
                                .font(.subheadline.weight(.bold))
                                .padding(12)
                                .background(Color.blue.opacity(0.18))
                                .foregroundColor(.blue)
                                .cornerRadius(12)
                        }
                        .disabled(songs.isEmpty)
                    }
                    .padding(.horizontal, 20)
                }
                .padding(.top, 8)

                // Tracklist
                if isLoading {
                    ProgressView()
                        .padding(.top, 30)
                } else if songs.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "opticaldisc")
                            .font(.largeTitle)
                            .foregroundColor(.secondary)
                        Text("No tracks found for this album")
                            .font(.subheadline.weight(.medium))
                            .foregroundColor(.secondary)
                    }
                    .padding(.top, 30)
                } else {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                            SongRowView(
                                song: song,
                                showArtwork: false,
                                trackNumber: song.track ?? (index + 1),
                                onTap: {
                                    playerVM.playTrack(song, queue: songs, index: index)
                                }
                            )
                        }
                    }
                    .padding(.horizontal, 6)
                }
            }
            .padding(.bottom, 100)
        }
        .navigationBarTitleDisplayMode(.inline)
        .task(id: album.id) {
            await loadAlbumTracks()
        }
    }

    private func loadAlbumTracks() async {
        songs = []
        isLoading = true
        defer { isLoading = false }

        if let direct = try? await libraryVM.subsonicService.getAlbumSongs(albumId: album.id),
           !direct.isEmpty {
            songs = direct
            return
        }

        // Fallback 1: check cached allSongs by albumId or album title + artist
        let localMatches = libraryVM.allSongs.filter { s in
            if let aid = s.albumId, aid == album.id { return true }
            if let aTitle = s.album, aTitle.caseInsensitiveCompare(album.title) == .orderedSame {
                return s.artist.localizedCaseInsensitiveContains(album.artist) || album.artist.isEmpty
            }
            return false
        }.sorted { ($0.discNumber ?? 1, $0.track ?? 0) < ($1.discNumber ?? 1, $1.track ?? 0) }
        if !localMatches.isEmpty {
            songs = localMatches
            return
        }

        // Fallback 2: Subsonic search for album title to find authoritative album ID
        if let searchRes = try? await libraryVM.subsonicService.searchAll(query: album.title) {
            if let matchedAlbum = searchRes.albums.first(where: {
                $0.title.caseInsensitiveCompare(album.title) == .orderedSame &&
                $0.artist.localizedCaseInsensitiveContains(album.artist)
            }) ?? searchRes.albums.first(where: {
                $0.title.caseInsensitiveCompare(album.title) == .orderedSame
            }) ?? searchRes.albums.first,
               matchedAlbum.id != album.id,
               let fetched = try? await libraryVM.subsonicService.getAlbumSongs(albumId: matchedAlbum.id),
               !fetched.isEmpty {
                songs = fetched
                return
            }

            let songMatches = searchRes.songs.filter {
                $0.album?.localizedCaseInsensitiveContains(album.title) == true
            }.sorted { ($0.discNumber ?? 1, $0.track ?? 0) < ($1.discNumber ?? 1, $1.track ?? 0) }
            if !songMatches.isEmpty {
                songs = songMatches
            }
        }
    }
}

public struct ArtistDetailView: View {
    @EnvironmentObject var libraryVM: LibraryViewModel
    @EnvironmentObject var playerVM: PlayerViewModel

    let artist: Artist
    @State private var albums: [Album] = []
    @State private var isLoading: Bool = true
    @State private var fanartAssets: FanartArtistAssets?
    @State private var biography: String?
    @State private var similarArtists: [Artist] = []

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14)
    ]

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Hero header (with Fanart.tv background & HD logo when available)
                ZStack(alignment: .bottomLeading) {
                    if let bgUrl = fanartAssets?.artistBackgroundUrl {
                        ArtworkImage(urlString: bgUrl, cornerRadius: 0)
                            .frame(height: 220)
                            .frame(maxWidth: .infinity)
                            .overlay(
                                LinearGradient(
                                    colors: [Color.clear, Color.black.opacity(0.88)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                    }

                    HStack(spacing: 16) {
                        ArtworkImage(
                            urlString: fanartAssets?.artistThumbUrl ?? artist.coverArt,
                            cornerRadius: 42,
                            fallbackIcon: "music.mic"
                        )
                        .frame(width: 84, height: 84)
                        .shadow(radius: 10)

                        VStack(alignment: .leading, spacing: 6) {
                            if let logoUrl = fanartAssets?.hdMusicLogoUrl {
                                ArtworkImage(urlString: logoUrl, cornerRadius: 4)
                                    .aspectRatio(contentMode: .fit)
                                    .frame(maxWidth: 220, maxHeight: 48, alignment: .leading)
                            } else {
                                Text(artist.name)
                                    .font(.title2.bold())
                            }
                            Text("\(albums.count) Albums")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 14)
                }

                if isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.top, 30)
                } else {
                    Text("Albums")
                        .font(.title3.bold())
                        .padding(.horizontal)

                    LazyVGrid(columns: columns, spacing: 18) {
                        ForEach(albums) { album in
                            NavigationLink(destination: AlbumDetailView(album: album)) {
                                VStack(alignment: .leading, spacing: 6) {
                                    ArtworkImage(urlString: album.coverArt, cornerRadius: 12)
                                        .aspectRatio(1, contentMode: .fit)
                                    Text(album.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundColor(.primary)
                                        .lineLimit(1)
                                    if let year = album.year, year > 0 {
                                        Text(String(year))
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal)

                    if let bio = biography, !bio.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("About")
                                .font(.title3.bold())
                            Text(bio)
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                                .lineSpacing(4)
                        }
                        .padding(.horizontal)
                    }

                    if !similarArtists.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Similar Artists")
                                .font(.title3.bold())
                                .padding(.horizontal)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 14) {
                                    ForEach(similarArtists) { sim in
                                        NavigationLink(destination: ArtistDetailView(artist: sim)) {
                                            VStack(spacing: 6) {
                                                ArtworkImage(urlString: sim.coverArt, cornerRadius: 36, fallbackIcon: "music.mic")
                                                    .frame(width: 72, height: 72)
                                                Text(sim.name)
                                                    .font(.caption.weight(.semibold))
                                                    .foregroundColor(.primary)
                                                    .lineLimit(1)
                                                    .frame(width: 78)
                                            }
                                        }
                                    }
                                }
                                .padding(.horizontal)
                            }
                        }
                    }
                }
            }
            .padding(.bottom, 100)
        }
        .navigationTitle(artist.name)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: artist.id) {
            albums = []
            biography = nil
            similarArtists = []
            fanartAssets = nil
            isLoading = true
            if let result = try? await libraryVM.subsonicService.getArtist(artistId: artist.id) {
                self.albums = result.albums
            }
            isLoading = false
            let info = await libraryVM.subsonicService.getArtistInfo(artistId: artist.id)
            self.biography = info.biography
            self.similarArtists = info.similarArtists
            self.fanartAssets = await ExternalIntegrationsService.shared.fetchFanartArtistAssets(
                artistName: artist.name,
                preferredMBID: info.musicBrainzId
            )
        }
    }
}

public struct PlaylistDetailView: View {
    @EnvironmentObject var libraryVM: LibraryViewModel
    @EnvironmentObject var playerVM: PlayerViewModel

    let playlist: Playlist
    @State private var songs: [Song] = []
    @State private var isLoading: Bool = true

    public var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                ArtworkImage(urlString: playlist.coverArt, cornerRadius: 16, fallbackIcon: "music.note.list")
                    .frame(width: 200, height: 200)
                    .shadow(color: .black.opacity(0.45), radius: 18, x: 0, y: 10)

                VStack(spacing: 4) {
                    Text(playlist.name)
                        .font(.title2.bold())
                        .multilineTextAlignment(.center)
                    Text("\(songs.count) songs • \(playlist.formattedDuration)")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }

                HStack(spacing: 12) {
                    Button(action: {
                        if let first = songs.first {
                            playerVM.playTrack(first, queue: songs, index: 0)
                        }
                    }) {
                        Label("Play", systemImage: "play.fill")
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color.pink)
                            .foregroundColor(.white)
                            .cornerRadius(12)
                    }
                    .disabled(songs.isEmpty)

                    Button(action: {
                        playerVM.playShuffled(songs)
                    }) {
                        Label("Shuffle", systemImage: "shuffle")
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color.white.opacity(0.12))
                            .foregroundColor(.pink)
                            .cornerRadius(12)
                    }
                    .disabled(songs.isEmpty)

                    Button(action: {
                        playerVM.playOnJukebox(songs, startIndex: 0)
                    }) {
                        Image(systemName: "hifispeaker.2.fill")
                            .font(.subheadline.weight(.bold))
                            .padding(12)
                            .background(Color.green.opacity(0.18))
                            .foregroundColor(.green)
                            .cornerRadius(12)
                    }
                    .disabled(songs.isEmpty)

                    Button(action: {
                        playerVM.downloadSongs(songs)
                    }) {
                        Image(systemName: "arrow.down.circle.fill")
                            .font(.subheadline.weight(.bold))
                            .padding(12)
                            .background(Color.blue.opacity(0.18))
                            .foregroundColor(.blue)
                            .cornerRadius(12)
                    }
                    .disabled(songs.isEmpty)
                }
                .padding(.horizontal, 20)

                if isLoading {
                    ProgressView().padding(.top, 24)
                } else {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(songs.enumerated()), id: \.element.id) { idx, song in
                            SongRowView(song: song, onTap: {
                                playerVM.playTrack(song, queue: songs, index: idx)
                            })
                        }
                    }
                    .padding(.horizontal, 6)
                }
            }
            .padding(.vertical)
            .padding(.bottom, 100)
        }
        .navigationBarTitleDisplayMode(.inline)
        .task(id: playlist.id) {
            songs = []
            isLoading = true
            let res = try? await libraryVM.subsonicService.getPlaylistSongs(playlistId: playlist.id)
            songs = res?.songs ?? []
            isLoading = false
        }
    }
}

public struct GenreDetailView: View {
    @EnvironmentObject var libraryVM: LibraryViewModel
    @EnvironmentObject var playerVM: PlayerViewModel

    let genre: Genre
    @State private var songs: [Song] = []
    @State private var isLoading: Bool = true
    @State private var savedBanner: String?

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(genre.name)
                        .font(.largeTitle.bold())
                    Text("\(genre.songCount) songs • \(genre.albumCount) albums")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                .padding(.horizontal)

                HStack(spacing: 12) {
                    Button(action: {
                        if let first = songs.first {
                            playerVM.playTrack(first, queue: songs, index: 0)
                        }
                    }) {
                        Label("Play", systemImage: "play.fill")
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(Color.pink)
                            .foregroundColor(.white)
                            .cornerRadius(12)
                    }
                    .disabled(songs.isEmpty)

                    Button(action: {
                        playerVM.playOnJukebox(songs, startIndex: 0)
                    }) {
                        Label("Jukebox", systemImage: "hifispeaker.2.fill")
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(Color.green.opacity(0.18))
                            .foregroundColor(.green)
                            .cornerRadius(12)
                    }
                    .disabled(songs.isEmpty)

                    Button(action: {
                        Task {
                            let mix = await libraryVM.generateAutoPlaylist(
                                strategy: .genreBlend,
                                selectedGenres: [genre.name],
                                size: 30
                            )
                            let ok = await libraryVM.saveGeneratedPlaylist(name: "\(genre.name) Auto Mix", songs: mix)
                            savedBanner = ok ? "Saved '\(genre.name) Auto Mix' to Navidrome Playlists" : "Unable to save playlist"
                        }
                    }) {
                        Image(systemName: "text.badge.plus")
                            .font(.subheadline.weight(.bold))
                            .padding(11)
                            .background(Color.white.opacity(0.12))
                            .foregroundColor(.white)
                            .cornerRadius(12)
                    }
                }
                .padding(.horizontal)

                if let banner = savedBanner {
                    Text(banner)
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.green)
                        .padding(.horizontal)
                }

                if isLoading {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.top, 30)
                } else {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(songs.enumerated()), id: \.element.id) { idx, song in
                            SongRowView(song: song, onTap: {
                                playerVM.playTrack(song, queue: songs, index: idx)
                            })
                        }
                    }
                    .padding(.horizontal, 6)
                }
            }
            .padding(.vertical)
            .padding(.bottom, 100)
        }
        .navigationBarTitleDisplayMode(.inline)
        .task {
            isLoading = true
            songs = (try? await libraryVM.subsonicService.getSongsByGenre(genre: genre.name, count: 60)) ?? []
            isLoading = false
        }
    }
}
