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
    @EnvironmentObject var integrations: ExternalIntegrationsService

    @State private var selectedStrategy: AutoPlaylistStrategy = .vibeMix
    @State private var selectedVibe: DynamicVibe = .workout
    @State private var audioMuseMode: AudioMuseMode = .clapPrompt
    @State private var customMoodPrompt: String = ""
    @State private var audioMusePrompt: String = ""
    @State private var selectedGenres: Set<String> = []
    @State private var selectedEra: EraFilter = .all
    @State private var targetCount: Int = 25
    @State private var customSeedSong: Song? = nil
    @State private var customEndSeedSong: Song? = nil
    @State private var selectedCluster: AudioMuseClusterPlaylist? = nil

    @State private var isGenrePickerPresented: Bool = false
    @State private var isSeedPickerPresented: Bool = false
    @State private var isEndSeedPickerPresented: Bool = false
    @State private var playlistNameDraft: String = ""
    @State private var showSaveAlert: Bool = false
    @State private var saveFeedback: String?
    @State private var loadingPresetId: String? = nil

    private let strategyColumns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8)
    ]

    private var activeSeedSong: Song? {
        customSeedSong ?? playerVM.displayedSong
    }

    private var generatedTotalDuration: String {
        let totalSecs = Int(libraryVM.generatedPlaylistSongs.reduce(0) { $0 + $1.duration })
        let mins = totalSecs / 60
        if mins >= 60 {
            return "\(mins / 60) hr \(mins % 60) min"
        }
        return "\(mins) min"
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    suggestionsSection
                    mixBuilderCard
                    if !libraryVM.generatedPlaylistSongs.isEmpty {
                        generatedPreviewSection
                    }
                }
                .padding(.vertical)
                .padding(.bottom, 96)
            }
            .navigationTitle("Auto Mix")
            .sheet(isPresented: $isGenrePickerPresented) {
                GenreMultiPickerSheet(genres: libraryVM.genres, selectedGenres: $selectedGenres)
            }
            .sheet(isPresented: $isSeedPickerPresented) {
                SeedSongPickerSheet(selectedSeed: $customSeedSong)
            }
            .sheet(isPresented: $isEndSeedPickerPresented) {
                SeedSongPickerSheet(selectedSeed: $customEndSeedSong, title: "Pick End Track")
            }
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

    // MARK: - Suggested Mixes Strip

    private var suggestionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Quick Mixes")
                .font(.title3.bold())
                .padding(.horizontal)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(libraryVM.smartMixPresets) { preset in
                        Button(action: {
                            loadingPresetId = preset.id
                            Task {
                                let songs = await libraryVM.generatePlaylist(from: preset, size: targetCount)
                                loadingPresetId = nil
                                if let first = songs.first {
                                    playerVM.playTrack(first, queue: songs, index: 0)
                                }
                            }
                        }) {
                            SmartMixCardView(preset: preset, isLoading: loadingPresetId == preset.id)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal)
            }
        }
    }

    // MARK: - Mix Studio Card

    private var mixBuilderCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Mix Studio")
                    .font(.title3.bold())
                Spacer()
                if !selectedGenres.isEmpty || selectedEra != .all || customSeedSong != nil || customEndSeedSong != nil || !customMoodPrompt.isEmpty || !audioMusePrompt.isEmpty {
                    Button("Reset") {
                        selectedGenres.removeAll()
                        selectedEra = .all
                        customSeedSong = nil
                        customEndSeedSong = nil
                        selectedCluster = nil
                        customMoodPrompt = ""
                        audioMusePrompt = ""
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.pink)
                }
            }

            // 2-Column Compact Strategy Grid
            LazyVGrid(columns: strategyColumns, spacing: 8) {
                ForEach(AutoPlaylistStrategy.allCases) { strategy in
                    let isSelected = (selectedStrategy == strategy)
                    Button(action: {
                        selectedStrategy = strategy
                    }) {
                        HStack(spacing: 8) {
                            Image(systemName: strategy.iconName)
                                .font(.caption.weight(.bold))
                                .foregroundColor(isSelected ? .white : .pink)
                                .frame(width: 18)
                            Text(strategy.rawValue)
                                .font(.caption.weight(.semibold))
                                .foregroundColor(isSelected ? .white : .primary)
                                .lineLimit(1)
                            Spacer()
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(isSelected ? Color.pink : Color.white.opacity(0.08))
                        .cornerRadius(10)
                    }
                    .buttonStyle(.plain)
                }
            }

            Text(selectedStrategy.subtitle)
                .font(.caption)
                .foregroundColor(.secondary)

            // Mood & Activity Vibe Picker (Workout, Relax, Midnight, Dance, Chill, Travel, Focus, Party)
            if selectedStrategy == .vibeMix {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Choose Vibe / Activity")
                        .font(.subheadline.weight(.semibold))

                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 8) {
                            ForEach(DynamicVibe.allCases) { vibe in
                                let isVibeSelected = (selectedVibe == vibe)
                                Button(action: {
                                    selectedVibe = vibe
                                }) {
                                    HStack(spacing: 6) {
                                        Image(systemName: vibe.iconName)
                                            .font(.caption.weight(.bold))
                                        Text(vibe.rawValue)
                                            .font(.caption.weight(.semibold))
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(
                                        isVibeSelected
                                        ? LinearGradient(
                                            colors: [Color(hex: vibe.accentHex[0]), Color(hex: vibe.accentHex[1])],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                        : LinearGradient(
                                            colors: [Color.white.opacity(0.09), Color.white.opacity(0.09)],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                                    .foregroundColor(.white)
                                    .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(height: 36)

                    TextField("Optional custom mood (e.g. rainy, acoustic, road trip)", text: $customMoodPrompt)
                        .font(.caption)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(Color.white.opacity(0.07))
                        .cornerRadius(10)
                }
            }

            // AudioMuse-AI Mode & Sonic Controls
            if selectedStrategy == .audioMuseMix {
                audioMuseControlsSection
            }

            // Seed Track Selectors
            seedPickersSection

            // Music Types / Genres
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Music Types")
                        .font(.subheadline.weight(.semibold))
                    if !selectedGenres.isEmpty {
                        Text("(\(selectedGenres.count) selected)")
                            .font(.caption)
                            .foregroundColor(.pink)
                    }
                    Spacer()
                    if !libraryVM.genres.isEmpty {
                        Button("Browse All") {
                            isGenrePickerPresented = true
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.pink)
                    }
                }

                if libraryVM.genres.isEmpty {
                    Text("Connect Navidrome to load genres, or generate across all tracks.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 8) {
                            ForEach(libraryVM.genres.prefix(14)) { genre in
                                let active = selectedGenres.contains(genre.name)
                                Button(action: {
                                    if active {
                                        selectedGenres.remove(genre.name)
                                    } else {
                                        selectedGenres.insert(genre.name)
                                    }
                                }) {
                                    Text(genre.name)
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .background(active ? Color.pink : Color.white.opacity(0.09))
                                        .foregroundColor(.white)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(height: 34)
                }
            }

            // Era & Track Count Controls
            HStack(spacing: 10) {
                Menu {
                    ForEach(EraFilter.allCases) { era in
                        Button(era.rawValue) { selectedEra = era }
                    }
                } label: {
                    HStack {
                        Image(systemName: "calendar")
                            .foregroundColor(.pink)
                        Text(selectedEra.rawValue)
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(Color.white.opacity(0.08))
                    .foregroundColor(.primary)
                    .cornerRadius(10)
                }

                Menu {
                    ForEach([15, 25, 40, 60], id: \.self) { count in
                        Button("\(count) tracks") { targetCount = count }
                    }
                } label: {
                    HStack {
                        Image(systemName: "music.note")
                            .foregroundColor(.pink)
                        Text("\(targetCount) tracks")
                        Spacer()
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(Color.white.opacity(0.08))
                    .foregroundColor(.primary)
                    .cornerRadius(10)
                }
            }

            // Generate Button & Feedback
            VStack(alignment: .leading, spacing: 8) {
                Button(action: generateMix) {
                    HStack(spacing: 8) {
                        if libraryVM.isGeneratingPlaylist {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: "wand.and.stars")
                        }
                        Text(libraryVM.isGeneratingPlaylist ? "Curating Mix..." : "Generate Auto Playlist")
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

                if let err = libraryVM.errorMessage, !err.isEmpty, selectedStrategy == .audioMuseMix {
                    Text(err)
                        .font(.caption)
                        .foregroundColor(.orange)
                }
            }
        }
        .padding(16)
        .background(Color.white.opacity(0.05))
        .cornerRadius(16)
        .padding(.horizontal)
    }

    @ViewBuilder
    private var seedPickersSection: some View {
        if selectedStrategy == .songRadio || selectedStrategy == .musicBrainzMix || (selectedStrategy == .audioMuseMix && (audioMuseMode == .similarTracks || audioMuseMode == .sonicPath)) {
            HStack(spacing: 10) {
                Image(systemName: "music.quarternote.3")
                    .foregroundColor(.pink)
                VStack(alignment: .leading, spacing: 1) {
                    Text(selectedStrategy == .audioMuseMix && audioMuseMode == .sonicPath
                         ? (customSeedSong != nil ? "Start Track" : "Start Track (Now Playing)")
                         : (customSeedSong != nil ? "Seed Track" : "Seed Track (Now Playing)"))
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    Text(activeSeedSong.map { "\($0.title) — \($0.artist)" } ?? "Tap to pick a seed song")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                }
                Spacer()
                Button(activeSeedSong == nil ? "Pick" : "Change") {
                    isSeedPickerPresented = true
                }
                .font(.caption.weight(.bold))
                .foregroundColor(.pink)
            }
            .padding(10)
            .background(Color.white.opacity(0.06))
            .cornerRadius(10)
        }

        if selectedStrategy == .audioMuseMix && audioMuseMode == .sonicPath {
            HStack(spacing: 10) {
                Image(systemName: "flag.checkered")
                    .foregroundColor(.cyan)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Destination End Track")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    Text(customEndSeedSong.map { "\($0.title) — \($0.artist)" } ?? "Tap to pick destination track")
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                }
                Spacer()
                Button(customEndSeedSong == nil ? "Pick" : "Change") {
                    isEndSeedPickerPresented = true
                }
                .font(.caption.weight(.bold))
                .foregroundColor(.cyan)
            }
            .padding(10)
            .background(Color.white.opacity(0.06))
            .cornerRadius(10)
        }
    }

    @ViewBuilder
    private var audioMuseControlsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("AudioMuse-AI Mode")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                if integrations.isAudioMuseDirectConfigured {
                    Text("Server Ready")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.green.opacity(0.2))
                        .foregroundColor(.green)
                        .clipShape(Capsule())
                } else if integrations.audioMuseOpenSubsonicEnabled {
                    Text("OpenSubsonic")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.cyan.opacity(0.2))
                        .foregroundColor(.cyan)
                        .clipShape(Capsule())
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 8) {
                    ForEach(AudioMuseMode.allCases) { mode in
                        let selected = (audioMuseMode == mode)
                        Button(action: {
                            audioMuseMode = mode
                            if mode == .clusters && libraryVM.audioMuseClusters.isEmpty {
                                Task { await libraryVM.loadAudioMuseClusters() }
                            }
                        }) {
                            HStack(spacing: 6) {
                                Image(systemName: mode.iconName)
                                    .font(.caption.weight(.bold))
                                Text(mode.rawValue)
                                    .font(.caption.weight(.semibold))
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(selected ? Color.pink : Color.white.opacity(0.09))
                            .foregroundColor(.white)
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .frame(height: 36)

            Text(audioMuseMode.subtitle)
                .font(.caption2)
                .foregroundColor(.secondary)

            if audioMuseMode == .clapPrompt {
                TextField("Describe vibe (e.g. warm analog synth, late night jazz)", text: $audioMusePrompt)
                    .font(.caption)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(Color.white.opacity(0.07))
                    .cornerRadius(10)

                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(spacing: 6) {
                        ForEach(["upbeat workout energy", "late night analog synth", "warm acoustic coffeehouse", "dreamy shoegaze chill"], id: \.self) { chip in
                            Button(chip) {
                                audioMusePrompt = chip
                            }
                            .font(.caption2.weight(.medium))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.white.opacity(0.08))
                            .foregroundColor(.white.opacity(0.85))
                            .clipShape(Capsule())
                        }
                    }
                }
                .frame(height: 28)
            }

            if audioMuseMode == .clusters {
                HStack {
                    Text(libraryVM.audioMuseClusters.isEmpty ? "No clusters loaded" : "\(libraryVM.audioMuseClusters.count) AI clusters")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                    Button(libraryVM.isLoadingAudioMuseClusters ? "Loading..." : "Refresh") {
                        Task { await libraryVM.loadAudioMuseClusters() }
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.pink)
                    .disabled(libraryVM.isLoadingAudioMuseClusters)
                }

                if !libraryVM.audioMuseClusters.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 8) {
                            ForEach(libraryVM.audioMuseClusters) { cluster in
                                let picked = (selectedCluster?.id ?? libraryVM.audioMuseClusters.first?.id) == cluster.id
                                Button(action: { selectedCluster = cluster }) {
                                    Text("\(cluster.name) (\(cluster.tracks.count))")
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .background(picked ? Color.pink : Color.white.opacity(0.09))
                                        .foregroundColor(.white)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(height: 34)
                }
            }

            if !integrations.isAudioMuseDirectConfigured && (audioMuseMode == .clapPrompt || audioMuseMode == .clusters) {
                Text("Tip: Add your AudioMuse-AI server URL in Settings -> AudioMuse-AI for CLAP search and Clusters.")
                    .font(.caption2)
                    .foregroundColor(.orange)
            }
        }
    }

    // MARK: - Generated Preview

    private var generatedPreviewSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(libraryVM.generatedPlaylistTitle)
                        .font(.title3.bold())
                    Text("\(libraryVM.generatedPlaylistSongs.count) tracks • \(generatedTotalDuration)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()

                Button(action: generateMix) {
                    Image(systemName: "arrow.clockwise")
                        .font(.subheadline.weight(.semibold))
                        .padding(8)
                        .background(Color.white.opacity(0.1))
                        .clipShape(Circle())
                }
                .disabled(libraryVM.isGeneratingPlaylist)
            }
            .padding(.horizontal)

            HStack(spacing: 8) {
                Button(action: {
                    if let first = libraryVM.generatedPlaylistSongs.first {
                        playerVM.playTrack(first, queue: libraryVM.generatedPlaylistSongs, index: 0)
                    }
                }) {
                    Label("Play", systemImage: "play.fill")
                        .font(.caption.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.pink)
                        .foregroundColor(.white)
                        .cornerRadius(10)
                }

                Button(action: {
                    playerVM.playShuffled(libraryVM.generatedPlaylistSongs)
                }) {
                    Label("Shuffle", systemImage: "shuffle")
                        .font(.caption.weight(.bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Color.white.opacity(0.12))
                        .foregroundColor(.pink)
                        .cornerRadius(10)
                }

                Button(action: {
                    playerVM.playOnJukebox(libraryVM.generatedPlaylistSongs, startIndex: 0)
                }) {
                    Image(systemName: "hifispeaker.2.fill")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color.green.opacity(0.2))
                        .foregroundColor(.green)
                        .cornerRadius(10)
                }

                Button(action: {
                    playlistNameDraft = libraryVM.generatedPlaylistTitle
                    showSaveAlert = true
                }) {
                    Image(systemName: "plus.circle.fill")
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color.white.opacity(0.12))
                        .foregroundColor(.white)
                        .cornerRadius(10)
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
                    HStack(spacing: 4) {
                        SongRowView(
                            song: song,
                            onTap: {
                                playerVM.playTrack(song, queue: libraryVM.generatedPlaylistSongs, index: idx)
                            },
                            onStartRadio: { seed in
                                customSeedSong = seed
                                selectedStrategy = .songRadio
                                Task {
                                    _ = await libraryVM.generateSongRadio(seedSong: seed, size: targetCount)
                                }
                            }
                        )

                        Button(action: {
                            libraryVM.removeGeneratedSong(at: idx)
                        }) {
                            Image(systemName: "xmark.circle")
                                .font(.system(size: 14))
                                .foregroundColor(.secondary.opacity(0.55))
                                .padding(.trailing, 8)
                        }
                    }
                }
            }
            .padding(.horizontal, 6)
        }
    }

    private func generateMix() {
        saveFeedback = nil
        libraryVM.errorMessage = nil
        let genresArray = Array(selectedGenres)
        let activePromptRaw = (selectedStrategy == .audioMuseMix ? audioMusePrompt : customMoodPrompt)
        let trimmedPrompt = activePromptRaw.trimmingCharacters(in: .whitespacesAndNewlines)

        let baseTitle: String
        if selectedStrategy == .vibeMix {
            baseTitle = trimmedPrompt.isEmpty ? "\(selectedVibe.rawValue) Mix" : "\(selectedVibe.rawValue) • \(trimmedPrompt)"
        } else if selectedStrategy == .audioMuseMix {
            switch audioMuseMode {
            case .clapPrompt:
                baseTitle = trimmedPrompt.isEmpty ? "AudioMuse AI" : "AI • \(trimmedPrompt)"
            case .similarTracks:
                baseTitle = activeSeedSong.map { "Sonic • \($0.title)" } ?? "Sonic Similarity"
            case .sonicPath:
                if let s = activeSeedSong, let e = customEndSeedSong {
                    baseTitle = "\(s.title) -> \(e.title)"
                } else {
                    baseTitle = "AudioMuse Sonic Path"
                }
            case .clusters:
                baseTitle = (selectedCluster ?? libraryVM.audioMuseClusters.first)?.name ?? "AudioMuse Cluster"
            }
        } else if !genresArray.isEmpty {
            baseTitle = genresArray.prefix(2).joined(separator: " & ")
        } else {
            baseTitle = selectedStrategy.rawValue
        }

        let titleParts: [String] = [
            baseTitle,
            selectedEra == .all ? nil : selectedEra.rawValue
        ].compactMap { $0 }
        libraryVM.generatedPlaylistTitle = titleParts.joined(separator: " • ")

        Task {
            let (fromY, toY) = selectedEra.range
            _ = await libraryVM.generateAutoPlaylist(
                strategy: selectedStrategy,
                vibe: selectedStrategy == .vibeMix ? selectedVibe : nil,
                audioMuseMode: audioMuseMode,
                customMoodPrompt: trimmedPrompt.isEmpty ? nil : trimmedPrompt,
                selectedGenres: genresArray,
                fromYear: fromY,
                toYear: toY,
                seedSong: activeSeedSong,
                endSeedSong: customEndSeedSong,
                selectedCluster: selectedCluster,
                size: targetCount
            )
        }
    }
}

public struct SmartMixCardView: View {
    let preset: SmartMixPreset
    var isLoading: Bool = false

    public var body: some View {
        let startColor = Color(hex: preset.accentHex.first ?? "#FA2D48")
        let endColor = Color(hex: preset.accentHex.last ?? "#8E2DE2")

        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomLeading) {
                LinearGradient(
                    colors: [startColor, endColor],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .frame(width: 144, height: 144)
                .cornerRadius(14)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Image(systemName: preset.iconName)
                            .font(.system(size: 24, weight: .bold))
                            .foregroundColor(.white.opacity(0.95))
                        Spacer()
                        if isLoading {
                            ProgressView().tint(.white)
                        }
                    }
                    Spacer()
                    Text(preset.title)
                        .font(.system(size: 15, weight: .heavy, design: .rounded))
                        .foregroundColor(.white)
                        .lineLimit(2)
                }
                .padding(12)
                .frame(width: 144, height: 144, alignment: .leading)
            }

            Text(preset.subtitle)
                .font(.caption2)
                .foregroundColor(.secondary)
                .lineLimit(1)
                .frame(width: 144, alignment: .leading)
        }
    }
}

