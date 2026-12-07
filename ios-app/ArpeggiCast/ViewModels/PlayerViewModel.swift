import Foundation
import Combine
import SwiftUI

public enum PlaybackOutputMode: String, Equatable {
    case local
    case jukebox
    case pcCast
}

@MainActor
public final class PlayerViewModel: ObservableObject {
    @Published public var selectedTab: Int = 0
    @Published public var currentSong: Song?
    @Published public var queue: [Song] = []
    @Published public var queueIndex: Int = 0
    @Published public var outputMode: PlaybackOutputMode = .local
    @Published public var isShuffleEnabled: Bool = false
    @Published public var repeatMode: RepeatMode = .off

    @Published public var isNowPlayingSheetPresented: Bool = false
    @Published public var isDevicePickerPresented: Bool = false
    @Published public var isSignalPathPresented: Bool = false
    @Published public var inspectedSong: Song?

    @Published public var currentLyrics: SongLyrics?
    @Published public var isLoadingLyrics: Bool = false
    @Published public var currentMusicBrainzInfo: MusicBrainzInfo?
    @Published public var isPlayingFromOfflineCache: Bool = false
    @Published public var activeStreamQualityLabel: String = "Original"

    // Dedicated high-frequency progress model so 0.25s ticks never re-render Library/Home lists
    public let progressModel = PlaybackProgressModel()

    public let subsonicService: SubsonicService
    public let libraryVM: LibraryViewModel
    public let localPlayer = AudioPlayerService()
    public let castService = CastService()
    public let jukeboxService: JukeboxService
    public let colorExtractor = ArtworkColorExtractor()

    private var cancellables = Set<AnyCancellable>()
    private var lyricsCache: [String: SongLyrics] = [:]
    private var lastLoadedLyricsSongId: String?
    private var scrobbledSongIds: Set<String> = []
    private var listenAccumulatorSeconds: Double = 0
    private var lastListenTickSongId: String?
    private var listenTimer: Timer?

    public var isJukeboxMode: Bool {
        return outputMode == .jukebox
    }

    public var isCasting: Bool {
        return outputMode == .pcCast
    }

    public var isRemoteOutput: Bool {
        return outputMode != .local
    }

    public var activeQueue: [Song] {
        return isJukeboxMode ? jukeboxService.queue : queue
    }

    public var activeQueueIndex: Int {
        return isJukeboxMode ? jukeboxService.currentIndex : queueIndex
    }

    public var displayedSong: Song? {
        if isJukeboxMode {
            return jukeboxService.currentSong ?? currentSong
        }
        return currentSong
    }

    public var isPlaying: Bool {
        switch outputMode {
        case .local: return localPlayer.isPlaying
        case .jukebox: return jukeboxService.isPlaying
        case .pcCast: return castService.remoteIsPlaying
        }
    }

    public var currentTime: Double {
        switch outputMode {
        case .local: return localPlayer.currentTime
        case .jukebox: return jukeboxService.position
        case .pcCast: return castService.remoteCurrentTime
        }
    }

    public var duration: Double {
        switch outputMode {
        case .local:
            return localPlayer.duration > 0 ? localPlayer.duration : (displayedSong?.duration ?? 0)
        case .jukebox:
            return jukeboxService.duration > 0 ? jukeboxService.duration : (displayedSong?.duration ?? 0)
        case .pcCast:
            return castService.remoteDuration > 0 ? castService.remoteDuration : (displayedSong?.duration ?? 0)
        }
    }

    public var volume: Float {
        switch outputMode {
        case .local: return localPlayer.volume
        case .jukebox: return jukeboxService.gain
        case .pcCast: return castService.remoteVolume
        }
    }

    public var activeDeviceName: String {
        switch outputMode {
        case .local:
            return "This iPhone"
        case .jukebox:
            return "Navidrome Jukebox"
        case .pcCast:
            let dev = castService.devices.first(where: { $0.id == castService.activeDeviceId })
            return dev?.name ?? "PC Speakers"
        }
    }

