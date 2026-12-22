import SwiftUI

public struct ListenNowView: View {
    @EnvironmentObject var libraryVM: LibraryViewModel
    @EnvironmentObject var playerVM: PlayerViewModel
    @ObservedObject private var ytAccount = YouTubeAccountService.shared

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    // Jukebox Quick Control Banner
                    jukeboxBanner

                    // YouTube Music Hub & Playlists (moved into Home / Listen Now)
                    youtubeHomeSection

                    // Made For You Smart Mixes
                    if !libraryVM.smartMixPresets.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Made For You")
                                .font(.title2.bold())
                                .padding(.horizontal)

                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(spacing: 14) {
                                    ForEach(libraryVM.smartMixPresets) { preset in
                                        Button(action: {
                                            Task {
                                                let songs = await libraryVM.generatePlaylist(from: preset, size: 25)
                                                if let first = songs.first {
                                                    playerVM.playTrack(first, queue: songs, index: 0)
                                                }
                                            }
                                        }) {
                                            SmartMixCardView(preset: preset)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal)
                            }
                        }
                    }

                    // Recently Played Albums
                    albumCarousel(title: "Recently Played", albums: libraryVM.albums)

                    // Heavy Rotation
                    if !libraryVM.frequentAlbums.isEmpty {
                        albumCarousel(title: "Heavy Rotation", albums: libraryVM.frequentAlbums)
                    }

                    // Quick Picks
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Quick Picks")
                                .font(.title2.bold())
                            Spacer()
                            if !libraryVM.recentSongs.isEmpty {
                                Button(action: {
                                    playerVM.playShuffled(libraryVM.recentSongs)
                                }) {
                                    Label("Shuffle", systemImage: "shuffle")
                                        .font(.caption.weight(.bold))
                                        .foregroundColor(.pink)
                                }
                            }
                        }
                        .padding(.horizontal)

                        LazyVStack(spacing: 2) {
                            ForEach(Array(libraryVM.recentSongs.enumerated()), id: \.element.id) { index, song in
                                SongRowView(
                                    song: song,
                                    onTap: {
                                        playerVM.playTrack(song, queue: libraryVM.recentSongs, index: index)
                                    },
                                    onStartRadio: { seed in
                                        Task {
                                            let radio = await libraryVM.generateSongRadio(seedSong: seed, size: 25)
                                            if let first = radio.first {
                                                playerVM.playTrack(first, queue: radio, index: 0)
                                            }
                                        }
                                    }
                                )
                            }
                        }
                        .padding(.horizontal, 6)
                    }
                }
                .padding(.vertical)
                .padding(.bottom, 95)
            }
            .navigationTitle("Listen Now")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: {
                        playerVM.isDevicePickerPresented = true
                    }) {
                        Image(systemName: playerVM.isJukeboxMode ? "hifispeaker.2.fill" : "airplayaudio")
                            .foregroundColor(playerVM.isJukeboxMode ? .green : .pink)
                    }
                }
            }
            .refreshable {
                libraryVM.loadInitialData()
                playerVM.jukeboxService.refreshFullState()
            }
        }
    }

    private var jukeboxBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "hifispeaker.2.fill")
                .font(.system(size: 20, weight: .bold))
                .foregroundColor(playerVM.isJukeboxMode ? .black : .green)
                .frame(width: 40, height: 40)
                .background(playerVM.isJukeboxMode ? Color.green : Color.green.opacity(0.18))
                .cornerRadius(10)

            VStack(alignment: .leading, spacing: 2) {
                Text(playerVM.isJukeboxMode ? "Navidrome Jukebox Active" : "Navidrome Jukebox")
                    .font(.subheadline.weight(.bold))
                    .foregroundColor(.primary)

                if let jbSong = playerVM.jukeboxService.currentSong {
                    Text("\(playerVM.jukeboxService.isPlaying ? "Playing" : "Paused"): \(jbSong.title) — \(jbSong.artist)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                } else if let err = playerVM.jukeboxService.lastError {
                    Text(err)
                        .font(.caption)
                        .foregroundColor(.orange)
                        .lineLimit(1)
                } else {
                    Text("Control your Navidrome server speakers directly")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }

            Spacer()

            if playerVM.isJukeboxMode || playerVM.jukeboxService.isPlaying {
                Button(action: {
                    playerVM.jukeboxService.togglePlayPause()
                }) {
                    Image(systemName: playerVM.jukeboxService.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 28))
                        .foregroundColor(.green)
                }
                .buttonStyle(.plain)
            } else {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundColor(.secondary)
            }
        }
        .padding(12)
        .background(Color.white.opacity(0.06))
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(playerVM.isJukeboxMode ? Color.green.opacity(0.55) : Color.white.opacity(0.08), lineWidth: 1)
        )
        .cornerRadius(14)
        .contentShape(Rectangle())
        .onTapGesture {
            playerVM.isDevicePickerPresented = true
        }
        .padding(.horizontal)
    }

    private var youtubeHomeSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("YouTube Music")
                    .font(.title2.bold())
                Spacer()
                NavigationLink(destination: YouTubeView()) {
                    HStack(spacing: 4) {
                        Text("Open")
                            .font(.subheadline.weight(.semibold))
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.bold))
                    }
                    .foregroundColor(.pink)
                }
            }
            .padding(.horizontal)

            NavigationLink(destination: YouTubeView()) {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12)
                            .fill(
                                LinearGradient(
                                    colors: [Color.red, Color.pink],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 52, height: 52)
                        Image(systemName: "play.tv.fill")
                            .font(.system(size: 22, weight: .bold))
                            .foregroundColor(.white)
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text("YouTube Videos & Playlists")
                            .font(.subheadline.weight(.bold))
                            .foregroundColor(.primary)
                        Text(ytAccount.isSignedIn
                             ? "\(ytAccount.accountName ?? "Connected") • \(ytAccount.playlists.count) playlist(s)"
                             : "4K Video & Hi-Res Audio • Background Playback")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundColor(.secondary)
                }
                .padding(12)
                .background(Color.white.opacity(0.06))
                .cornerRadius(14)
                .padding(.horizontal)
            }
            .buttonStyle(.plain)

            if ytAccount.isSignedIn && !ytAccount.playlists.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 14) {
                        ForEach(ytAccount.playlists) { playlist in
                            NavigationLink(destination: YouTubePlaylistDetailView(playlist: playlist)) {
                                VStack(alignment: .leading, spacing: 6) {
                                    ArtworkImage(urlString: playlist.thumbnailURL, cornerRadius: 12, fallbackIcon: "music.note.list")
                                        .frame(width: 136, height: 136)
                                    Text(playlist.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundColor(.primary)
                                        .lineLimit(1)
                                        .frame(width: 136, alignment: .leading)
                                    Text("\(playlist.itemCount) tracks")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                        .frame(width: 136, alignment: .leading)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                }
            }
        }
    }

    private func albumCarousel(title: String, albums: [Album]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title)
                    .font(.title2.bold())
                Spacer()
                NavigationLink(destination: AlbumsGridView(title: title, albums: albums)) {
                    Text("See All")
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.pink)
                }
            }
            .padding(.horizontal)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 14) {
                    ForEach(albums) { album in
                        NavigationLink(destination: AlbumDetailView(album: album)) {
                            VStack(alignment: .leading, spacing: 6) {
                                ArtworkImage(urlString: album.coverArt, cornerRadius: 12)
                                    .frame(width: 152, height: 152)
                                    .shadow(color: .black.opacity(0.35), radius: 8, x: 0, y: 4)

                                Text(album.title)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(.primary)
                                    .lineLimit(1)
                                    .frame(width: 152, alignment: .leading)

                                Text(album.artist)
                                    .font(.system(size: 12))
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                                    .frame(width: 152, alignment: .leading)
                            }
                        }
                    }
                }
                .padding(.horizontal)
            }
        }
    }
}
