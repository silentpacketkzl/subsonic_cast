import Foundation
import Combine
import SwiftUI

@MainActor
public final class LibraryViewModel: ObservableObject {
    @Published public var albums: [Album] = []
    @Published public var newestAlbums: [Album] = []
    @Published public var frequentAlbums: [Album] = []
    @Published public var artists: [Artist] = []
    @Published public var genres: [Genre] = []
    @Published public var playlists: [Playlist] = []
    @Published public var starredSongs: [Song] = []
    @Published public var starredAlbums: [Album] = []
    @Published public var starredSongIds: Set<String> = []
    @Published public var recentSongs: [Song] = []
    @Published public var allSongs: [Song] = []
    @Published public var isLoadingAllSongs: Bool = false
    @Published public var songSortOption: SongSortOption = .titleAZ
    @Published public var songSortAscending: Bool = true

    // Search tab
    public enum SearchSourceFilter: String, CaseIterable, Identifiable {
        case navidrome = "Navidrome"
        case youtube = "YouTube Music"
        public var id: String { rawValue }
    }

    @Published public var searchSource: SearchSourceFilter = .navidrome
    @Published public var searchResults: [Song] = []
    @Published public var searchAlbums: [Album] = []
    @Published public var searchArtists: [Artist] = []
    @Published public var searchPlaylists: [Playlist] = []
    @Published public var youtubeSearchResults: [YouTubeMediaItem] = []
    @Published public var isSearchingYouTube: Bool = false
    @Published public var searchQuery: String = ""

    // Library tab contextual search (also driven from Now Playing artist/album click)
    @Published public var librarySearchQuery: String = ""
    @Published public var librarySearchScope: LibrarySearchScope = .all
    @Published public var librarySearchSongs: [Song] = []
    @Published public var librarySearchAlbums: [Album] = []
    @Published public var librarySearchArtists: [Artist] = []
    @Published public var isSearchingLibrary: Bool = false
    @Published public var navigationDestinations: [LibraryDestination] = []

    // Auto Mix
    @Published public var smartMixPresets: [SmartMixPreset] = []
    @Published public var generatedPlaylistSongs: [Song] = []
    @Published public var generatedPlaylistTitle: String = "Custom Smart Mix"
    @Published public var lastMixSourceBadge: String = ""
    @Published public var isGeneratingPlaylist: Bool = false
    @Published public var audioMuseClusters: [AudioMuseClusterPlaylist] = []
    @Published public var isLoadingAudioMuseClusters: Bool = false

    @Published public var isLoading: Bool = false
    @Published public var errorMessage: String?

    public let subsonicService: SubsonicService
    private var cancellables = Set<AnyCancellable>()

    public init(subsonicService: SubsonicService = SubsonicService()) {
        self.subsonicService = subsonicService

        $searchQuery
            .debounce(for: .milliseconds(300), scheduler: DispatchQueue.main)
            .removeDuplicates()
            .sink { [weak self] query in
                Task {
                    await self?.performSearch(query: query)
                }
            }
            .store(in: &cancellables)

        $librarySearchQuery
            .debounce(for: .milliseconds(250), scheduler: DispatchQueue.main)
            .removeDuplicates()
            .sink { [weak self] query in
                Task {
                    await self?.performLibrarySearch(query: query)
                }
            }
            .store(in: &cancellables)

        restoreLibraryCacheIfAvailable()
        loadInitialData()
    }

    private struct LibrarySnapshot: Codable {
        let serverUrl: String
        let albums: [Album]
        let newestAlbums: [Album]
        let frequentAlbums: [Album]
        let artists: [Artist]
        let genres: [Genre]
        let playlists: [Playlist]
        let starredAlbums: [Album]
        let starredSongs: [Song]
        let recentSongs: [Song]
        let allSongs: [Song]
        let savedAt: Date
    }

