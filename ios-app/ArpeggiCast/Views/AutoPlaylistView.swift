import SwiftUI

public struct AutoPlaylistView: View {
    public enum CreatorTab: String, CaseIterable, Identifiable {
        case mood = "Mood & AI"
        case radio = "Song Radio"
        case custom = "Custom"

        public var id: String { rawValue }
    }

    public enum CustomRuleStyle: String, CaseIterable, Identifiable {
        case genreBlend = "Genre Blend"
        case discovery = "Discovery Mix"
        case deepCuts = "Deep Cuts"
        case favoritesMix = "Favorites Mix"
        case decadeMix = "Time Machine"
        case musicBrainzMix = "MusicBrainz Mix"
        case aiClusters = "AudioMuse Clusters"

        public var id: String { rawValue }

        public var strategy: AutoPlaylistStrategy {
            switch self {
            case .genreBlend: return .genreBlend
            case .discovery: return .discovery
            case .deepCuts: return .deepCuts
            case .favoritesMix: return .favoritesMix
            case .decadeMix: return .decadeMix
            case .musicBrainzMix: return .musicBrainzMix
            case .aiClusters: return .audioMuseMix
            }
        }
    }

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

    @State private var creatorTab: CreatorTab = .mood
    @State private var selectedVibe: DynamicVibe = .chill
    @State private var moodPrompt: String = ""
    @State private var useSonicPathBridge: Bool = false
    @State private var customRuleStyle: CustomRuleStyle = .genreBlend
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
                VStack(alignment: .leading, spacing: 22) {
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

    // MARK: - 1-Tap Quick Mixes

    private var suggestionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Quick Mixes")
                .font(.title3.bold())
                .padding(.horizontal)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(libraryVM.smartMixPresets) { preset in
                        Button(action: {
                            HapticFeedback.tap()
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

    // MARK: - Simplified Create Playlist Card

    private var mixBuilderCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Create Playlist")
                    .font(.title3.bold())
                if integrations.isAudioMuseDirectConfigured {
                    Text("AudioMuse AI")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.green.opacity(0.2))
                        .foregroundColor(.green)
                        .clipShape(Capsule())
                }
                Spacer()
                Menu {
                    ForEach([15, 25, 40, 60], id: \.self) { count in
                        Button("\(count) tracks") { targetCount = count }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text("\(targetCount) tracks")
                        Image(systemName: "chevron.down")
                            .font(.caption2)
                    }
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.white.opacity(0.09))
                    .foregroundColor(.primary)
                    .clipShape(Capsule())
                }
            }

            Picker("Mode", selection: $creatorTab) {
                ForEach(CreatorTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)

            Group {
                switch creatorTab {
                case .mood:
                    moodTabContent
                case .radio:
                    radioTabContent
                case .custom:
                    customTabContent
                }
            }

            Button(action: generateMix) {
                HStack(spacing: 8) {
                    if libraryVM.isGeneratingPlaylist {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: "wand.and.stars")
                    }
                    Text(libraryVM.isGeneratingPlaylist ? "Creating..." : "Create Playlist")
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

            if let err = libraryVM.errorMessage, !err.isEmpty {
                Text(err)
                    .font(.caption)
                    .foregroundColor(.orange)
            }
        }
        .padding(16)
        .background(Color.white.opacity(0.05))
        .cornerRadius(16)
        .padding(.horizontal)
    }

    @ViewBuilder
    private var moodTabContent: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 8) {
                ForEach(DynamicVibe.allCases) { vibe in
                    let isSelected = (selectedVibe == vibe)
                    Button(action: {
                        HapticFeedback.tap(intensity: 0.5)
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
                            isSelected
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

        TextField(
            integrations.isAudioMuseDirectConfigured
                ? "AudioMuse AI prompt or vibe (optional)"
                : "Optional mood keyword (e.g. acoustic, rainy, upbeat)",
            text: $moodPrompt
        )
        .font(.subheadline)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.white.opacity(0.07))
        .cornerRadius(10)
    }

    @ViewBuilder
    private var radioTabContent: some View {
        seedRow(
            label: useSonicPathBridge ? "Start Track" : "Seed Track (Defaults to Now Playing)",
            song: activeSeedSong,
            accent: .pink
        ) {
            isSeedPickerPresented = true
        }

        Toggle("Sonic Bridge (Start -> End Song)", isOn: $useSonicPathBridge)
            .font(.subheadline)
            .tint(.pink)

        if useSonicPathBridge {
            seedRow(
                label: "Destination End Track",
                song: customEndSeedSong,
                accent: .cyan
            ) {
                isEndSeedPickerPresented = true
            }
        }
    }

    @ViewBuilder
    private var customTabContent: some View {
        HStack(spacing: 10) {
            Menu {
                ForEach(CustomRuleStyle.allCases) { style in
                    Button(style.rawValue) {
                        customRuleStyle = style
                        if style == .aiClusters && libraryVM.audioMuseClusters.isEmpty {
                            Task { await libraryVM.loadAudioMuseClusters() }
                        }
                    }
                }
            } label: {
                HStack {
                    Image(systemName: customRuleStyle.strategy.iconName)
                        .foregroundColor(.pink)
                    Text(customRuleStyle.rawValue)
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

            if customRuleStyle != .aiClusters {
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
            }
        }

        if customRuleStyle == .aiClusters {
            HStack {
                Text(libraryVM.audioMuseClusters.isEmpty ? "No AudioMuse clusters loaded" : "\(libraryVM.audioMuseClusters.count) AI clusters")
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
        } else if !libraryVM.genres.isEmpty {
            HStack {
                Text(selectedGenres.isEmpty ? "Genres (Optional)" : "\(selectedGenres.count) Genres Selected")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(selectedGenres.isEmpty ? .secondary : .pink)
                Spacer()
                Button("Pick Genres") {
                    isGenrePickerPresented = true
                }
                .font(.caption.weight(.semibold))
                .foregroundColor(.pink)
            }
        }
    }

    private func seedRow(label: String, song: Song?, accent: Color, action: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "music.quarternote.3")
                .foregroundColor(accent)
            VStack(alignment: .leading, spacing: 1) {
                Text(label)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                Text(song.map { "\($0.title) — \($0.artist)" } ?? "Tap to choose a song")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
            }
            Spacer()
            Button(song == nil ? "Pick" : "Change", action: action)
                .font(.caption.weight(.bold))
                .foregroundColor(accent)
        }
        .padding(10)
        .background(Color.white.opacity(0.06))
        .cornerRadius(10)
    }

    // MARK: - Generated Preview

    private var generatedPreviewSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(libraryVM.generatedPlaylistTitle)
                        .font(.title3.bold())
                    Text(
                        libraryVM.lastMixSourceBadge.isEmpty
                            ? "\(libraryVM.generatedPlaylistSongs.count) tracks • \(generatedTotalDuration)"
                            : "\(libraryVM.generatedPlaylistSongs.count) tracks • \(generatedTotalDuration) • \(libraryVM.lastMixSourceBadge)"
                    )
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
                    HapticFeedback.playPause()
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
                    HapticFeedback.tap()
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
                    HapticFeedback.tap()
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
                                creatorTab = .radio
                                useSonicPathBridge = false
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
        HapticFeedback.tap()
        saveFeedback = nil
        libraryVM.errorMessage = nil

        let genresArray = Array(selectedGenres)
        let trimmedPrompt = moodPrompt.trimmingCharacters(in: .whitespacesAndNewlines)

        let strategy: AutoPlaylistStrategy
        var amMode: AudioMuseMode = .clapPrompt
        let baseTitle: String

        switch creatorTab {
        case .mood:
            if integrations.isAudioMuseDirectConfigured && !trimmedPrompt.isEmpty {
                strategy = .audioMuseMix
                amMode = .clapPrompt
                baseTitle = "AI • \(trimmedPrompt)"
            } else {
                strategy = .vibeMix
                baseTitle = trimmedPrompt.isEmpty ? "\(selectedVibe.rawValue) Mix" : "\(selectedVibe.rawValue) • \(trimmedPrompt)"
            }

        case .radio:
            if useSonicPathBridge {
                strategy = .audioMuseMix
                amMode = .sonicPath
                if let s = activeSeedSong, let e = customEndSeedSong {
                    baseTitle = "\(s.title) -> \(e.title)"
                } else {
                    baseTitle = "Sonic Bridge"
                }
            } else {
                strategy = .songRadio
                baseTitle = activeSeedSong.map { "\($0.title) Radio" } ?? "Song Radio"
            }

        case .custom:
            strategy = customRuleStyle.strategy
            if customRuleStyle == .aiClusters {
                amMode = .clusters
                baseTitle = (selectedCluster ?? libraryVM.audioMuseClusters.first)?.name ?? "AudioMuse Cluster"
            } else if !genresArray.isEmpty {
                baseTitle = genresArray.prefix(2).joined(separator: " & ")
            } else {
                baseTitle = customRuleStyle.rawValue
            }
        }

        let (fromY, toY) = (creatorTab == .custom && customRuleStyle != .aiClusters) ? selectedEra.range : (nil, nil)
        let eraLabel = (creatorTab == .custom && customRuleStyle != .aiClusters && selectedEra != .all) ? selectedEra.rawValue : nil
        let titleParts = [baseTitle, eraLabel].compactMap { $0 }
        libraryVM.generatedPlaylistTitle = titleParts.joined(separator: " • ")

        Task {
            _ = await libraryVM.generateAutoPlaylist(
                strategy: strategy,
                vibe: creatorTab == .mood ? selectedVibe : nil,
                audioMuseMode: amMode,
                customMoodPrompt: trimmedPrompt.isEmpty ? nil : trimmedPrompt,
                selectedGenres: creatorTab == .custom ? genresArray : [],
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