    public init(subsonicService: SubsonicService, libraryVM: LibraryViewModel) {
        self.subsonicService = subsonicService
        self.libraryVM = libraryVM
        self.jukeboxService = JukeboxService(subsonicService: subsonicService)

        // Forward ONLY structural/state changes (not 0.25s currentTime ticks!) to avoid UI lag
        localPlayer.$isPlaying.removeDuplicates().sink { [weak self] _ in
            self?.objectWillChange.send()
        }.store(in: &cancellables)
        localPlayer.$bufferedSongIds.removeDuplicates().sink { [weak self] _ in
            self?.objectWillChange.send()
        }.store(in: &cancellables)
        localPlayer.$isGaplessArmed.removeDuplicates().sink { [weak self] _ in
            self?.objectWillChange.send()
        }.store(in: &cancellables)
        localPlayer.$liveAudioSpecs.removeDuplicates().sink { [weak self] _ in
            self?.objectWillChange.send()
        }.store(in: &cancellables)

        // Route fast time ticks exclusively to progressModel
        localPlayer.$currentTime.sink { [weak self] t in
            guard let self = self, self.outputMode == .local else { return }
            self.progressModel.currentTime = t
        }.store(in: &cancellables)
        localPlayer.$duration.sink { [weak self] d in
            guard let self = self, self.outputMode == .local else { return }
            self.progressModel.duration = d > 0 ? d : (self.displayedSong?.duration ?? 0)
        }.store(in: &cancellables)

        jukeboxService.$isPlaying.removeDuplicates().sink { [weak self] _ in
            self?.objectWillChange.send()
        }.store(in: &cancellables)
        jukeboxService.$currentIndex.removeDuplicates().sink { [weak self] _ in
            self?.syncJukeboxDisplayedSong()
            self?.objectWillChange.send()
        }.store(in: &cancellables)
        jukeboxService.$queue.sink { [weak self] _ in
            self?.syncJukeboxDisplayedSong()
            self?.objectWillChange.send()
        }.store(in: &cancellables)
        jukeboxService.$position.sink { [weak self] pos in
            guard let self = self, self.outputMode == .jukebox else { return }
            self.progressModel.currentTime = pos
            self.progressModel.duration = self.duration
        }.store(in: &cancellables)

        castService.objectWillChange.sink { [weak self] _ in
            guard let self = self else { return }
            if self.outputMode == .pcCast {
                self.progressModel.currentTime = self.castService.remoteCurrentTime
                self.progressModel.duration = self.castService.remoteDuration
            }
            self.objectWillChange.send()
        }.store(in: &cancellables)

        colorExtractor.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }.store(in: &cancellables)

        libraryVM.$starredSongIds.sink { [weak self] _ in
            self?.objectWillChange.send()
        }.store(in: &cancellables)

        localPlayer.onTrackEnded = { [weak self] in
            Task { @MainActor [weak self] in
                self?.handleLocalTrackEnded()
            }
        }
        localPlayer.onGaplessAdvanced = { [weak self] nextSong in
            Task { @MainActor [weak self] in
                self?.handleGaplessAdvanced(to: nextSong)
            }
        }
        localPlayer.onRemoteNext = { [weak self] in
            Task { @MainActor [weak self] in
                self?.next()
            }
        }
        localPlayer.onRemotePrev = { [weak self] in
            Task { @MainActor [weak self] in
                self?.prev()
            }
        }

        if subsonicService.isConfigured {
            jukeboxService.startMonitoring()
        }

