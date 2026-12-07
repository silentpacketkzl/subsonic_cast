import SwiftUI

public struct LibraryView: View {
    @EnvironmentObject var libraryVM: LibraryViewModel
    @EnvironmentObject var playerVM: PlayerViewModel
    @EnvironmentObject var cacheService: OfflineCacheService

    private let columns = [
        GridItem(.flexible(), spacing: 14),
        GridItem(.flexible(), spacing: 14)
    ]

    private var isSearching: Bool {
        !libraryVM.librarySearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var body: some View {
        NavigationStack(path: $libraryVM.navigationDestinations) {
            ScrollView {
                if isSearching {
                    librarySearchResultsView
                } else {
                    libraryMenuView
                }
            }
            .navigationTitle("Library")
            .searchable(text: $libraryVM.librarySearchQuery, prompt: "Search Artists, Albums, Songs")
            .navigationDestination(for: LibraryDestination.self) { dest in
                switch dest {
                case .album(let album):
                    AlbumDetailView(album: album)
                        .id("album-\(album.id)")
                case .artist(let artist):
                    ArtistDetailView(artist: artist)
                        .id("artist-\(artist.id)")
                }
            }
            .refreshable {
                libraryVM.loadInitialData()
            }
        }
    }

    private var libraryMenuView: some View {
        VStack(alignment: .leading, spacing: 22) {
            VStack(spacing: 0) {
                Group {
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

                    NavigationLink(destination: SongsListView()) {
                        libraryMenuRow(icon: "music.note", title: "Songs", count: libraryVM.allSongs.count)
                    }
                    Divider().padding(.leading, 52)
                }

                Group {
                    NavigationLink(destination: GenresListView()) {
                        libraryMenuRow(icon: "guitars", title: "Music Types & Genres", count: libraryVM.genres.count)
                    }
                    Divider().padding(.leading, 52)

                    NavigationLink(destination: FavoritesView()) {
                        libraryMenuRow(icon: "heart.fill", title: "Favorites", count: libraryVM.starredSongs.count)
                    }
                    Divider().padding(.leading, 52)

                    NavigationLink(destination: OfflineDownloadsView()) {
                        libraryMenuRow(
                            icon: "arrow.down.circle.fill",
                            title: "Downloaded & Cached",
                            count: cacheService.records.count
                        )
                    }
                }
            }
            .background(Color.white.opacity(0.05))
            .cornerRadius(14)
            .padding(.horizontal)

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

    private var showSearchArtists: Bool {
        (libraryVM.librarySearchScope == .all || libraryVM.librarySearchScope == .artist) && !libraryVM.librarySearchArtists.isEmpty
    }

    private var showSearchAlbums: Bool {
        (libraryVM.librarySearchScope == .all || libraryVM.librarySearchScope == .album) && !libraryVM.librarySearchAlbums.isEmpty
    }

    private var showSearchSongs: Bool {
        (libraryVM.librarySearchScope == .all || libraryVM.librarySearchScope == .song) && !libraryVM.librarySearchSongs.isEmpty
    }

    private var librarySearchResultsView: some View {
        VStack(alignment: .leading, spacing: 18) {
            Picker("Scope", selection: $libraryVM.librarySearchScope) {
                ForEach(LibrarySearchScope.allCases) { scope in
                    Text(scope.rawValue).tag(scope)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)

            if libraryVM.isSearchingLibrary {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.top, 24)
            } else if !showSearchArtists && !showSearchAlbums && !showSearchSongs {
                VStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 38))
                        .foregroundColor(.secondary)
                    Text("No \(libraryVM.librarySearchScope == .all ? "results" : libraryVM.librarySearchScope.rawValue.lowercased()) for \"\(libraryVM.librarySearchQuery)\"")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 50)
            } else {
                if showSearchArtists {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Artists")
                            .font(.headline)
                            .padding(.horizontal)

                        ForEach(libraryVM.librarySearchArtists) { artist in
                            NavigationLink(destination: ArtistDetailView(artist: artist)) {
                                HStack(spacing: 12) {
                                    ArtworkImage(urlString: artist.coverArt, cornerRadius: 24, fallbackIcon: "music.mic")
                                        .frame(width: 48, height: 48)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(artist.name)
                                            .font(.headline)
                                            .foregroundColor(.primary)
                                        if let count = artist.albumCount {
                                            Text("\(count) albums")
                                                .font(.caption)
                                                .foregroundColor(.secondary)
                                        }
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                .padding(.horizontal)
                                .padding(.vertical, 6)
                            }
                        }
                    }
                }

                if showSearchAlbums {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Albums")
                            .font(.headline)
                            .padding(.horizontal)

                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(libraryVM.librarySearchAlbums) { album in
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
                        .padding(.horizontal)
                    }
                }

                if showSearchSongs {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Songs")
                            .font(.headline)
                            .padding(.horizontal)

                        LazyVStack(spacing: 2) {
                            ForEach(Array(libraryVM.librarySearchSongs.enumerated()), id: \.element.id) { idx, song in
                                SongRowView(song: song, onTap: {
                                    playerVM.playTrack(song, queue: libraryVM.librarySearchSongs, index: idx)
                                })
                            }
                        }
                        .padding(.horizontal, 6)
                    }
                }
            }
        }
        .padding(.vertical)
        .padding(.bottom, 95)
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

public struct SongsListView: View {
    @EnvironmentObject var libraryVM: LibraryViewModel
    @EnvironmentObject var playerVM: PlayerViewModel

