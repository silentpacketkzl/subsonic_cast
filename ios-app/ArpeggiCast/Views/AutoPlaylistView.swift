import SwiftUI

public struct AutoPlaylistView: View {
    public enum EraFilter: String, CaseIterable, Identifiable {
        case all = "All Eras"
        case twenties = "2020s"
        case tens = "2010s"
        case zeros = "2000s"
        case nineties = "1990s"
        case eighties = "1980s"
        case classic = "Pre-1980"

        public var id: String { rawValue }

        public var range: (Int?, Int?) {
            switch self {
            case .all: return (nil, nil)
            case .twenties: return (2020, 2029)
            case .tens: return (2010, 2019)
            case .zeros: return (2000, 2009)
            case .nineties: return (1990, 1999)
            case .eighties: return (1980, 1989)
            case .classic: return (1900, 1979)
            }
        }
    }

    @EnvironmentObject var libraryVM: LibraryViewModel
    @EnvironmentObject var playerVM: PlayerViewModel

    @State private var selectedStrategy: AutoPlaylistStrategy = .genreBlend
    @State private var selectedGenres: Set<String> = []
    @State private var selectedEra: EraFilter = .all
    @State private var targetCount: Int = 25
    @State private var playlistNameDraft: String = ""
    @State private var showSaveAlert: Bool = false
    @State private var saveFeedback: String?

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    // Instant Suggestions Carousel
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Suggested For You")
                            .font(.title3.bold())
                            .padding(.horizontal)

                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(spacing: 14) {
                                ForEach(libraryVM.smartMixPresets) { preset in
                                    Button(action: {
                                        Task {
                                            let songs = await libraryVM.generatePlaylist(from: preset, size: targetCount)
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

                    // Mix Builder Card
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Create Auto Playlist")
                            .font(.title3.bold())

                        // Strategy Picker
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(AutoPlaylistStrategy.allCases) { strategy in
                                    let isSelected = (selectedStrategy == strategy)
                                    Button(action: {
                                        selectedStrategy = strategy
                                    }) {
                                        HStack(spacing: 6) {
                                            Image(systemName: strategy.iconName)
                                                .font(.caption.weight(.bold))
                                            Text(strategy.rawValue)
                                                .font(.subheadline.weight(.semibold))
                                        }
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 9)
                                        .background(isSelected ? Color.pink : Color.white.opacity(0.1))
                                        .foregroundColor(isSelected ? .white : .primary)
                                        .clipShape(Capsule())
                                    }
                                }
                            }
                        }

                        Text(selectedStrategy.subtitle)
                            .font(.caption)
                            .foregroundColor(.secondary)

                        // Music Types / Genres Multi-Select
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("Music Types / Genres")
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                if !selectedGenres.isEmpty {
                                    Button("Clear") {
                                        selectedGenres.removeAll()
                                    }
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(.pink)
                                }
                            }

                            if libraryVM.genres.isEmpty {
                                Text("Connect Navidrome to load your library genres, or generate across all tracks.")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            } else {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 8) {
                                        ForEach(libraryVM.genres.prefix(24)) { genre in
                                            let active = selectedGenres.contains(genre.name)
                                            Button(action: {
                                                if active {
                                                    selectedGenres.remove(genre.name)
                                                } else {
                                                    selectedGenres.insert(genre.name)
                                                }
                                            }) {
                                                Text("\(genre.name) (\(genre.songCount))")
                                                    .font(.caption.weight(.semibold))
                                                    .padding(.horizontal, 12)
                                                    .padding(.vertical, 7)
                                                    .background(active ? Color.pink.opacity(0.9) : Color.white.opacity(0.09))
                                                    .foregroundColor(.white)
                                                    .clipShape(Capsule())
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // Era & Length Controls
                        HStack(spacing: 12) {
                            Menu {
                                ForEach(EraFilter.allCases) { era in
                                    Button(era.rawValue) { selectedEra = era }
                                }
                            } label: {
                                HStack {
                                    Image(systemName: "calendar")
                                    Text(selectedEra.rawValue)
                                    Spacer()
                                    Image(systemName: "chevron.up.chevron.down")
                                        .font(.caption2)
                                }
                                .font(.subheadline.weight(.medium))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(Color.white.opacity(0.08))
                                .cornerRadius(10)
                            }

                            Menu {
                                ForEach([15, 25, 40, 60], id: \.self) { count in
                                    Button("\(count) tracks") { targetCount = count }
                                }
                            } label: {
                                HStack {
                                    Image(systemName: "music.note")
                                    Text("\(targetCount) tracks")
                                    Spacer()
                                    Image(systemName: "chevron.up.chevron.down")
                                        .font(.caption2)
                                }
                                .font(.subheadline.weight(.medium))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 10)
                                .background(Color.white.opacity(0.08))
                                .cornerRadius(10)
                            }
                        }

                        // Generate Button
                        Button(action: generateMix) {
                            HStack {
                                if libraryVM.isGeneratingPlaylist {
                                    ProgressView().tint(.white)
                                } else {
                                    Image(systemName: "wand.and.stars")
                                }
                                Text(libraryVM.isGeneratingPlaylist ? "Building Mix..." : "Generate Auto Playlist")
                                    .fontWeight(.bold)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(
                                LinearGradient(
                                    colors: [Color.pink, Color.purple],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .foregroundColor(.white)
                            .cornerRadius(12)
                        }
                        .disabled(libraryVM.isGeneratingPlaylist)
                    }
                    .padding(16)
                    .background(Color.white.opacity(0.05))
                    .cornerRadius(16)
                    .padding(.horizontal)

                    // Generated Preview List
                    if !libraryVM.generatedPlaylistSongs.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(libraryVM.generatedPlaylistTitle)
                                        .font(.title3.bold())
                                    Text("\(libraryVM.generatedPlaylistSongs.count) curated tracks")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                            }
                            .padding(.horizontal)

                            HStack(spacing: 10) {
                                Button(action: {
                                    if let first = libraryVM.generatedPlaylistSongs.first {
                                        playerVM.playTrack(first, queue: libraryVM.generatedPlaylistSongs, index: 0)
                                    }
                                }) {
                                    Label("Play", systemImage: "play.fill")
                                        .font(.subheadline.weight(.bold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 11)
                                        .background(Color.pink)
                                        .foregroundColor(.white)
                                        .cornerRadius(11)
                                }

                                Button(action: {
                                    playerVM.playOnJukebox(libraryVM.generatedPlaylistSongs, startIndex: 0)
                                }) {
                                    Label("Jukebox", systemImage: "hifispeaker.2.fill")
                                        .font(.subheadline.weight(.bold))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 11)
                                        .background(Color.green.opacity(0.2))
                                        .foregroundColor(.green)
                                        .cornerRadius(11)
                                }

                                Button(action: {
                                    playlistNameDraft = libraryVM.generatedPlaylistTitle
                                    showSaveAlert = true
                                }) {
                                    Label("Save", systemImage: "plus.circle.fill")
                                        .font(.subheadline.weight(.bold))
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 11)
                                        .background(Color.white.opacity(0.12))
                                        .foregroundColor(.white)
                                        .cornerRadius(11)
                                }
                            }
                            .padding(.horizontal)

                            if let feedback = saveFeedback {
                                Text(feedback)
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(.green)
                                    .padding(.horizontal)
                            }

                            LazyVStack(spacing: 2) {
                                ForEach(Array(libraryVM.generatedPlaylistSongs.enumerated()), id: \.element.id) { idx, song in
                                    SongRowView(
                                        song: song,
                                        onTap: {
                                            playerVM.playTrack(song, queue: libraryVM.generatedPlaylistSongs, index: idx)
                                        },
                                        onStartRadio: { seed in
                                            Task {
                                                _ = await libraryVM.generateSongRadio(seedSong: seed, size: targetCount)
                                            }
                                        }
                                    )
                                }
                            }
                            .padding(.horizontal, 6)
                        }
                    }
                }
                .padding(.vertical)
                .padding(.bottom, 95)
            }
            .navigationTitle("Auto Mix")
            .alert("Save to Navidrome Playlists", isPresented: $showSaveAlert) {
                TextField("Playlist Name", text: $playlistNameDraft)
                Button("Save") {
                    Task {
                        let ok = await libraryVM.saveGeneratedPlaylist(
                            name: playlistNameDraft,
                            songs: libraryVM.generatedPlaylistSongs
                        )
                        saveFeedback = ok ? "Saved '\(playlistNameDraft)' to Navidrome!" : "Could not save playlist."
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This playlist will be saved on your Navidrome server.")
            }
        }
    }

    private func generateMix() {
        saveFeedback = nil
        let genresArray = Array(selectedGenres)
        let titleParts: [String] = [
            genresArray.isEmpty ? selectedStrategy.rawValue : genresArray.prefix(2).joined(separator: " & "),
            selectedEra == .all ? nil : selectedEra.rawValue
        ].compactMap { $0 }
        libraryVM.generatedPlaylistTitle = titleParts.joined(separator: " • ")

        Task {
            let (fromY, toY) = selectedEra.range
            _ = await libraryVM.generateAutoPlaylist(
                strategy: selectedStrategy,
                selectedGenres: genresArray,
                fromYear: fromY,
                toYear: toY,
                seedSong: playerVM.displayedSong,
                size: targetCount
            )
        }
    }
}

public struct SmartMixCardView: View {
    let preset: SmartMixPreset

    public var body: some View {
        let startColor = Color(hex: preset.accentHex.first ?? "#FA2D48")
        let endColor = Color(hex: preset.accentHex.last ?? "#8E2DE2")

        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .bottomLeading) {
                LinearGradient(
                    colors: [startColor, endColor],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .frame(width: 165, height: 165)
                .cornerRadius(14)
                .shadow(color: startColor.opacity(0.35), radius: 10, x: 0, y: 5)

                VStack(alignment: .leading, spacing: 6) {
                    Image(systemName: preset.iconName)
                        .font(.system(size: 28, weight: .bold))
                        .foregroundColor(.white.opacity(0.95))
                    Spacer()
                    Text(preset.title)
                        .font(.system(size: 17, weight: .heavy, design: .rounded))
                        .foregroundColor(.white)
                        .lineLimit(2)
                }
                .padding(14)
                .frame(width: 165, height: 165, alignment: .leading)
            }

            Text(preset.subtitle)
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(1)
                .frame(width: 165, alignment: .leading)
        }
    }
}