        startListenTracker()
    }

    deinit {
        listenTimer?.invalidate()
    }

    private func startListenTracker() {
        listenTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self, self.isPlaying, let song = self.displayedSong else { return }
                if self.lastListenTickSongId != song.id {
                    self.lastListenTickSongId = song.id
                    self.listenAccumulatorSeconds = 0
                }
                self.listenAccumulatorSeconds += 1.0
                let targetThreshold = min(max(self.duration * 0.5, 30.0), 240.0)
                if self.listenAccumulatorSeconds >= targetThreshold && !self.scrobbledSongIds.contains(song.id) {
                    self.scrobbledSongIds.insert(song.id)
                    self.submitFinalScrobble(for: song)
                }
            }
        }
    }

    private func syncJukeboxDisplayedSong() {
        guard isJukeboxMode else { return }
        if let jbSong = jukeboxService.currentSong, jbSong.id != currentSong?.id {
            self.currentSong = jbSong
            onSongChanged(jbSong)
        }
    }

    private func handleGaplessAdvanced(to nextSong: Song) {
        if repeatMode == .one, let cur = currentSong {
            playLocallyWithCache(cur, startTime: 0)
            return
        }
        if let idx = queue.firstIndex(where: { $0.id == nextSong.id }) {
            self.queueIndex = idx
        } else if queueIndex + 1 < queue.count {
            self.queueIndex += 1
        }
        self.currentSong = nextSong
        self.isPlayingFromOfflineCache = OfflineCacheService.shared.localFileURL(for: nextSong.id, touchAccess: true) != nil
        self.progressModel.currentTime = 0
        self.progressModel.duration = nextSong.duration
        onSongChanged(nextSong)

        if let url = resolvedPlayURL(for: nextSong) {
            OfflineCacheService.shared.autoCacheIfNeeded(
                song: nextSong,
                streamUrl: url,
                qualityLabel: NetworkMonitorService.shared.activeQuality.shortLabel
            )
        }
        localPlayer.updateUpcomingPrefetch(upcomingPrefetchPairs(from: queueIndex))
    }

    private func onSongChanged(_ song: Song) {
        scrobbledSongIds.remove(song.id)
        lastListenTickSongId = song.id
        listenAccumulatorSeconds = 0
        currentMusicBrainzInfo = nil
        progressModel.duration = song.duration

        colorExtractor.updateColors(from: song.coverArt)
        loadLyricsIfNeeded(for: song)

        Task { @MainActor [weak self] in
            guard let self = self else { return }
            if self.subsonicService.isConfigured {
                try? await self.subsonicService.scrobble(songId: song.id, submission: false)
            }
            if let mb = await ExternalIntegrationsService.shared.lookupMusicBrainz(song: song),
               self.displayedSong?.id == song.id {
                self.currentMusicBrainzInfo = mb
            }
            await ExternalIntegrationsService.shared.submitListenBrainz(song: song, isNowPlaying: true)
            await ExternalIntegrationsService.shared.submitLastFm(song: song, isNowPlaying: true)
        }
    }

    private func submitFinalScrobble(for song: Song) {
        Task {
            if subsonicService.isConfigured {
                try? await subsonicService.scrobble(songId: song.id, submission: true)
            }
            await ExternalIntegrationsService.shared.submitListenBrainz(song: song, isNowPlaying: false)
            await ExternalIntegrationsService.shared.submitLastFm(song: song, isNowPlaying: false)
        }
    }

    public func loadLyricsIfNeeded(for song: Song, forceRefresh: Bool = false) {
        if !forceRefresh && lastLoadedLyricsSongId == song.id && currentLyrics != nil {
            return
        }
        lastLoadedLyricsSongId = song.id
        if !forceRefresh, let cached = lyricsCache[song.id] {
            self.currentLyrics = cached
            self.isLoadingLyrics = false
            return
        }

        self.currentLyrics = nil
        self.isLoadingLyrics = true
        let songId = song.id

        Task { @MainActor [weak self] in
            guard let self = self else { return }
            let fetched = await self.subsonicService.getLyrics(song: song)
            if let fetched = fetched {
                self.lyricsCache[songId] = fetched
            }
            if self.displayedSong?.id == songId {
                self.currentLyrics = fetched
                self.isLoadingLyrics = false
            }
        }
    }

    public func isStarred(_ song: Song) -> Bool {
        return libraryVM.isStarred(song.id) || song.starred
    }

    // MARK: - Playback & Ring Buffer Prefetch

    public func resolvedStreamURL(for song: Song) -> URL? {
        let quality = NetworkMonitorService.shared.activeQuality
        return subsonicService.getStreamUrl(songId: song.id, quality: quality) ?? song.streamUrl
    }

    private func resolvedPlayURL(for song: Song) -> URL? {
        if let cached = OfflineCacheService.shared.localFileURL(for: song.id, touchAccess: false) {
            return cached
        }
        return resolvedStreamURL(for: song)
    }

    private func upcomingPrefetchPairs(from index: Int) -> [(song: Song, url: URL)] {
        guard !queue.isEmpty, !isShuffleEnabled else { return [] }
        var pairs: [(Song, URL)] = []
        let next1 = index + 1
        let next2 = index + 2
        if queue.indices.contains(next1), let u1 = resolvedPlayURL(for: queue[next1]) {
            pairs.append((queue[next1], u1))
        }
        if queue.indices.contains(next2), let u2 = resolvedPlayURL(for: queue[next2]) {
            pairs.append((queue[next2], u2))
        }
        return pairs
    }

    private func playLocallyWithCache(_ song: Song, startTime: Double) {
        let quality = NetworkMonitorService.shared.activeQuality
        activeStreamQualityLabel = quality.shortLabel
        let upcoming = upcomingPrefetchPairs(from: queueIndex)

        if let cachedUrl = OfflineCacheService.shared.localFileURL(for: song.id) {
            isPlayingFromOfflineCache = true
            localPlayer.loadAndPlay(song: song, overrideUrl: cachedUrl, upcoming: upcoming, startTime: startTime)
            return
        }

        isPlayingFromOfflineCache = false
        let streamUrl = resolvedStreamURL(for: song)
        localPlayer.loadAndPlay(song: song, overrideUrl: streamUrl, upcoming: upcoming, startTime: startTime)

        if let url = streamUrl {
            OfflineCacheService.shared.autoCacheIfNeeded(
                song: song,
                streamUrl: url,
                qualityLabel: quality.shortLabel
            )
        }
    }

    public func downloadSong(_ song: Song) {
        let quality = NetworkMonitorService.shared.activeQuality
        guard let url = resolvedStreamURL(for: song) else { return }
        OfflineCacheService.shared.downloadSong(song, streamUrl: url, qualityLabel: quality.shortLabel)
    }

    public func downloadSongs(_ songs: [Song]) {
        let quality = NetworkMonitorService.shared.activeQuality
        OfflineCacheService.shared.downloadSongs(
            songs,
            streamUrlProvider: { [weak self] song in
                self?.resolvedStreamURL(for: song)
            },
            qualityLabel: quality.shortLabel
        )
    }

    public func playTrack(_ song: Song, queue: [Song] = [], index: Int = 0) {
        let resolvedQueue = queue.isEmpty ? [song] : queue
        let resolvedIndex = resolvedQueue.indices.contains(index) ? index : (resolvedQueue.firstIndex(where: { $0.id == song.id }) ?? 0)

        self.currentSong = song
        self.queue = resolvedQueue
        self.queueIndex = resolvedIndex
        progressModel.currentTime = 0
        progressModel.duration = song.duration
        onSongChanged(song)

        switch outputMode {
        case .local:
            playLocallyWithCache(song, startTime: 0)
        case .jukebox:
            jukeboxService.playQueue(resolvedQueue, startIndex: resolvedIndex, offsetSeconds: 0, autoStart: true)
        case .pcCast:
            var castSong = song
            castSong.streamUrl = resolvedStreamURL(for: song)
            castService.play(song: castSong, position: 0)
        }
    }

    public func playShuffled(_ songs: [Song]) {
        guard !songs.isEmpty else { return }
        let shuffled = songs.shuffled()
        isShuffleEnabled = true
        playTrack(shuffled[0], queue: shuffled, index: 0)
    }

    public func playOnJukebox(_ songs: [Song], startIndex: Int = 0) {
        guard !songs.isEmpty else { return }
        if outputMode == .local {
            localPlayer.pause()
        } else if outputMode == .pcCast {
            castService.pause()
            castService.activeDeviceId = "local"
        }
        outputMode = .jukebox
        jukeboxService.setActiveMode(true)
        let song = songs[max(0, min(startIndex, songs.count - 1))]
        self.currentSong = song
        self.queue = songs
        self.queueIndex = startIndex
        onSongChanged(song)
        jukeboxService.playQueue(songs, startIndex: startIndex, offsetSeconds: 0, autoStart: true)
    }

    public func togglePlayPause() {
        switch outputMode {
        case .local:
            localPlayer.togglePlayPause()
        case .jukebox:
            jukeboxService.togglePlayPause()
        case .pcCast:
            if castService.remoteIsPlaying {
                castService.pause()
            } else {
                castService.play(song: currentSong, position: currentTime)
            }
        }
    }

    public func seek(to seconds: Double) {
        progressModel.currentTime = seconds
        switch outputMode {
        case .local:
            localPlayer.seek(to: seconds)
        case .jukebox:
            jukeboxService.seek(to: seconds)
        case .pcCast:
            castService.seek(to: seconds)
        }
    }

    public func setVolume(_ vol: Float) {
        switch outputMode {
        case .local:
            localPlayer.setVolume(vol)
        case .jukebox:
            jukeboxService.setGain(vol)
        case .pcCast:
            castService.setVolume(vol)
        }
    }

    public func next() {
        if isJukeboxMode {
            jukeboxService.next()
            return
        }
        guard !queue.isEmpty else { return }
        if isShuffleEnabled && queue.count > 1 {
            let candidates = queue.indices.filter { $0 != queueIndex }
            if let randIdx = candidates.randomElement() {
                playTrack(queue[randIdx], queue: queue, index: randIdx)
                return
            }
        }
        let nextIndex = (queueIndex + 1) % queue.count
        playTrack(queue[nextIndex], queue: queue, index: nextIndex)
    }

    public func prev() {
        if isJukeboxMode {
            jukeboxService.prev()
            return
        }
        guard !queue.isEmpty else { return }
        if currentTime > 3 {
            seek(to: 0)
            return
        }
        let prevIndex = (queueIndex - 1 + queue.count) % queue.count
        playTrack(queue[prevIndex], queue: queue, index: prevIndex)
    }

    private func handleLocalTrackEnded() {
        if repeatMode == .one, let song = currentSong {
            playLocallyWithCache(song, startTime: 0)
            return
        }
        guard !queue.isEmpty else { return }
        if repeatMode == .off && !isShuffleEnabled && queueIndex >= queue.count - 1 {
            localPlayer.pause()
            return
        }
        next()
    }

    public func toggleShuffle() {
        isShuffleEnabled.toggle()
        if isJukeboxMode && isShuffleEnabled {
            jukeboxService.shuffle()
        } else if outputMode == .local {
            localPlayer.updateUpcomingPrefetch(upcomingPrefetchPairs(from: queueIndex))
        }
    }

    public func cycleRepeatMode() {
        switch repeatMode {
        case .off: repeatMode = .all
        case .all: repeatMode = .one
        case .one: repeatMode = .off
        }
    }

    // MARK: - Queue Operations

    public func playNext(_ song: Song) {
        if isJukeboxMode {
            jukeboxService.playNext(song)
            return
        }
        if queue.isEmpty {
            playTrack(song)
            return
        }
        let insertIdx = min(queueIndex + 1, queue.count)
        queue.insert(song, at: insertIdx)
        if outputMode == .local {
            localPlayer.updateUpcomingPrefetch(upcomingPrefetchPairs(from: queueIndex))
        }
    }

    public func addToQueue(_ song: Song) {
        if isJukeboxMode {
            jukeboxService.addSongs([song])
            return
        }
        if queue.isEmpty {
            playTrack(song)
        } else {
            queue.append(song)
            if outputMode == .local {
                localPlayer.updateUpcomingPrefetch(upcomingPrefetchPairs(from: queueIndex))
            }
        }
    }

    public func jumpToQueueIndex(_ index: Int) {
        if isJukeboxMode {
            jukeboxService.skipTo(index: index, offsetSeconds: 0, startPlaying: true)
            return
        }
        guard queue.indices.contains(index) else { return }
        playTrack(queue[index], queue: queue, index: index)
    }

    public func removeFromQueue(at index: Int) {
        if isJukeboxMode {
            jukeboxService.removeSong(at: index)
            return
        }
        guard queue.indices.contains(index) else { return }
        queue.remove(at: index)
        if index < queueIndex {
            queueIndex -= 1
        }
    }

    public func clearQueue() {
        if isJukeboxMode {
            jukeboxService.clear()
            return
        }
        if let song = currentSong {
            queue = [song]
            queueIndex = 0
        } else {
            queue = []
            queueIndex = 0
        }
    }

    // MARK: - Favorites

    public func toggleStar(song: Song, onUpdated: ((Bool) -> Void)? = nil) {
        libraryVM.toggleStar(song: song) { [weak self] newState in
            guard let self = self else { return }
            if var cur = self.currentSong, cur.id == song.id {
                cur.starred = newState
                self.currentSong = cur
            }
            if let idx = self.queue.firstIndex(where: { $0.id == song.id }) {
                self.queue[idx].starred = newState
            }
            if let jbIdx = self.jukeboxService.queue.firstIndex(where: { $0.id == song.id }) {
                self.jukeboxService.queue[jbIdx].starred = newState
            }
            if var inspected = self.inspectedSong, inspected.id == song.id {
                inspected.starred = newState
                self.inspectedSong = inspected
            }
            onUpdated?(newState)
        }
    }

    // MARK: - Navigation Helpers

    public func navigateToLibrarySearch(query: String, scope: LibrarySearchScope) {
        isNowPlayingSheetPresented = false
        selectedTab = 1
        libraryVM.openLibrarySearch(query: query, scope: scope)
    }

    public func navigateToArtist(for song: Song) {
        isNowPlayingSheetPresented = false
        selectedTab = 1
        libraryVM.librarySearchQuery = ""

        Task { @MainActor [weak self] in
            guard let self = self else { return }
            try? await Task.sleep(nanoseconds: 240_000_000)

            var targetArtist: Artist? = nil
            var resolvedArtistId = song.artistId
            if (resolvedArtistId ?? "").isEmpty,
               let cachedSong = self.libraryVM.allSongs.first(where: { $0.id == song.id }),
               let cachedId = cachedSong.artistId, !cachedId.isEmpty {
                resolvedArtistId = cachedId
            }

            if let artistId = resolvedArtistId, !artistId.isEmpty {
                targetArtist = self.libraryVM.artists.first(where: { $0.id == artistId })
                    ?? Artist(id: artistId, name: song.artist, coverArt: song.coverArt)
            } else if let localMatch = self.libraryVM.artists.first(where: { $0.name.caseInsensitiveCompare(song.artist) == .orderedSame }) {
                targetArtist = localMatch
            } else if let fetched = try? await self.subsonicService.getSong(songId: song.id),
                      let aid = fetched.artistId, !aid.isEmpty {
                targetArtist = Artist(id: aid, name: fetched.artist, coverArt: fetched.coverArt ?? song.coverArt)
            } else if let searchRes = try? await self.subsonicService.searchAll(query: song.artist),
                      let matched = searchRes.artists.first(where: { $0.name.caseInsensitiveCompare(song.artist) == .orderedSame }) ?? searchRes.artists.first {
                targetArtist = matched
            }

            if let artist = targetArtist {
                if !self.libraryVM.navigationPath.isEmpty {
                    self.libraryVM.navigationPath = NavigationPath()
                    try? await Task.sleep(nanoseconds: 60_000_000)
                }
                var path = NavigationPath()
                path.append(artist)
                self.libraryVM.navigationPath = path
            } else {
                self.libraryVM.openLibrarySearch(query: song.artist, scope: .artist)
            }
        }
    }

    public func navigateToAlbum(for song: Song) {
        isNowPlayingSheetPresented = false
        selectedTab = 1
        libraryVM.librarySearchQuery = ""

        Task { @MainActor [weak self] in
            guard let self = self else { return }
            try? await Task.sleep(nanoseconds: 240_000_000)

            var resolvedSong = song
            if (resolvedSong.albumId ?? "").isEmpty {
                if let cached = self.libraryVM.allSongs.first(where: { $0.id == song.id }),
                   let cid = cached.albumId, !cid.isEmpty {
                    resolvedSong = cached
                } else if let fetched = try? await self.subsonicService.getSong(songId: song.id) {
                    resolvedSong = fetched
                }
            }

            var targetAlbum: Album? = nil
            if let albumId = resolvedSong.albumId, !albumId.isEmpty {
                targetAlbum = self.libraryVM.albums.first(where: { $0.id == albumId })
                    ?? self.libraryVM.newestAlbums.first(where: { $0.id == albumId })
                    ?? self.libraryVM.frequentAlbums.first(where: { $0.id == albumId })
                    ?? self.libraryVM.starredAlbums.first(where: { $0.id == albumId })
                    ?? Album(
                        id: albumId,
                        title: resolvedSong.album ?? "Album",
                        artist: resolvedSong.artist,
                        artistId: resolvedSong.artistId,
                        coverArt: resolvedSong.coverArt,
                        year: resolvedSong.year,
                        genre: resolvedSong.genre
                    )
            } else if let albumTitle = resolvedSong.album, !albumTitle.isEmpty {
                let knownAlbums = self.libraryVM.albums + self.libraryVM.newestAlbums + self.libraryVM.frequentAlbums + self.libraryVM.starredAlbums
                if let localMatch = knownAlbums.first(where: {
                    $0.title.caseInsensitiveCompare(albumTitle) == .orderedSame &&
                    $0.artist.localizedCaseInsensitiveContains(resolvedSong.artist)
                }) ?? knownAlbums.first(where: {
                    $0.title.caseInsensitiveCompare(albumTitle) == .orderedSame
                }) {
                    targetAlbum = localMatch
                } else if let searchRes = try? await self.subsonicService.searchAll(query: albumTitle) {
                    targetAlbum = searchRes.albums.first(where: {
                        $0.title.caseInsensitiveCompare(albumTitle) == .orderedSame &&
                        $0.artist.localizedCaseInsensitiveContains(resolvedSong.artist)
                    }) ?? searchRes.albums.first(where: {
                        $0.title.caseInsensitiveCompare(albumTitle) == .orderedSame
                    }) ?? searchRes.albums.first
                }
            }

            if let album = targetAlbum {
                if !self.libraryVM.navigationPath.isEmpty {
                    self.libraryVM.navigationPath = NavigationPath()
                    try? await Task.sleep(nanoseconds: 60_000_000)
                }
                var path = NavigationPath()
                path.append(album)
                self.libraryVM.navigationPath = path
            } else if let albumTitle = resolvedSong.album, !albumTitle.isEmpty {
                self.libraryVM.openLibrarySearch(query: albumTitle, scope: .album)
            } else {
                self.libraryVM.openLibrarySearch(query: resolvedSong.artist, scope: .all)
            }
        }
    }

    // MARK: - Roon-Style Signal Path Builder

    public func buildSignalPathNodes() -> [SignalPathNode] {
        guard let song = displayedSong else { return [] }
        let specs = localPlayer.liveAudioSpecs
        let codec = (specs.codec ?? song.suffix ?? "AUDIO").uppercased()
        let bitDepth = specs.bitDepth ?? song.bitDepth
        let sampleRate = specs.sampleRateHz ?? song.samplingRate
        let channels = specs.channels ?? song.channelCount ?? 2

        var sourceDetailParts: [String] = [codec]
        if let bd = bitDepth, bd > 0 { sourceDetailParts.append("\(bd)-bit") }
        if let sr = sampleRate, sr > 0 {
            let khz = Double(sr) / 1000.0
            sourceDetailParts.append(khz.truncatingRemainder(dividingBy: 1) == 0 ? String(format: "%.0f kHz", khz) : String(format: "%.1f kHz", khz))
        } else if let br = song.bitRate, br > 0 {
            sourceDetailParts.append("\(br) kbps")
        }
        sourceDetailParts.append(channels == 2 ? "Stereo" : "\(channels)ch")

        let sourceTier: SignalQualityTier = song.isLosslessCodec ? .lossless : .high
        var nodes: [SignalPathNode] = [
            SignalPathNode(
                id: "source",
                stage: "SOURCE",
                title: isPlayingFromOfflineCache ? "Offline Local Storage" : "Navidrome Media Server",
                detail: sourceDetailParts.joined(separator: " • "),
                iconName: isPlayingFromOfflineCache ? "internaldrive.fill" : "server.rack",
                tier: sourceTier
            )
        ]

        if isJukeboxMode {
            nodes.append(SignalPathNode(
                id: "jukebox-transport",
                stage: "SERVER ENGINE",
                title: "Navidrome Jukebox (MPV)",
                detail: "Direct local file playback on server host",
                iconName: "cpu",
                tier: sourceTier
            ))
            nodes.append(SignalPathNode(
                id: "jukebox-out",
                stage: "OUTPUT",
                title: "Server DAC / Audio Hardware",
                detail: "Gain \(Int((jukeboxService.gain * 100).rounded()))%",
                iconName: "hifispeaker.2.fill",
                tier: sourceTier
            ))
            return nodes
        }

        let activeQ = NetworkMonitorService.shared.activeQuality
        let isOriginal = (activeQ == .original) || isPlayingFromOfflineCache
        nodes.append(SignalPathNode(
            id: "transport",
            stage: "TRANSPORT",
            title: isPlayingFromOfflineCache ? "Local File Stream" : "\(NetworkMonitorService.shared.connectionType.rawValue) Stream",
            detail: isOriginal ? "Bit-for-bit original stream" : "Transcoded to \(activeQ.displayName)",
            iconName: isPlayingFromOfflineCache ? "bolt.fill" : "wifi",
            tier: isOriginal ? sourceTier : .enhanced
        ))

        let ramMB = String(format: "%.1f MB", Double(localPlayer.ringBufferBytes) / (1024.0 * 1024.0))
        nodes.append(SignalPathNode(
            id: "ringbuffer",
            stage: "RING BUFFER",
            title: localPlayer.isGaplessArmed ? "Gapless Queue Armed" : "AVQueuePlayer Buffer",
            detail: "\(localPlayer.bufferedSongIds.count) next track(s) pre-fetched in RAM (\(ramMB))",
            iconName: "memorychip",
            tier: isOriginal ? sourceTier : .enhanced
        ))

        if isCasting {
            nodes.append(SignalPathNode(
                id: "cast-out",
                stage: "OUTPUT",
                title: activeDeviceName,
                detail: "WebSocket Audio Relay",
                iconName: "desktopcomputer",
                tier: .high
            ))
        } else {
            nodes.append(SignalPathNode(
                id: "ios-dsp",
                stage: "AUDIO ENGINE",
                title: "iOS CoreAudio / AVAudioSession",
                detail: "24/32-bit float mixer • Output gain \(Int((localPlayer.volume * 100).rounded()))%",
                iconName: "waveform.path.ecg",
                tier: isOriginal ? sourceTier : .enhanced
            ))
            nodes.append(SignalPathNode(
                id: "ios-out",
                stage: "OUTPUT",
                title: "iPhone / AirPlay / Bluetooth",
                detail: "iOS System Audio Route",
                iconName: "headphones",
                tier: isOriginal ? sourceTier : .enhanced
            ))
        }

        return nodes
    }

    // MARK: - Output Selection & Handoff

    public func selectOutputMode(_ target: PlaybackOutputMode, castDevice: CastDevice? = nil) {
        let pos = currentTime
        let wasPlaying = isPlaying
        let activeSong = displayedSong

        switch target {
        case .local:
            if outputMode == .jukebox {
                jukeboxService.stop()
                jukeboxService.setActiveMode(false)
                if !jukeboxService.queue.isEmpty {
                    self.queue = jukeboxService.queue
                    self.queueIndex = max(0, min(jukeboxService.currentIndex, queue.count - 1))
                }
            } else if outputMode == .pcCast {
                castService.pause()
                castService.activeDeviceId = "local"
            }
            outputMode = .local
            if let song = activeSong {
                self.currentSong = song
                onSongChanged(song)
                playLocallyWithCache(song, startTime: pos)
                if !wasPlaying {
                    localPlayer.pause()
                }
            }

        case .jukebox:
            if outputMode == .local {
                localPlayer.pause()
            } else if outputMode == .pcCast {
                castService.pause()
                castService.activeDeviceId = "local"
            }
            outputMode = .jukebox
            jukeboxService.setActiveMode(true)
            if !queue.isEmpty && (wasPlaying || activeSong != nil) {
                jukeboxService.playQueue(
                    queue,
                    startIndex: max(0, min(queueIndex, queue.count - 1)),
                    offsetSeconds: Int(pos),
                    autoStart: wasPlaying
                )
            } else {
                jukeboxService.refreshFullState()
            }

        case .pcCast:
            guard let device = castDevice else { return }
            if outputMode == .local {
                localPlayer.pause()
            } else if outputMode == .jukebox {
                jukeboxService.stop()
                jukeboxService.setActiveMode(false)
            }
            outputMode = .pcCast
            castService.selectDevice(device, currentSong: activeSong, currentPosition: pos, isPlaying: wasPlaying)
        }
    }

    public func selectDevice(_ device: CastDevice) {
        if device.id == "local" {
            selectOutputMode(.local)
        } else if device.isJukebox {
            selectOutputMode(.jukebox)
        } else {
            selectOutputMode(.pcCast, castDevice: device)
        }
    }

    public func reconnectServicesAfterSettingsChange() {
        jukeboxService.startMonitoring()
        castService.connectToRelay(host: subsonicService.relayHost, port: subsonicService.relayPort)
    }
}