    @State private var filterText: String = ""

    private var displayedSongs: [Song] {
        libraryVM.sortedAllSongs(matching: filterText)
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Button(action: {
                        if let first = displayedSongs.first {
                            playerVM.playTrack(first, queue: displayedSongs, index: 0)
                        }
                    }) {
                        Label("Play", systemImage: "play.fill")
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color.pink)
                            .foregroundColor(.white)
                            .cornerRadius(11)
                    }
                    .disabled(displayedSongs.isEmpty)

                    Button(action: {
                        playerVM.playShuffled(displayedSongs)
                    }) {
                        Label("Shuffle", systemImage: "shuffle")
                            .font(.subheadline.weight(.bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color.white.opacity(0.12))
                            .foregroundColor(.pink)
                            .cornerRadius(11)
                    }
                    .disabled(displayedSongs.isEmpty)

                    Menu {
                        ForEach(SongSortOption.allCases) { option in
                            Button(action: {
                                libraryVM.setSongSort(option)
                            }) {
                                HStack {
                                    Text(option.rawValue)
                                    if libraryVM.songSortOption == option {
                                        Image(systemName: libraryVM.songSortAscending ? "arrow.up" : "arrow.down")
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "arrow.up.arrow.down")
                            Text(libraryVM.songSortOption.rawValue)
                                .lineLimit(1)
                        }
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 10)
                        .background(Color.white.opacity(0.1))
                        .foregroundColor(.primary)
                        .cornerRadius(11)
                    }

                    Button(action: {
                        libraryVM.songSortAscending.toggle()
                    }) {
                        Image(systemName: libraryVM.songSortAscending ? "arrow.up" : "arrow.down")
                            .font(.caption.weight(.bold))
                            .padding(10)
                            .background(Color.white.opacity(0.1))
                            .foregroundColor(.pink)
                            .cornerRadius(11)
                    }
                }
                .padding(.horizontal)

                if libraryVM.isLoadingAllSongs && displayedSongs.isEmpty {
                    ProgressView("Loading library songs...")
                        .frame(maxWidth: .infinity)
                        .padding(.top, 50)
                } else {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(displayedSongs.enumerated()), id: \.element.id) { idx, song in
                            SongRowView(song: song, onTap: {
                                playerVM.playTrack(song, queue: displayedSongs, index: idx)
                            })
                        }
                    }
                    .padding(.horizontal, 6)
                }
            }
            .padding(.vertical)
            .padding(.bottom, 95)
        }
        .navigationTitle("Songs (\(displayedSongs.count))")
        .searchable(text: $filterText, prompt: "Filter songs by title, artist, album")
        .task {
            libraryVM.loadAllSongsIfNeeded()
        }
        .refreshable {
            libraryVM.loadAllSongsIfNeeded(force: true)
        }
    }
}

