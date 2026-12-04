import SwiftUI

public struct LibraryView: View {
    @EnvironmentObject var libraryVM: LibraryViewModel
    @EnvironmentObject var playerVM: PlayerViewModel

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14)
    ]

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    // Apple Music Library Menu List
                    VStack(spacing: 0) {
                        NavigationLink(destination: PlaylistsListView()) {
                            libraryMenuRow(icon: "music.note.list", title: "Playlists", count: libraryVM.playlists.count)
                        }
                        Divider().padding(.leading, 52)

                        NavigationLink(destination: ArtistsListView()) {
                            libraryMenuRow(icon: "music.mic", title: "Artists", count: libraryVM.artists.count)
                        }
                        Divider().padding(.leading, 52)

                        NavigationLink(destination: AlbumsGridView(title: "Albums", albums: libraryVM.albums)) {
                            libraryMenuRow(icon: "square.stack", title: "Albums", count: libraryVM.albums.count)
                        }
                        Divider().padding(.leading, 52)

                        NavigationLink(destination: GenresListView()) {
                            libraryMenuRow(icon: "guitars", title: "Music Types & Genres", count: libraryVM.genres.count)
                        }
                        Divider().padding(.leading, 52)

                        NavigationLink(destination: FavoritesView()) {
                            libraryMenuRow(icon: "heart.fill", title: "Favorites", count: libraryVM.starredSongs.count)
                        }
                    }
                    .background(Color.white.opacity(0.05))
                    .cornerRadius(14)
                    .padding(.horizontal)

                    // Recently Added Grid
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Recently Added")
                            .font(.title2.bold())
                            .padding(.horizontal)

                        LazyVGrid(columns: columns, spacing: 16) {
                            ForEach(libraryVM.newestAlbums) { album in
                                NavigationLink(destination: AlbumDetailView(album: album)) {
                                    VStack(alignment: .leading, spacing: 6) {
                                        ArtworkImage(urlString: album.coverArt, cornerRadius: 12)
                                            .aspectRatio(1, contentMode: .fit)
                                            .shadow(color: .black.opacity(0.3), radius: 6, x: 0, y: 3)

                                        Text(album.title)
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundColor(.primary)
                                            .lineLimit(1)

                                        Text(album.artist)
                                            .font(.system(size: 12))
                                            .foregroundColor(.secondary)
                                            .lineLimit(1)
                                    }
                                }
                            }
                        }
                        .padding(.horizontal)
                    }
                }
                .padding(.vertical)
                .padding(.bottom, 90)
            }
            .navigationTitle("Library")
            .refreshable {
                libraryVM.loadInitialData()
            }
        }
    }

    private func libraryMenuRow(icon: String, title: String, count: Int) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundColor(.pink)
                .frame(width: 26)
            Text(title)
                .font(.system(size: 17, weight: .regular))
                .foregroundColor(.primary)
            Spacer()
            if count > 0 {
                Text("\(count)")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundColor(.secondary.opacity(0.6))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 13)
        .contentShape(Rectangle())
    }
}

public struct PlaylistsListView: View {
    @EnvironmentObject var libraryVM: LibraryViewModel

    public var body: some View {
        List(libraryVM.playlists) { playlist in
            NavigationLink(destination: PlaylistDetailView(playlist: playlist)) {
                HStack(spacing: 12) {
                    ArtworkImage(urlString: playlist.coverArt, cornerRadius: 8, fallbackIcon: "music.note.list")
                        .frame(width: 52, height: 52)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(playlist.name)
                            .font(.headline)
                        Text("\(playlist.songCount) songs • \(playlist.formattedDuration)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .listStyle(.plain)
        .navigationTitle("Playlists")
        .refreshable {
            await libraryVM.refreshPlaylists()
        }
    }
}

public struct ArtistsListView: View {
    @EnvironmentObject var libraryVM: LibraryViewModel
    @State private var filterText: String = ""

    private var filtered: [Artist] {
        if filterText.isEmpty { return libraryVM.artists }
        return libraryVM.artists.filter { $0.name.localizedCaseInsensitiveContains(filterText) }
    }

    public var body: some View {
        List(filtered) { artist in
            NavigationLink(destination: ArtistDetailView(artist: artist)) {
                HStack(spacing: 12) {
                    ArtworkImage(urlString: artist.coverArt, cornerRadius: 24, fallbackIcon: "music.mic")
                        .frame(width: 48, height: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(artist.name)
                            .font(.headline)
                        if let count = artist.albumCount {
                            Text("\(count) albums")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    }
                }
                .padding(.vertical, 3)
            }
        }
        .listStyle(.plain)
        .navigationTitle("Artists")
        .searchable(text: $filterText, prompt: "Filter artists")
    }
}

public struct AlbumsGridView: View {
    let title: String
    let albums: [Album]

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14)
    ]

    public var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(albums) { album in
                    NavigationLink(destination: AlbumDetailView(album: album)) {
                        VStack(alignment: .leading, spacing: 6) {
                            ArtworkImage(urlString: album.coverArt, cornerRadius: 12)
                                .aspectRatio(1, contentMode: .fit)
                            Text(album.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.primary)
                                .lineLimit(1)
                            Text(album.artist)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            }
            .padding()
            .padding(.bottom, 90)
        }
        .navigationTitle(title)
    }
}

public struct GenresListView: View {
    @EnvironmentObject var libraryVM: LibraryViewModel

    public var body: some View {
        List(libraryVM.genres) { genre in
            NavigationLink(destination: GenreDetailView(genre: genre)) {
                HStack {
                    Image(systemName: "guitars.fill")
                        .foregroundColor(.pink)
                        .frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(genre.name)
                            .font(.headline)
                        Text("\(genre.songCount) songs • \(genre.albumCount) albums")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .listStyle(.plain)
        .navigationTitle("Music Types")
    }
}

public struct FavoritesView: View {
    @EnvironmentObject var libraryVM: LibraryViewModel
    @EnvironmentObject var playerVM: PlayerViewModel

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Button(action: {
                        if let first = libraryVM.starredSongs.first {
                            playerVM.playTrack(first, queue: libraryVM.starredSongs, index: 0)
                        }
                    }) {
                        Label("Play All", systemImage: "play.fill")
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(Color.pink)
                            .foregroundColor(.white)
                            .cornerRadius(12)
                    }
                    .disabled(libraryVM.starredSongs.isEmpty)

                    Button(action: {
                        playerVM.playOnJukebox(libraryVM.starredSongs, startIndex: 0)
                    }) {
                        Label("Jukebox", systemImage: "hifispeaker.2.fill")
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(Color.green.opacity(0.18))
                            .foregroundColor(.green)
                            .cornerRadius(12)
                    }
                    .disabled(libraryVM.starredSongs.isEmpty)
                }
                .padding(.horizontal)

                LazyVStack(spacing: 2) {
                    ForEach(Array(libraryVM.starredSongs.enumerated()), id: \.element.id) { idx, song in
                        SongRowView(song: song, onTap: {
                            playerVM.playTrack(song, queue: libraryVM.starredSongs, index: idx)
                        })
                    }
                }
                .padding(.horizontal, 6)
            }
            .padding(.vertical)
            .padding(.bottom, 90)
        }
        .navigationTitle("Favorites")
    }
}