    private var libraryCacheFileUrl: URL? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("submusic_library_cache.json")
    }

    private func restoreLibraryCacheIfAvailable() {
        guard subsonicService.isConfigured,
              let url = libraryCacheFileUrl,
              FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url),
              let snap = try? JSONDecoder().decode(LibrarySnapshot.self, from: data),
              snap.serverUrl == subsonicService.serverUrl else {
            return
        }

        self.albums = snap.albums
        self.newestAlbums = snap.newestAlbums
        self.frequentAlbums = snap.frequentAlbums
        self.artists = snap.artists
        self.genres = snap.genres
        self.playlists = snap.playlists
        self.starredAlbums = snap.starredAlbums
        self.starredSongs = snap.starredSongs
        self.starredSongIds = Set(snap.starredSongs.map { $0.id })
        self.recentSongs = snap.recentSongs
        self.allSongs = snap.allSongs
        self.ingestStarredFlags(from: snap.recentSongs)
        self.ingestStarredFlags(from: snap.allSongs)
        self.rebuildSmartMixPresets()
        DiagnosticLogger.log(.cache, "Restored cached library (\(snap.albums.count) albums, \(snap.allSongs.count) songs)")
    }

    private func persistLibraryCache() {
        guard subsonicService.isConfigured, let url = libraryCacheFileUrl else { return }
        let snapshot = LibrarySnapshot(
            serverUrl: subsonicService.serverUrl,
            albums: albums,
            newestAlbums: newestAlbums,
            frequentAlbums: frequentAlbums,
            artists: artists,
            genres: genres,
            playlists: playlists,
            starredAlbums: starredAlbums,
            starredSongs: starredSongs,
            recentSongs: recentSongs,
            allSongs: allSongs,
            savedAt: Date()
        )
        DispatchQueue.global(qos: .utility).async {
            if let data = try? JSONEncoder().encode(snapshot) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    public func isStarred(_ songId: String) -> Bool {
        return starredSongIds.contains(songId)
    }

    public func toggleStar(song: Song, completion: ((Bool) -> Void)? = nil) {
        let currentlyStarred = isStarred(song.id) || song.starred
        let newState = !currentlyStarred

        // Optimistic update everywhere
        if newState {
            starredSongIds.insert(song.id)
            var updated = song
            updated.starred = true
            if !starredSongs.contains(where: { $0.id == song.id }) {
                starredSongs.insert(updated, at: 0)
            }
        } else {
            starredSongIds.remove(song.id)
            starredSongs.removeAll { $0.id == song.id }
        }

        if let idx = recentSongs.firstIndex(where: { $0.id == song.id }) {
            recentSongs[idx].starred = newState
        }
        if let idx = searchResults.firstIndex(where: { $0.id == song.id }) {
            searchResults[idx].starred = newState
        }
        if let idx = librarySearchSongs.firstIndex(where: { $0.id == song.id }) {
            librarySearchSongs[idx].starred = newState
        }
        if let idx = generatedPlaylistSongs.firstIndex(where: { $0.id == song.id }) {
            generatedPlaylistSongs[idx].starred = newState
        }
        completion?(newState)

        Task {
            do {
                try await subsonicService.setStarred(songId: song.id, starred: newState)
                DiagnosticLogger.log(.info, "\(newState ? "Starred" : "Unstarred") '\(song.title)'")
            } catch {
                // Revert optimistic change on failure
                DiagnosticLogger.log(.error, "Failed to \(newState ? "star" : "unstar") '\(song.title)': \(error.localizedDescription)")
                if currentlyStarred {
                    self.starredSongIds.insert(song.id)
                    if !self.starredSongs.contains(where: { $0.id == song.id }) {
                        self.starredSongs.insert(song, at: 0)
                    }
                } else {
                    self.starredSongIds.remove(song.id)
                    self.starredSongs.removeAll { $0.id == song.id }
                }
                completion?(currentlyStarred)
            }
        }
    }

    public func openLibrarySearch(query: String, scope: LibrarySearchScope) {
        self.librarySearchScope = scope
        self.librarySearchQuery = query
        Task {
            await performLibrarySearch(query: query)
        }
    }

    public func performLibrarySearch(query: String) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            librarySearchSongs = []
            librarySearchAlbums = []
            librarySearchArtists = []
            return
        }

        isSearchingLibrary = true
        defer { isSearchingLibrary = false }

        do {
            let result = try await subsonicService.searchAll(query: trimmed)
            self.librarySearchSongs = result.songs
            self.librarySearchAlbums = result.albums
            self.librarySearchArtists = result.artists
            ingestStarredFlags(from: result.songs)
        } catch {
            // Local fallback filter if offline
            self.librarySearchArtists = artists.filter { $0.name.localizedCaseInsensitiveContains(trimmed) }
            self.librarySearchAlbums = albums.filter {
                $0.title.localizedCaseInsensitiveContains(trimmed) ||
                $0.artist.localizedCaseInsensitiveContains(trimmed)
            }
            self.librarySearchSongs = recentSongs.filter {
                $0.title.localizedCaseInsensitiveContains(trimmed) ||
                $0.artist.localizedCaseInsensitiveContains(trimmed)
            }
        }
    }

    public func ingestStarredFlags(from songs: [Song]) {
        for s in songs where s.starred {
            starredSongIds.insert(s.id)
        }
    }

    public func loadInitialData() {
        Task {
            if albums.isEmpty && recentSongs.isEmpty {
                isLoading = true
            }
            errorMessage = nil

            if !subsonicService.isConfigured {
                self.albums = subsonicService.fallbackAlbums
                self.newestAlbums = subsonicService.fallbackAlbums.reversed()
                self.frequentAlbums = subsonicService.fallbackAlbums
                self.artists = subsonicService.fallbackArtists
                self.genres = subsonicService.fallbackGenres
                self.playlists = subsonicService.fallbackPlaylists
                self.starredSongs = subsonicService.fallbackSongs.filter { $0.starred }
                self.starredAlbums = subsonicService.fallbackAlbums.filter { $0.starred }
                self.starredSongIds = Set(self.starredSongs.map { $0.id })
                self.recentSongs = subsonicService.fallbackSongs
                self.rebuildSmartMixPresets()
                isLoading = false
                return
            }

            do {
                async let recentTask = subsonicService.getAlbumList(type: "recent", size: 25)
                async let newestTask = subsonicService.getAlbumList(type: "newest", size: 25)
                async let frequentTask = subsonicService.getAlbumList(type: "frequent", size: 20)
                async let artistsTask = subsonicService.getArtists()
                async let genresTask = subsonicService.getGenres()
                async let playlistsTask = subsonicService.getPlaylists()
                async let starredTask = subsonicService.getStarred()
                async let randomTask = subsonicService.getRandomSongs(size: 20)

                let (recent, newest, frequent, art, gen, pls, starred, randSongs) = try await (
                    recentTask, newestTask, frequentTask, artistsTask, genresTask, playlistsTask, starredTask, randomTask
                )

                self.albums = recent
                self.newestAlbums = newest
                self.frequentAlbums = frequent
                self.artists = art
                self.genres = gen
                self.playlists = pls
                self.starredAlbums = starred.albums
                self.starredSongs = starred.songs
                self.starredSongIds = Set(starred.songs.map { $0.id })
                self.recentSongs = randSongs
                self.ingestStarredFlags(from: randSongs)

                if self.recentSongs.isEmpty, let firstAlb = recent.first {
                    let firstSongs = (try? await subsonicService.getAlbumSongs(albumId: firstAlb.id)) ?? []
                    self.recentSongs = firstSongs
                    self.ingestStarredFlags(from: firstSongs)
                }

                self.rebuildSmartMixPresets()
                self.persistLibraryCache()
                if self.allSongs.isEmpty {
                    self.loadAllSongsIfNeeded(force: false)
                }
                DiagnosticLogger.log(.info, "Synced Navidrome library: \(recent.count) recent albums, \(art.count) artists, \(gen.count) genres, \(starred.songs.count) favorites")
            } catch {
                self.errorMessage = error.localizedDescription
                DiagnosticLogger.log(.error, "Library sync failed: \(error.localizedDescription)")
                if self.albums.isEmpty {
                    self.albums = subsonicService.fallbackAlbums
                    self.recentSongs = subsonicService.fallbackSongs
                    self.genres = subsonicService.fallbackGenres
                    self.artists = subsonicService.fallbackArtists
                    self.playlists = subsonicService.fallbackPlaylists
                    self.starredSongs = subsonicService.fallbackSongs.filter { $0.starred }
                    self.starredSongIds = Set(self.starredSongs.map { $0.id })
                    self.rebuildSmartMixPresets()
                }
            }
            isLoading = false
        }
    }

    public func setSongSort(_ option: SongSortOption) {
        if songSortOption == option {
            songSortAscending.toggle()
        } else {
            songSortOption = option
            songSortAscending = option.defaultAscending
        }
    }

    public func loadAllSongsIfNeeded(force: Bool = false) {
        if !force && !allSongs.isEmpty { return }
        guard !isLoadingAllSongs else { return }
        isLoadingAllSongs = true
        Task {
            defer { self.isLoadingAllSongs = false }
            do {
                let songs = try await subsonicService.getAllSongs()
                self.allSongs = songs
                self.ingestStarredFlags(from: songs)
                self.persistLibraryCache()
                DiagnosticLogger.log(.info, "Loaded all \(songs.count) songs for Library Songs view")
            } catch {
                DiagnosticLogger.log(.error, "Failed loading all songs: \(error.localizedDescription)")
                if self.allSongs.isEmpty {
                    self.allSongs = self.recentSongs
                }
            }
        }
    }

    public func sortedAllSongs(matching filter: String) -> [Song] {
        let trimmed = filter.trimmingCharacters(in: .whitespacesAndNewlines)
        let base: [Song]
        if trimmed.isEmpty {
            base = allSongs
        } else {
            base = allSongs.filter {
                $0.title.localizedCaseInsensitiveContains(trimmed) ||
                $0.artist.localizedCaseInsensitiveContains(trimmed) ||
                ($0.album ?? "").localizedCaseInsensitiveContains(trimmed)
            }
        }

        let asc = songSortAscending
        switch songSortOption {
        case .titleAZ:
            return base.sorted {
                let cmp = $0.title.localizedCaseInsensitiveCompare($1.title)
                return asc ? (cmp == .orderedAscending) : (cmp == .orderedDescending)
            }
        case .artistAZ:
            return base.sorted {
                let cmp = $0.artist.localizedCaseInsensitiveCompare($1.artist)
                if cmp == .orderedSame {
                    let t = $0.title.localizedCaseInsensitiveCompare($1.title)
                    return asc ? (t == .orderedAscending) : (t == .orderedDescending)
                }
                return asc ? (cmp == .orderedAscending) : (cmp == .orderedDescending)
            }
        case .addedNewest:
            return base.sorted {
                let d0 = $0.createdAt ?? .distantPast
                let d1 = $1.createdAt ?? .distantPast
                if d0 != d1 {
                    return asc ? (d0 < d1) : (d0 > d1)
                }
                return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }
        case .releaseNewest:
            return base.sorted {
                let y0 = $0.year ?? 0
                let y1 = $1.year ?? 0
                if y0 != y1 {
                    return asc ? (y0 < y1) : (y0 > y1)
                }
                return $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending
            }
        case .albumAZ:
            return base.sorted {
                let a0 = $0.album ?? ""
                let a1 = $1.album ?? ""
                let cmp = a0.localizedCaseInsensitiveCompare(a1)
                if cmp == .orderedSame {
                    return asc ? (($0.track ?? 0) < ($1.track ?? 0)) : (($0.track ?? 0) > ($1.track ?? 0))
                }
                return asc ? (cmp == .orderedAscending) : (cmp == .orderedDescending)
            }
        }
    }

    public func refreshPlaylists() async {
        guard subsonicService.isConfigured else { return }
        if let pls = try? await subsonicService.getPlaylists() {
            self.playlists = pls
        }
    }

    public func refreshStarred() async {
        guard subsonicService.isConfigured else { return }
        if let starred = try? await subsonicService.getStarred() {
            self.starredAlbums = starred.albums
            self.starredSongs = starred.songs
            self.starredSongIds = Set(starred.songs.map { $0.id })
        }
    }

    public func performSearch(query: String) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            searchResults = []
            searchAlbums = []
            searchArtists = []
            searchPlaylists = []
            youtubeSearchResults = []
            return
        }

        // Filter Navidrome playlists locally
        searchPlaylists = playlists.filter {
            $0.name.localizedCaseInsensitiveContains(trimmed)
        }

        if searchSource == .youtube {
            isSearchingYouTube = true
            defer { isSearchingYouTube = false }
            if let ytItems = try? await OpenTubeXYouTubeService.shared.search(query: trimmed) {
                youtubeSearchResults = ytItems
            } else {
                youtubeSearchResults = []
            }
            return
        }

        do {
            let result = try await subsonicService.searchAll(query: trimmed)
            searchResults = result.songs
            searchAlbums = result.albums
            searchArtists = result.artists
            ingestStarredFlags(from: result.songs)
        } catch {
            searchResults = []
            searchAlbums = []
            searchArtists = []
        }
    }

    // MARK: - Smart Mix Presets & Auto Playlist Engine

    private func rebuildSmartMixPresets() {
        var presets: [SmartMixPreset] = [
            SmartMixPreset(
                id: "mix-musicbrainz",
                title: "MusicBrainz Style Mix",
                subtitle: "Curated from MusicBrainz tags & artist graph",
                strategy: .musicBrainzMix,
                accentHex: ["#5E5CE6", "#FF2D55"]
            ),
            SmartMixPreset(
                id: "mix-discovery",
                title: "Discovery Mix",
                subtitle: "Fresh picks across your library",
                strategy: .discovery,
                accentHex: ["#FF2D55", "#5856D6"]
            ),
            SmartMixPreset(
                id: "mix-favorites",
                title: "Favorites & Similar",
                subtitle: "Inspired by your starred tracks",
                strategy: .favoritesMix,
                accentHex: ["#FF3B30", "#FF9500"]
            ),
            SmartMixPreset(
                id: "mix-deepcuts",
                title: "Deep Cuts",
                subtitle: "Lesser-played gems waiting for you",
                strategy: .deepCuts,
                accentHex: ["#007AFF", "#00C7BE"]
            )
        ]

        let palettes: [[String]] = [
            ["#AF52DE", "#FF2D55"],
            ["#30D158", "#0A84FF"],
            ["#FF9F0A", "#FF375F"],
            ["#5E5CE6", "#64D2FF"]
        ]

        for vibe in DynamicVibe.allCases {
            presets.append(
                SmartMixPreset(
                    id: "mix-vibe-\(vibe.rawValue.lowercased())",
                    title: "\(vibe.rawValue) Mix",
                    subtitle: vibe.subtitle,
                    strategy: .vibeMix,
                    vibe: vibe,
                    iconName: vibe.iconName,
                    accentHex: vibe.accentHex
                )
            )
        }

        for (idx, genre) in genres.prefix(4).enumerated() {
            presets.append(
                SmartMixPreset(
                    id: "mix-genre-\(genre.name)",
                    title: "\(genre.name) Mix",
                    subtitle: "\(max(genre.songCount, 1)) tracks • Auto curated",
                    strategy: .genreBlend,
                    genres: [genre.name],
                    iconName: "music.quarternote.3",
                    accentHex: palettes[idx % palettes.count]
                )
            )
        }

        self.smartMixPresets = presets
    }

    public func generatePlaylist(from preset: SmartMixPreset, size: Int = 25) async -> [Song] {
        generatedPlaylistTitle = preset.title
        return await generateAutoPlaylist(
            strategy: preset.strategy,
            vibe: preset.vibe,
            selectedGenres: preset.genres,
            fromYear: preset.fromYear,
            toYear: preset.toYear,
            seedSong: nil,
            size: size
        )
    }

    public func generateSongRadio(seedSong: Song, size: Int = 25) async -> [Song] {
        generatedPlaylistTitle = "\(seedSong.title) Radio"
        return await generateAutoPlaylist(
            strategy: .songRadio,
            selectedGenres: seedSong.genre.map { [$0] } ?? [],
            fromYear: nil,
            toYear: nil,
            seedSong: seedSong,
            size: size
        )
    }

    public func generateAutoPlaylist(
        strategy: AutoPlaylistStrategy,
        vibe: DynamicVibe? = nil,
        audioMuseMode: AudioMuseMode = .clapPrompt,
        customMoodPrompt: String? = nil,
        selectedGenres: [String],
        fromYear: Int? = nil,
        toYear: Int? = nil,
        seedSong: Song? = nil,
        endSeedSong: Song? = nil,
        selectedCluster: AudioMuseClusterPlaylist? = nil,
        size: Int = 25
    ) async -> [Song] {
        isGeneratingPlaylist = true
        lastMixSourceBadge = ""
        defer { isGeneratingPlaylist = false }

        var scoredPool: [(song: Song, weight: Double)] = []
        var sourceLabel = ""

        func addCandidates(_ songs: [Song], baseWeight: Double) {
            for s in songs {
                scoredPool.append((s, baseWeight))
            }
        }

        func isAllowed(_ song: Song, for vibe: DynamicVibe) -> Bool {
            let gLower = (song.genre ?? "").lowercased()
            if vibe.excludedGenreKeywords.contains(where: { gLower.contains($0) }) {
                return false
            }
            let titleHay = "\(song.title) \(song.album ?? "")".lowercased()
            if vibe.excludedTitleKeywords.contains(where: { titleHay.contains($0) }) {
                return false
            }
            return true
        }

        do {
            switch strategy {
            case .vibeMix:
                let activeVibe = vibe ?? .chill
                let customTerms = (customMoodPrompt ?? "")
                    .lowercased()
                    .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
                    .map(String.init)
                    .filter { $0.count >= 3 }

                // 1. Primary: AudioMuse-AI CLAP semantic search (high weight so sonic results lead!)
                var clapMatched: [Song] = []
                if ExternalIntegrationsService.shared.isAudioMuseDirectConfigured {
                    let amQuery = customTerms.isEmpty
                        ? activeVibe.clapPrompt
                        : "\(activeVibe.clapPrompt) \(customMoodPrompt ?? "")"
                    let hits = await ExternalIntegrationsService.shared.clapSearchAudioMuse(query: amQuery, limit: max(size * 2, 35))
                    let resolved = await resolveAudioMuseHits(hits, limit: max(size * 2, 35))
                    clapMatched = resolved.filter { isAllowed($0, for: activeVibe) }
                    for (idx, s) in clapMatched.enumerated() {
                        scoredPool.append((s, 4.6 - Double(idx) * 0.04))
                    }
                    if !clapMatched.isEmpty {
                        sourceLabel = "AudioMuse-AI CLAP"
                    }
                }

                // 2. Match Navidrome genres + local catalog if needed (or to provide sonic seeds)
                let keywords = activeVibe.genreKeywords + customTerms
                let excluded = activeVibe.excludedGenreKeywords
                let matchedLibraryGenres = genres.map { $0.name }.filter { gName in
                    let lower = gName.lowercased()
                    if excluded.contains(where: { lower.contains($0) }) { return false }
                    return keywords.contains(where: { lower.contains($0) }) ||
                           selectedGenres.contains(where: { $0.caseInsensitiveCompare(gName) == .orderedSame })
                }

                var vibeSeeds: [Song] = Array(clapMatched.prefix(3))

                if clapMatched.count < size {
                    if !matchedLibraryGenres.isEmpty {
                        let perGenre = max(14, (size * 2) / max(1, matchedLibraryGenres.count))
                        await withTaskGroup(of: [Song].self) { group in
                            for genre in matchedLibraryGenres.prefix(6) {
                                group.addTask { [subsonicService] in
                                    (try? await subsonicService.getSongsByGenre(genre: genre, count: perGenre)) ?? []
                                }
                            }
                            for await batch in group {
                                for s in batch where isAllowed(s, for: activeVibe) {
                                    scoredPool.append((s, 2.2))
                                    if vibeSeeds.count < 4 { vibeSeeds.append(s) }
                                }
                            }
                        }
                    }

                    if !allSongs.isEmpty {
                        let localHits = allSongs.filter { song in
                            guard isAllowed(song, for: activeVibe) else { return false }
                            let hay = "\(song.title) \(song.album ?? "") \(song.genre ?? "")".lowercased()
                            return keywords.contains(where: { hay.contains($0) })
                        }
                        for s in localHits {
                            scoredPool.append((s, 1.9))
                            if vibeSeeds.count < 4 { vibeSeeds.append(s) }
                        }
                    }

                    // 3. OpenSubsonic sonicSimilarity expansion (cassette-navidrome / Navidrome AudioMuse plugin)
                    if ExternalIntegrationsService.shared.audioMuseOpenSubsonicEnabled,
                       !vibeSeeds.isEmpty {
                        var sonicCount = 0
                        await withTaskGroup(of: [Song].self) { group in
                            for seed in vibeSeeds.prefix(3) {
                                group.addTask { [subsonicService] in
                                    (try? await subsonicService.getSonicSimilarTracks(id: seed.id, count: 16)) ?? []
                                }
                            }
                            for await batch in group {
                                for (idx, s) in batch.enumerated() where isAllowed(s, for: activeVibe) {
                                    scoredPool.append((s, 3.4 - Double(idx) * 0.03))
                                    sonicCount += 1
                                }
                            }
                        }
                        if sonicCount > 0 {
                            sourceLabel = sourceLabel.isEmpty ? "AudioMuse Sonic Similarity" : "\(sourceLabel) + Sonic"
                        }
                    }

                    // 4. MusicBrainz tag artists & custom keyword search when pool is still small
                    if scoredPool.count < size {
                        let mbTags = customTerms.isEmpty ? activeVibe.musicBrainzTags : (customTerms + activeVibe.musicBrainzTags)
                        let mbArtists = await ExternalIntegrationsService.shared.fetchMusicBrainzArtistsForTags(Array(mbTags.prefix(3)), limit: 10)
                        await withTaskGroup(of: [Song].self) { group in
                            for artistName in mbArtists.prefix(6) {
                                group.addTask { [subsonicService] in
                                    guard let found = try? await subsonicService.search(query: artistName) else { return [] }
                                    return found.filter { $0.artist.localizedCaseInsensitiveContains(artistName) }.prefix(3).map { $0 }
                                }
                            }
                            for await batch in group {
                                addCandidates(batch.filter { isAllowed($0, for: activeVibe) }, baseWeight: 1.5)
                            }
                        }

                        for term in customTerms.prefix(2) {
                            if let found = try? await subsonicService.search(query: term) {
                                addCandidates(found.filter { isAllowed($0, for: activeVibe) }, baseWeight: 1.8)
                            }
                        }
                    }

                    // 5. Fallback fill ONLY if pool is still short
                    if scoredPool.count < size {
                        let rand = try await subsonicService.getRandomSongs(size: size * 2, genre: matchedLibraryGenres.first ?? selectedGenres.first, fromYear: fromYear, toYear: toYear)
                        for s in rand where isAllowed(s, for: activeVibe) {
                            var w = 0.85
                            if activeVibe == .workout || activeVibe == .dance || activeVibe == .party {
                                if s.duration >= 120 && s.duration <= 290 { w += 0.25 }
                            } else if activeVibe == .relax || activeVibe == .midnight || activeVibe == .focus {
                                if s.duration >= 180 { w += 0.2 }
                            }
                            scoredPool.append((s, w))
                        }
                    }
                }

                if sourceLabel.isEmpty {
                    sourceLabel = ExternalIntegrationsService.shared.isAudioMuseDirectConfigured
                        ? "Mood & Genre Rules (AudioMuse returned 0)"
                        : "Mood & Genre Tags"
                }

            case .genreBlend:
                if selectedGenres.isEmpty {
                    let rand = try await subsonicService.getRandomSongs(size: size * 2, fromYear: fromYear, toYear: toYear)
                    addCandidates(rand, baseWeight: 1.0)
                } else {
                    let perGenre = max(14, (size * 2) / max(1, selectedGenres.count))
                    await withTaskGroup(of: [Song].self) { group in
                        for genre in selectedGenres {
                            group.addTask { [subsonicService] in
                                var bucket = (try? await subsonicService.getSongsByGenre(genre: genre, count: perGenre)) ?? []
                                if let fy = fromYear, let ty = toYear {
                                    let yearPicks = (try? await subsonicService.getRandomSongs(size: 18, genre: genre, fromYear: fy, toYear: ty)) ?? []
                                    bucket.append(contentsOf: yearPicks)
                                }
                                return bucket
                            }
                        }
                        for await bucket in group {
                            // Give equal priority to each genre bucket so small genres are represented
                            for (idx, s) in bucket.shuffled().enumerated() {
                                let quotaBonus = idx < max(4, size / max(1, selectedGenres.count)) ? 1.5 : 0.9
                                scoredPool.append((s, quotaBonus))
                            }
                        }
                    }
                }

            case .musicBrainzMix:
                var mbTags = selectedGenres
                if let seed = seedSong {
                    if let mb = await ExternalIntegrationsService.shared.lookupMusicBrainz(song: seed) {
                        mbTags.append(contentsOf: mb.tags)
                    }
                    if let g = seed.genre, !g.isEmpty {
                        mbTags.append(g)
                    }
                }
                if mbTags.isEmpty {
                    mbTags = genres.prefix(3).map { $0.name }
                }
                let uniqueTags = Array(Set(mbTags.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }))

                // Fetch MusicBrainz tag-related artists + genre tracks in parallel
                let mbArtists = await ExternalIntegrationsService.shared.fetchMusicBrainzArtistsForTags(uniqueTags, limit: 15)
                let mbArtistSet = Set(mbArtists.map { $0.lowercased() })

                // Fast local match against cached library songs if available
                if !allSongs.isEmpty {
                    let localMatches = allSongs.filter { song in
                        let artistHit = mbArtistSet.contains(song.artist.lowercased())
                        let genreHit = uniqueTags.contains { ($0).localizedCaseInsensitiveCompare(song.genre ?? "") == .orderedSame }
                        return artistHit || genreHit
                    }
                    addCandidates(localMatches, baseWeight: 1.6)
                }

                // Concurrent Navidrome search & genre fetch
                await withTaskGroup(of: [(Song, Double)].self) { group in
                    for artistName in mbArtists.prefix(8) {
                        group.addTask { [subsonicService] in
                            guard let found = try? await subsonicService.search(query: artistName) else { return [] }
                            let exact = found.filter { $0.artist.localizedCaseInsensitiveContains(artistName) }
                            let picks = exact.isEmpty ? Array(found.prefix(3)) : Array(exact.prefix(4))
                            return picks.map { ($0, 1.8) }
                        }
                    }
                    for tag in uniqueTags.prefix(3) {
                        group.addTask { [subsonicService] in
                            let songs = (try? await subsonicService.getSongsByGenre(genre: tag, count: 20)) ?? []
                            return songs.map { ($0, 1.3) }
                        }
                    }
                    for await batch in group {
                        scoredPool.append(contentsOf: batch)
                    }
                }

                if scoredPool.count < size {
                    let rand = try await subsonicService.getRandomSongs(size: size, genre: uniqueTags.first, fromYear: fromYear, toYear: toYear)
                    addCandidates(rand, baseWeight: 0.7)
                }

            case .discovery:
                if selectedGenres.isEmpty {
                    let rand = try await subsonicService.getRandomSongs(size: size * 3, fromYear: fromYear, toYear: toYear)
                    for s in rand {
                        let freshness = (s.playCount ?? 0) == 0 ? 1.5 : 1.0
                        scoredPool.append((s, freshness))
                    }
                } else {
                    await withTaskGroup(of: [Song].self) { group in
                        for genre in selectedGenres {
                            group.addTask { [subsonicService] in
                                (try? await subsonicService.getRandomSongs(size: 25, genre: genre, fromYear: fromYear, toYear: toYear)) ?? []
                            }
                        }
                        for await batch in group {
                            for s in batch {
                                let freshness = (s.playCount ?? 0) == 0 ? 1.5 : 1.0
                                scoredPool.append((s, freshness))
                            }
                        }
                    }
                }

            case .deepCuts:
                let basePool = try await subsonicService.getRandomSongs(
                    size: max(60, size * 3),
                    genre: selectedGenres.first,
                    fromYear: fromYear,
                    toYear: toYear
                )
                for s in basePool {
                    let plays = Double(s.playCount ?? 0)
                    let score = 2.5 / (1.0 + plays * 0.6)
                    scoredPool.append((s, score))
                }

            case .favoritesMix:
                let starred = try await subsonicService.getStarred()
                var favs = starred.songs
                if !selectedGenres.isEmpty {
                    let filtered = favs.filter { song in
                        guard let g = song.genre else { return false }
                        return selectedGenres.contains { g.localizedCaseInsensitiveContains($0) }
                    }
                    if !filtered.isEmpty { favs = filtered }
                }
                addCandidates(favs, baseWeight: 2.2)

                await withTaskGroup(of: [Song].self) { group in
                    for seed in favs.shuffled().prefix(4) {
                        group.addTask { [subsonicService] in
                            (try? await subsonicService.getSimilarSongs2(id: seed.id, count: 10)) ?? []
                        }
                    }
                    for await sim in group {
                        addCandidates(sim, baseWeight: 1.5)
                    }
                }
                if scoredPool.count < size {
                    let genrePick = selectedGenres.first ?? favs.first?.genre
                    let extra = try await subsonicService.getRandomSongs(size: size, genre: genrePick)
                    addCandidates(extra, baseWeight: 0.8)
                }

            case .decadeMix:
                let startY = fromYear ?? 1990
                let endY = toYear ?? 2026
                if selectedGenres.isEmpty {
                    let songs = try await subsonicService.getRandomSongs(size: size * 3, fromYear: startY, toYear: endY)
                    addCandidates(songs, baseWeight: 1.2)
                } else {
                    await withTaskGroup(of: [Song].self) { group in
                        for genre in selectedGenres {
                            group.addTask { [subsonicService] in
                                (try? await subsonicService.getRandomSongs(size: 25, genre: genre, fromYear: startY, toYear: endY)) ?? []
                            }
                        }
                        for await batch in group {
                            addCandidates(batch, baseWeight: 1.3)
                        }
                    }
                }

            case .songRadio:
                if let seed = seedSong {
                    scoredPool.append((seed, 10.0))
                    if ExternalIntegrationsService.shared.audioMuseOpenSubsonicEnabled,
                       let sonic = try? await subsonicService.getSonicSimilarTracks(id: seed.id, count: size),
                       !sonic.isEmpty {
                        addCandidates(sonic, baseWeight: 3.4)
                        sourceLabel = "AudioMuse Sonic Similarity"
                    }
                    if ExternalIntegrationsService.shared.isAudioMuseDirectConfigured {
                        let hits = await ExternalIntegrationsService.shared.similarTracksAudioMuse(song: seed, limit: size)
                        let resolved = await resolveAudioMuseHits(hits, limit: size)
                        if !resolved.isEmpty {
                            addCandidates(resolved, baseWeight: 3.6)
                            sourceLabel = "AudioMuse-AI Sonic"
                        }
                    }
                    if let sim = try? await subsonicService.getSimilarSongs2(id: seed.id, count: size) {
                        addCandidates(sim, baseWeight: 2.0)
                    }
                    if sourceLabel.isEmpty {
                        sourceLabel = "Subsonic Radio"
                    }
                    if scoredPool.count < size / 2 {
                        let lfmTracks = await ExternalIntegrationsService.shared.fetchLastFmSimilarTrackTitles(song: seed, limit: 12)
                        await withTaskGroup(of: Song?.self) { group in
                            for item in lfmTracks {
                                group.addTask { [subsonicService] in
                                    guard let found = try? await subsonicService.search(query: "\(item.artist) \(item.track)") else { return nil }
                                    return found.first
                                }
                            }
                            for await match in group {
                                if let s = match { scoredPool.append((s, 1.7)) }
                            }
                        }
                    }
                    if scoredPool.count < size, let genre = seed.genre, !genre.isEmpty {
                        let genreSongs = try await subsonicService.getSongsByGenre(genre: genre, count: size)
                        addCandidates(genreSongs, baseWeight: 1.1)
                    }
                }
                if scoredPool.count < size {
                    let extra = try await subsonicService.getRandomSongs(size: size, genre: selectedGenres.first)
                    addCandidates(extra, baseWeight: 0.7)
                }

            case .audioMuseMix:
                switch audioMuseMode {
                case .clapPrompt:
                    let activeVibe = vibe ?? .chill
                    let trimmedPrompt = (customMoodPrompt ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let query: String
                    if !trimmedPrompt.isEmpty {
                        query = trimmedPrompt
                    } else if !selectedGenres.isEmpty {
                        query = "\(selectedGenres.joined(separator: " ")) \(activeVibe.rawValue)"
                    } else {
                        query = "\(activeVibe.rawValue) \(activeVibe.subtitle)"
                    }

                    let hits = await ExternalIntegrationsService.shared.clapSearchAudioMuse(query: query, limit: size)
                    let resolved = await resolveAudioMuseHits(hits, limit: size)
                    for (idx, song) in resolved.enumerated() {
                        // Preserve top sonic relevance ordering gently
                        scoredPool.append((song, 3.0 - Double(idx) * 0.04))
                    }
                    if !resolved.isEmpty {
                        sourceLabel = "AudioMuse-AI CLAP"
                    }

                    if scoredPool.isEmpty {
                        if !ExternalIntegrationsService.shared.isAudioMuseDirectConfigured {
                            self.errorMessage = "Configure your AudioMuse-AI Server URL in Settings for CLAP text playlists."
                        } else {
                            let amError = ExternalIntegrationsService.shared.lastAudioMuseError
                            if let amError, amError.localizedCaseInsensitiveContains("authentication") {
                                self.errorMessage = amError
                            } else {
                                // Graceful fallback to local Vibe Mix & OpenSubsonic Sonic if CLAP returned 0 or is disabled/unindexed
                                let promptTerms = query
                                    .lowercased()
                                    .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
                                    .map(String.init)
                                    .filter { $0.count >= 3 }
                                let keywords = activeVibe.genreKeywords + promptTerms
                                let excluded = activeVibe.excludedGenreKeywords
                                let matchedLibraryGenres = genres.map { $0.name }.filter { gName in
                                    let lower = gName.lowercased()
                                    if excluded.contains(where: { lower.contains($0) }) { return false }
                                    return keywords.contains(where: { lower.contains($0) }) ||
                                           selectedGenres.contains(where: { $0.caseInsensitiveCompare(gName) == .orderedSame })
                                }

                                if !matchedLibraryGenres.isEmpty {
                                    let perGenre = max(14, (size * 2) / max(1, matchedLibraryGenres.count))
                                    await withTaskGroup(of: [Song].self) { group in
                                        for genre in matchedLibraryGenres.prefix(6) {
                                            group.addTask { [subsonicService] in
                                                (try? await subsonicService.getSongsByGenre(genre: genre, count: perGenre)) ?? []
                                            }
                                        }
                                        for await batch in group {
                                            for s in batch where isAllowed(s, for: activeVibe) {
                                                scoredPool.append((s, 2.0))
                                            }
                                        }
                                    }
                                }

                                for term in promptTerms.prefix(2) {
                                    if let found = try? await subsonicService.search(query: term) {
                                        addCandidates(found.filter { isAllowed($0, for: activeVibe) }, baseWeight: 1.8)
                                    }
                                }

                                if !allSongs.isEmpty && scoredPool.count < size {
                                    let localHits = allSongs.filter { song in
                                        guard isAllowed(song, for: activeVibe) else { return false }
                                        let hay = "\(song.title) \(song.album ?? "") \(song.genre ?? "")".lowercased()
                                        return keywords.contains(where: { hay.contains($0) })
                                    }
                                    addCandidates(localHits, baseWeight: 1.7)
                                }

                                if scoredPool.count < size {
                                    let rand = try await subsonicService.getRandomSongs(
                                        size: size * 2,
                                        genre: matchedLibraryGenres.first ?? selectedGenres.first,
                                        fromYear: fromYear,
                                        toYear: toYear
                                    )
                                    addCandidates(rand.filter { isAllowed($0, for: activeVibe) }, baseWeight: 0.9)
                                }

                                if !scoredPool.isEmpty {
                                    sourceLabel = "Vibe Mix (CLAP Fallback)"
                                    DiagnosticLogger.log(.info, "AudioMuse CLAP returned 0 for '\(query)' (\(amError ?? "no matches")); used Vibe Mix fallback")
                                } else {
                                    self.errorMessage = amError ?? "AudioMuse CLAP returned no matches for '\(query)'."
                                }
                            }
                        }
                    }

                case .similarTracks:
                    if let seed = seedSong {
                        scoredPool.append((seed, 10.0))
                        if ExternalIntegrationsService.shared.audioMuseOpenSubsonicEnabled,
                           let sonic = try? await subsonicService.getSonicSimilarTracks(id: seed.id, count: size),
                           !sonic.isEmpty {
                            for (idx, s) in sonic.enumerated() {
                                scoredPool.append((s, 3.0 - Double(idx) * 0.04))
                            }
                        }
                        if ExternalIntegrationsService.shared.isAudioMuseDirectConfigured {
                            let hits = await ExternalIntegrationsService.shared.similarTracksAudioMuse(song: seed, limit: size)
                            let resolved = await resolveAudioMuseHits(hits, limit: size)
                            for (idx, s) in resolved.enumerated() {
                                scoredPool.append((s, 3.0 - Double(idx) * 0.04))
                            }
                        }
                        if scoredPool.count <= 1,
                           let fallbackSim = try? await subsonicService.getSimilarSongs2(id: seed.id, count: size) {
                            addCandidates(fallbackSim, baseWeight: 1.8)
                        }
                    } else {
                        self.errorMessage = "Select a seed track (or play a song) for Sonic Similarity."
                    }

                case .sonicPath:
                    if let start = seedSong, let end = endSeedSong {
                        var pathSongs: [Song] = []
                        if ExternalIntegrationsService.shared.audioMuseOpenSubsonicEnabled,
                           let osPath = try? await subsonicService.findSonicPath(startSongId: start.id, endSongId: end.id, count: size),
                           !osPath.isEmpty {
                            pathSongs = osPath
                        } else if ExternalIntegrationsService.shared.isAudioMuseDirectConfigured {
                            let hits = await ExternalIntegrationsService.shared.findPathAudioMuse(startSong: start, endSong: end, maxSteps: size)
                            pathSongs = await resolveAudioMuseHits(hits, limit: size)
                        }
                        if !pathSongs.isEmpty {
                            // Preserve exact transition path ordering without reshuffling
                            let ordered = Array(pathSongs.prefix(size))
                            ingestStarredFlags(from: ordered)
                            self.generatedPlaylistSongs = ordered
                            self.lastMixSourceBadge = "AudioMuse Sonic Path"
                            DiagnosticLogger.log(.info, "Generated AudioMuse Sonic Path (\(ordered.count) tracks)")
                            return ordered
                        } else {
                            self.errorMessage = "Could not compute Sonic Path between '\(start.title)' and '\(end.title)'."
                        }
                    } else {
                        self.errorMessage = "Pick both a Start Track and End Track for Sonic Path."
                    }

                case .clusters:
                    if audioMuseClusters.isEmpty {
                        await loadAudioMuseClusters()
                    }
                    if let cluster = selectedCluster ?? audioMuseClusters.first {
                        let resolved = await resolveAudioMuseHits(cluster.tracks, limit: size)
                        addCandidates(resolved, baseWeight: 2.5)
                        if !resolved.isEmpty {
                            sourceLabel = "AudioMuse Clusters"
                        }
                    } else {
                        self.errorMessage = ExternalIntegrationsService.shared.isAudioMuseDirectConfigured
                            ? "No AudioMuse-AI sonic clusters found."
                            : "Enable AudioMuse-AI in Settings to load AI Cluster playlists."
                    }
                }
            }
        } catch {
            self.errorMessage = error.localizedDescription
            DiagnosticLogger.log(.error, "Auto Playlist generation error: \(error.localizedDescription)")
        }

        // Year filter
        if let fromY = fromYear, let toY = toYear {
            let yearFiltered = scoredPool.filter { item in
                guard let y = item.song.year else { return true }
                return y >= fromY && y <= toY
            }
            if !yearFiltered.isEmpty {
                scoredPool = yearFiltered
            }
        }

        let curated = curateAndBalance(scoredPool, seedSong: seedSong, limit: size)
        ingestStarredFlags(from: curated)
        self.generatedPlaylistSongs = curated
        self.lastMixSourceBadge = sourceLabel.isEmpty ? strategy.rawValue : sourceLabel
        DiagnosticLogger.log(.info, "Generated '\(generatedPlaylistTitle)' (\(curated.count) tracks, source=\(self.lastMixSourceBadge))")
        return curated
    }

    public func removeGeneratedSong(at index: Int) {
        guard generatedPlaylistSongs.indices.contains(index) else { return }
        generatedPlaylistSongs.remove(at: index)
    }

    public func loadAudioMuseClusters() async {
        guard ExternalIntegrationsService.shared.isAudioMuseDirectConfigured else {
            audioMuseClusters = []
            return
        }
        isLoadingAudioMuseClusters = true
        defer { isLoadingAudioMuseClusters = false }
        let fetched = await ExternalIntegrationsService.shared.fetchAudioMusePlaylists()
        self.audioMuseClusters = fetched
    }

    private func resolveAudioMuseHits(_ hits: [AudioMuseTrackHit], limit: Int) async -> [Song] {
        guard !hits.isEmpty else { return [] }

        // Fast O(1) lookup against cached allSongs by ID and title|artist
        var byId: [String: Song] = [:]
        var byKey: [String: Song] = [:]
        for song in allSongs {
            byId[song.id] = song
            let key = "\(song.title.lowercased())|\(song.artist.lowercased())"
            if byKey[key] == nil {
                byKey[key] = song
            }
        }

        var indexedResults: [(Int, Song)] = []
        var unresolved: [(Int, AudioMuseTrackHit)] = []
        let capped = Array(hits.prefix(limit))

        for (idx, hit) in capped.enumerated() {
            if !hit.itemId.isEmpty, let cached = byId[hit.itemId] {
                indexedResults.append((idx, cached))
            } else if !hit.title.isEmpty,
                      !hit.artist.isEmpty,
                      let cached = byKey["\(hit.title.lowercased())|\(hit.artist.lowercased())"] {
                indexedResults.append((idx, cached))
            } else {
                unresolved.append((idx, hit))
            }
        }

        if !unresolved.isEmpty {
            await withTaskGroup(of: (Int, Song?).self) { group in
                for (idx, hit) in unresolved {
                    group.addTask { [subsonicService] in
                        if !hit.itemId.isEmpty,
                           let byServerId = try? await subsonicService.getSong(songId: hit.itemId) {
                            return (idx, byServerId)
                        }
                        let searchQ = [hit.artist, hit.title].filter { !$0.isEmpty }.joined(separator: " ")
                        if !searchQ.isEmpty,
                           let matches = try? await subsonicService.search(query: searchQ) {
                            let best = matches.first(where: {
                                $0.title.localizedCaseInsensitiveContains(hit.title) &&
                                $0.artist.localizedCaseInsensitiveContains(hit.artist)
                            }) ?? matches.first
                            return (idx, best)
                        }
                        return (idx, nil)
                    }
                }
                for await (idx, song) in group {
                    if let song = song {
                        indexedResults.append((idx, song))
                    }
                }
            }
        }

        var seenIds = Set<String>()
        var orderedSongs: [Song] = []
        for (_, song) in indexedResults.sorted(by: { $0.0 < $1.0 }) {
            if seenIds.insert(song.id).inserted {
                orderedSongs.append(song)
            }
        }
        return orderedSongs
    }

    private func curateAndBalance(_ candidates: [(song: Song, weight: Double)], seedSong: Song?, limit: Int) -> [Song] {
        // Deduplicate by song id, keeping highest weight
        var bestById: [String: (song: Song, score: Double)] = [:]
        for item in candidates {
            let jitter = Double.random(in: 0.0...0.35)
            let totalScore = item.weight + jitter
            if let existing = bestById[item.song.id] {
                if totalScore > existing.score {
                    bestById[item.song.id] = (item.song, totalScore)
                }
            } else {
                bestById[item.song.id] = (item.song, totalScore)
            }
        }

        var ranked = bestById.values.sorted { $0.score > $1.score }.map { $0.song }
        if let seed = seedSong {
            ranked.removeAll { $0.id == seed.id }
            let balanced = spreadArtistsWithCap(ranked, maxPerArtist: max(2, limit / 6))
            return Array(([seed] + balanced).prefix(limit))
        }
        return Array(spreadArtistsWithCap(ranked, maxPerArtist: max(2, limit / 6)).prefix(limit))
    }

    private func spreadArtistsWithCap(_ songs: [Song], maxPerArtist: Int) -> [Song] {
        var remaining = songs
        var result: [Song] = []
        var artistCounts: [String: Int] = [:]
        var deferred: [Song] = []

        while !remaining.isEmpty {
            let lastArtist = result.last?.artist
            if let idx = remaining.firstIndex(where: {
                $0.artist != lastArtist && (artistCounts[$0.artist] ?? 0) < maxPerArtist
            }) {
                let pick = remaining.remove(at: idx)
                result.append(pick)
                artistCounts[pick.artist, default: 0] += 1
            } else if let idx = remaining.firstIndex(where: { $0.artist != lastArtist }) {
                deferred.append(remaining.remove(at: idx))
            } else {
                deferred.append(remaining.removeFirst())
            }
        }

        // Fill remaining slots if pool was small
        for s in deferred where result.last?.artist != s.artist {
            result.append(s)
        }
        for s in deferred where !result.contains(where: { $0.id == s.id }) {
            result.append(s)
        }
        return result
    }

    public func saveGeneratedPlaylist(name: String, songs: [Song]) async -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !songs.isEmpty else { return false }
        do {
            _ = try await subsonicService.createPlaylist(name: trimmed, songIds: songs.map { $0.id })
            await refreshPlaylists()
            DiagnosticLogger.log(.info, "Saved auto playlist '\(trimmed)' (\(songs.count) tracks)")
            return true
        } catch {
            self.errorMessage = error.localizedDescription
            DiagnosticLogger.log(.error, "Failed saving playlist '\(trimmed)': \(error.localizedDescription)")
            return false
        }
    }
}