public struct OfflineDownloadsView: View {
    @EnvironmentObject var cacheService: OfflineCacheService
    @EnvironmentObject var playerVM: PlayerViewModel

    private var downloaded: [CachedTrackRecord] {
        cacheService.downloadedTracks
    }

    private var autoCached: [CachedTrackRecord] {
        cacheService.autoCachedTracks
    }

    public var body: some View {
        List {
            Section {
                HStack {
                    Text("Total Offline Storage")
                    Spacer()
                    Text(cacheService.formattedTotalSize)
                        .foregroundColor(.secondary)
                }
                HStack {
                    Text("Auto-Cache Limit")
                    Spacer()
                    Text(cacheService.autoCacheLimit == 0 ? "Off" : "Last \(cacheService.autoCacheLimit) songs")
                        .foregroundColor(.secondary)
                }
            }

            Section(header: Text("Downloaded (\(downloaded.count))")) {
                if downloaded.isEmpty {
                    Text("Use Download Offline on any song, album, or playlist.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(Array(downloaded.enumerated()), id: \.element.id) { idx, rec in
                        SongRowView(song: rec.song, onTap: {
                            let queue = downloaded.map { $0.song }
                            playerVM.playTrack(rec.song, queue: queue, index: idx)
                        })
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                cacheService.removeTrack(songId: rec.song.id)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            }

            Section(header: Text("Auto-Cached Recent (\(autoCached.count))")) {
                if autoCached.isEmpty {
                    Text("Recently played tracks are automatically cached here for offline playback.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                } else {
                    ForEach(Array(autoCached.enumerated()), id: \.element.id) { idx, rec in
                        SongRowView(song: rec.song, onTap: {
                            let queue = autoCached.map { $0.song }
                            playerVM.playTrack(rec.song, queue: queue, index: idx)
                        })
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                cacheService.removeTrack(songId: rec.song.id)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Offline Music")
        .safeAreaInset(edge: .bottom) {
            Color.clear.frame(height: playerVM.displayedSong != nil ? 76 : 10)
        }
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                if !cacheService.downloadedTracks.isEmpty {
                    Button("Play All") {
                        let songs = cacheService.downloadedTracks.map { $0.song }
                        if let first = songs.first {
                            playerVM.playTrack(first, queue: songs, index: 0)
                        }
                    }
                }
            }
        }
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
        .safeAreaInset(edge: .bottom) {
            Color.clear.frame(height: 76)
        }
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
        .safeAreaInset(edge: .bottom) {
            Color.clear.frame(height: 76)
        }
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
        .safeAreaInset(edge: .bottom) {
            Color.clear.frame(height: 76)
        }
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

                if libraryVM.starredSongs.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "heart")
                            .font(.system(size: 38))
                            .foregroundColor(.secondary)
                        Text("No Favorite Songs Yet")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 40)
                } else {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(libraryVM.starredSongs.enumerated()), id: \.element.id) { idx, song in
                            SongRowView(song: song, onTap: {
                                playerVM.playTrack(song, queue: libraryVM.starredSongs, index: idx)
                            })
                        }
                    }
                    .padding(.horizontal, 6)
                }
            }
            .padding(.vertical)
            .padding(.bottom, 90)
        }
        .navigationTitle("Favorites")
        .refreshable {
            await libraryVM.refreshStarred()
        }
    }
}