private struct GenreMultiPickerSheet: View {
    let genres: [Genre]
    @Binding var selectedGenres: Set<String>
    @Environment(\.dismiss) var dismiss
    @State private var query: String = ""

    private var filtered: [Genre] {
        if query.isEmpty { return genres }
        return genres.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        NavigationStack {
            List(filtered) { genre in
                let isPicked = selectedGenres.contains(genre.name)
                Button(action: {
                    if isPicked {
                        selectedGenres.remove(genre.name)
                    } else {
                        selectedGenres.insert(genre.name)
                    }
                }) {
                    HStack {
                        Text(genre.name)
                            .foregroundColor(.primary)
                        Spacer()
                        Text("\(genre.songCount) songs")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        if isPicked {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(.pink)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .navigationTitle("Select Music Types")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "Filter genres")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Clear") { selectedGenres.removeAll() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

private struct SeedSongPickerSheet: View {
    @EnvironmentObject var libraryVM: LibraryViewModel
    @Binding var selectedSeed: Song?
    var title: String = "Pick Seed Track"
    @Environment(\.dismiss) var dismiss

    @State private var query: String = ""
    @State private var results: [Song] = []

    private var displayed: [Song] {
        if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return libraryVM.recentSongs
        }
        return results
    }

    var body: some View {
        NavigationStack {
            List(displayed) { song in
                Button(action: {
                    selectedSeed = song
                    dismiss()
                }) {
                    HStack(spacing: 12) {
                        ArtworkImage(urlString: song.coverArt, cornerRadius: 6)
                            .frame(width: 42, height: 42)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(song.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(.primary)
                                .lineLimit(1)
                            Text(song.artist)
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(1)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "Search songs")
            .onChange(of: query) { newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else {
                    results = []
                    return
                }
                Task {
                    results = (try? await libraryVM.subsonicService.search(query: trimmed)) ?? []
                }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Use Now Playing") {
                        selectedSeed = nil
                        dismiss()
                    }
                }
            }
        }
    }
}
