import SwiftUI

public struct SearchView: View {
    @EnvironmentObject var libraryVM: LibraryViewModel
    @EnvironmentObject var playerVM: PlayerViewModel

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    private let genreColors: [[Color]] = [
        [.pink, .purple],
        [.blue, .teal],
        [.orange, .red],
        [.indigo, .cyan],
        [.green, .mint],
        [.purple, .indigo]
    ]

    public var body: some View {
        NavigationStack {
            ScrollView {
                if libraryVM.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    // Apple Music-style Browse by Music Type / Genre grid
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Browse Music Types")
                            .font(.title3.bold())
                            .padding(.horizontal)

                        LazyVGrid(columns: columns, spacing: 12) {
                            ForEach(Array(libraryVM.genres.enumerated()), id: \.element.id) { idx, genre in
                                let colors = genreColors[idx % genreColors.count]
                                NavigationLink(destination: GenreDetailView(genre: genre)) {
                                    ZStack(alignment: .bottomLeading) {
                                        LinearGradient(
                                            colors: colors,
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                        .frame(height: 92)
                                        .cornerRadius(12)

                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(genre.name)
                                                .font(.headline.bold())
                                                .foregroundColor(.white)
                                                .lineLimit(1)
                                            Text("\(genre.songCount) songs")
                                                .font(.caption2)
                                                .foregroundColor(.white.opacity(0.85))
                                        }
                                        .padding(12)
                                    }
                                }
                            }
                        }
                        .padding(.horizontal)
                    }
                    .padding(.vertical)
                    .padding(.bottom, 90)
                } else if libraryVM.searchResults.isEmpty && libraryVM.searchAlbums.isEmpty && libraryVM.searchArtists.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 42))
                            .foregroundColor(.secondary)
                        Text("No results for \"\(libraryVM.searchQuery)\"")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 90)
                } else {
                    VStack(alignment: .leading, spacing: 20) {
                        if !libraryVM.searchArtists.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Artists")
                                    .font(.headline)
                                    .padding(.horizontal)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 14) {
                                        ForEach(libraryVM.searchArtists) { artist in
                                            NavigationLink(destination: ArtistDetailView(artist: artist)) {
                                                VStack(spacing: 6) {
                                                    ArtworkImage(urlString: artist.coverArt, cornerRadius: 36, fallbackIcon: "music.mic")
                                                        .frame(width: 72, height: 72)
                                                    Text(artist.name)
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

                        if !libraryVM.searchAlbums.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Albums")
                                    .font(.headline)
                                    .padding(.horizontal)

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 14) {
                                        ForEach(libraryVM.searchAlbums) { album in
                                            NavigationLink(destination: AlbumDetailView(album: album)) {
                                                VStack(alignment: .leading, spacing: 5) {
                                                    ArtworkImage(urlString: album.coverArt, cornerRadius: 10)
                                                        .frame(width: 124, height: 124)
                                                    Text(album.title)
                                                        .font(.caption.weight(.semibold))
                                                        .foregroundColor(.primary)
                                                        .lineLimit(1)
                                                        .frame(width: 124, alignment: .leading)
                                                    Text(album.artist)
                                                        .font(.caption2)
                                                        .foregroundColor(.secondary)
                                                        .lineLimit(1)
                                                        .frame(width: 124, alignment: .leading)
                                                }
                                            }
                                        }
                                    }
                                    .padding(.horizontal)
                                }
                            }
                        }

                        if !libraryVM.searchResults.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Songs")
                                    .font(.headline)
                                    .padding(.horizontal)

                                LazyVStack(spacing: 2) {
                                    ForEach(Array(libraryVM.searchResults.enumerated()), id: \.element.id) { index, song in
                                        SongRowView(song: song, onTap: {
                                            playerVM.playTrack(song, queue: libraryVM.searchResults, index: index)
                                        })
                                    }
                                }
                                .padding(.horizontal, 6)
                            }
                        }
                    }
                    .padding(.vertical)
                    .padding(.bottom, 95)
                }
            }
            .navigationTitle("Search")
            .searchable(text: $libraryVM.searchQuery, prompt: "Artists, Albums, Songs, Genres")
        }
    }
}
