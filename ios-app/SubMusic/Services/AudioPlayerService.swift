import Foundation
import AVFoundation
import MediaPlayer
import CoreMedia
import UIKit

public final class AudioPlayerService: ObservableObject {
    private struct RingBufferSlot {
        let songId: String
        let title: String
        let url: URL
        let data: Data
        let asset: AVURLAsset
    }

    @Published public var currentSong: Song?
    @Published public var isPlaying: Bool = false
    @Published public var currentTime: Double = 0
    @Published public var duration: Double = 0
    @Published public var volume: Float = 0.8
    @Published public var bufferedSongIds: [String] = []
    @Published public var ringBufferBytes: Int = 0
    @Published public var liveAudioSpecs = LiveStreamAudioSpecs()
    @Published public var isGaplessArmed: Bool = false
    @Published public var isVideoStream: Bool = false
    @Published public var isAudioOnlyMode: Bool = false
    @Published public var captionsEnabled: Bool = false

    public var activePlayer: AVQueuePlayer? {
        queuePlayer
    }

    public var onTrackEnded: (() -> Void)?
    public var onGaplessAdvanced: ((Song) -> Void)?
    public var onRemoteNext: (() -> Void)?
    public var onRemotePrev: (() -> Void)?

    private var queuePlayer: AVQueuePlayer?
    private var timeObserverToken: Any?
    private var endObserverToken: NSObjectProtocol?
    private var failedToEndObserverToken: NSObjectProtocol?
    private var itemObserver: NSKeyValueObservation?
    private var itemStatusObserver: NSKeyValueObservation?
    private var cachedArtworkImage: UIImage?
    private var cachedArtworkUrl: String?
    private var isSeeking: Bool = false
    private var seekGeneration: UInt64 = 0
    private var loadGeneration: UInt64 = 0

    // Fixed 2-slot in-memory ring buffer for next 1-2 songs
    private let ringCapacity = 2
    private var ringSlots: [RingBufferSlot] = []
    private var ringWriteIndex = 0
    private var prefetchTask: Task<Void, Never>?
    private var queuedItemSongMap: [ObjectIdentifier: Song] = [:]
    private var activeQueueSongs: [Song] = []
    private var currentItemIsLocalFile: Bool = false

    private let memorySession: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.urlCache = URLCache(memoryCapacity: 90 * 1024 * 1024, diskCapacity: 0, diskPath: nil)
        cfg.requestCachePolicy = .returnCacheDataElseLoad
        return URLSession(configuration: cfg)
    }()

    public init() {
        configureAudioSession()
        setupRemoteCommandCenter()
    }

    deinit {
        prefetchTask?.cancel()
        if let token = timeObserverToken {
            queuePlayer?.removeTimeObserver(token)
        }
        if let endToken = endObserverToken {
            NotificationCenter.default.removeObserver(endToken)
        }
        if let failedToken = failedToEndObserverToken {
            NotificationCenter.default.removeObserver(failedToken)
        }
        itemObserver?.invalidate()
        itemStatusObserver?.invalidate()
    }

    private func configureAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.defaultToSpeaker, .allowBluetooth, .allowAirPlay])
            try session.setActive(true)
        } catch {
            DiagnosticLogger.log(.error, "AVAudioSession failed: \(error.localizedDescription)")
        }
    }

    private func setupRemoteCommandCenter() {
        let commandCenter = MPRemoteCommandCenter.shared()

        commandCenter.playCommand.addTarget { [weak self] _ in
            self?.play()
            return .success
        }

        commandCenter.pauseCommand.addTarget { [weak self] _ in
            self?.pause()
            return .success
        }

        commandCenter.nextTrackCommand.addTarget { [weak self] _ in
            self?.onRemoteNext?()
            return .success
        }

        commandCenter.previousTrackCommand.addTarget { [weak self] _ in
            self?.onRemotePrev?()
            return .success
        }

        commandCenter.changePlaybackPositionCommand.addTarget { [weak self] event in
            if let positionEvent = event as? MPChangePlaybackPositionCommandEvent {
                self?.seek(to: positionEvent.positionTime)
                return .success
            }
            return .commandFailed
        }
    }

    public func loadAndPlay(
        song: Song,
        overrideUrl: URL? = nil,
        upcoming: [(song: Song, url: URL)] = [],
        startTime: Double = 0,
        preferredMaxResolution: CGSize? = nil,
        audioOnly: Bool = false
    ) {
        guard let url = overrideUrl ?? song.streamUrl else {
            DiagnosticLogger.log(.error, "AudioPlayerService missing URL for '\(song.title)'")
            return
        }

        loadGeneration &+= 1
        let currentLoadGen = loadGeneration
        isSeeking = false
        seekGeneration &+= 1

        prefetchTask?.cancel()
        queuedItemSongMap.removeAll()
        activeQueueSongs = upcoming.map { $0.song }
        self.currentSong = song
        self.liveAudioSpecs = LiveStreamAudioSpecs(
            codec: song.suffix?.uppercased(),
            bitDepth: song.bitDepth,
            sampleRateHz: song.samplingRate,
            channels: song.channelCount,
            bitRateKbps: song.bitRate
        )
        DiagnosticLogger.log(.info, "Playing '\(song.title)' (\(url.isFileURL ? "offline cache" : "stream"))")

        if let token = timeObserverToken {
            queuePlayer?.removeTimeObserver(token)
            timeObserverToken = nil
        }
        if let endToken = endObserverToken {
            NotificationCenter.default.removeObserver(endToken)
            endObserverToken = nil
        }
        if let failedToken = failedToEndObserverToken {
            NotificationCenter.default.removeObserver(failedToken)
            failedToEndObserverToken = nil
        }
        itemObserver?.invalidate()
        itemObserver = nil
        itemStatusObserver?.invalidate()
        itemStatusObserver = nil

        // Stop and clear previous player so old streams cannot stall or fire stale events
        if let oldPlayer = queuePlayer {
            oldPlayer.pause()
            oldPlayer.removeAllItems()
            queuePlayer = nil
        }

        // Only reuse ring-buffer asset for local files; remote streams get a fresh AVURLAsset
        // so a stalled/consumed pre-fetch asset never blocks playback on rapid Next/Prev.
        let primaryItem: AVPlayerItem
        if url.isFileURL, let slot = ringSlots.first(where: { $0.songId == song.id }) {
            primaryItem = AVPlayerItem(asset: slot.asset)
            DiagnosticLogger.log(.cache, "Ring-buffer hit for '\(song.title)' (offline)")
        } else {
            let asset = AVURLAsset(url: url)
            primaryItem = AVPlayerItem(asset: asset)
        }
        if audioOnly {
            primaryItem.preferredMaximumResolution = CGSize(width: 1, height: 1)
            primaryItem.preferredPeakBitRate = 256_000
        } else if let maxRes = preferredMaxResolution, maxRes != .zero {
            primaryItem.preferredMaximumResolution = maxRes
            primaryItem.preferredPeakBitRate = 0
        }
        queuedItemSongMap[ObjectIdentifier(primaryItem)] = song

        let player = AVQueuePlayer(playerItem: primaryItem)
        player.automaticallyWaitsToMinimizeStalling = !url.isFileURL
        player.actionAtItemEnd = .advance
        player.volume = volume
        self.queuePlayer = player
        self.currentItemIsLocalFile = url.isFileURL
        self.isVideoStream = song.isVideo && !audioOnly
        self.isAudioOnlyMode = audioOnly
        self.captionsEnabled = false
        self.currentTime = startTime
        self.duration = song.duration
        self.isGaplessArmed = false
        if audioOnly {
            applyVideoTrackEnabled(false, on: primaryItem)
        }

        observeItemStatus(primaryItem, song: song, url: url, startTime: startTime, loadGen: currentLoadGen)

        endObserverToken = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let self = self,
                  self.loadGeneration == currentLoadGen,
                  let finishedItem = notification.object as? AVPlayerItem else { return }
            let finishedId = ObjectIdentifier(finishedItem)
            if self.queuedItemSongMap[finishedId] != nil {
                self.queuedItemSongMap.removeValue(forKey: finishedId)
                // If AVQueuePlayer had no pre-queued next item, notify ViewModel
                if self.queuePlayer?.items().count ?? 0 <= 1 {
                    self.onTrackEnded?()
                }
            }
        }

        failedToEndObserverToken = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: primaryItem,
            queue: .main
        ) { [weak self] notification in
            guard let self = self, self.loadGeneration == currentLoadGen else { return }
            let err = (notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription ?? "unknown"
            DiagnosticLogger.log(.error, "Playback failed for '\(song.title)': \(err)")
        }

        itemObserver = player.observe(\.currentItem, options: [.new]) { [weak self] qPlayer, _ in
            Task { @MainActor [weak self] in
                guard let self = self,
                      self.loadGeneration == currentLoadGen,
                      let newItem = qPlayer.currentItem else { return }
                self.inspectAudioSpecs(for: newItem)
                if let nextSong = self.queuedItemSongMap[ObjectIdentifier(newItem)],
                   nextSong.id != self.currentSong?.id {
                    self.currentSong = nextSong
                    self.currentItemIsLocalFile = (newItem.asset as? AVURLAsset)?.url.isFileURL ?? false
                    self.currentTime = 0
                    self.duration = nextSong.duration
                    self.loadArtworkIfNeeded(for: nextSong)
                    self.updateNowPlayingInfo()
                    self.onGaplessAdvanced?(nextSong)
                    DiagnosticLogger.log(.info, "Gapless transition -> '\(nextSong.title)'")
                }
            }
        }

        let interval = CMTime(seconds: 0.25, preferredTimescale: CMTimeScale(NSEC_PER_SEC))
        self.timeObserverToken = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            guard let self = self,
                  self.loadGeneration == currentLoadGen,
                  !self.isSeeking else { return }
            let rawSecs = time.seconds
            let secs = (!rawSecs.isNaN && !rawSecs.isInfinite && rawSecs >= 0) ? rawSecs : self.currentTime
            self.currentTime = secs
            self.duration = self.resolvedPlaybackDuration(currentTime: secs)
            self.updateNowPlayingInfo()
        }

        if startTime > 0 {
            seek(to: startTime)
        }

        inspectAudioSpecs(for: primaryItem)
        loadArtworkIfNeeded(for: song)
        play()
        updateNowPlayingInfo()

        // Start pre-fetching next 1-2 tracks into memory ring buffer for gapless playback
        prefetchUpcoming(Array(upcoming.prefix(ringCapacity)))
    }

    private func observeItemStatus(_ item: AVPlayerItem, song: Song, url: URL, startTime: Double, loadGen: UInt64) {
        itemStatusObserver?.invalidate()
        itemStatusObserver = item.observe(\.status, options: [.new]) { [weak self] observedItem, _ in
            Task { @MainActor [weak self] in
                guard let self = self, self.loadGeneration == loadGen else { return }
                switch observedItem.status {
                case .readyToPlay:
                    if self.isPlaying, self.queuePlayer?.rate == 0 {
                        self.queuePlayer?.play()
                    }
                case .failed:
                    let msg = observedItem.error?.localizedDescription ?? "Unknown AVPlayerItem error"
                    DiagnosticLogger.log(.error, "AVPlayerItem failed for '\(song.title)': \(msg)")
                    self.isPlaying = false
                    self.updateNowPlayingInfo()
                case .unknown:
                    break
                @unknown default:
                    break
                }
            }
        }
    }

    private func resolvedPlaybackDuration(currentTime secs: Double) -> Double {
        let metaDuration = currentSong?.duration ?? 0
        var best = metaDuration

        if let item = queuePlayer?.currentItem, item.status == .readyToPlay {
            let itemDuration = item.duration.seconds
            if !itemDuration.isNaN && !itemDuration.isInfinite && itemDuration > 0 {
                if currentItemIsLocalFile || metaDuration <= 0 {
                    best = itemDuration
                } else if itemDuration > metaDuration || abs(itemDuration - metaDuration) <= 3.0 {
                    // For remote/transcoded streams, ignore underestimated header durations
                    best = itemDuration
                }
            }
        }

        // Prevent the scrubber from pinning at 100% while audio is still actively playing
        if best > 0 && secs >= best - 0.1 {
            best = secs + 0.5
        }
        return best
    }

    public func updateUpcomingPrefetch(_ upcoming: [(song: Song, url: URL)]) {
        prefetchUpcoming(Array(upcoming.prefix(ringCapacity)))
    }

    private func prefetchUpcoming(_ upcoming: [(song: Song, url: URL)]) {
        prefetchTask?.cancel()
        guard !upcoming.isEmpty else {
            self.isGaplessArmed = false
            return
        }

        prefetchTask = Task { [weak self] in
            guard let self = self else { return }
            for (index, entry) in upcoming.enumerated() {
                if Task.isCancelled { return }

                // Skip network fetch if already in ring buffer
                let existingSlot = await MainActor.run {
                    self.ringSlots.first(where: { $0.songId == entry.song.id })
                }

                let targetAsset: AVURLAsset
                if let slot = existingSlot {
                    targetAsset = slot.asset
                } else if entry.url.isFileURL {
                    let asset = AVURLAsset(url: entry.url)
                    _ = try? await asset.load(.isPlayable, .tracks, .duration)
                    await MainActor.run {
                        self.writeRingSlot(RingBufferSlot(
                            songId: entry.song.id,
                            title: entry.song.title,
                            url: entry.url,
                            data: Data(),
                            asset: asset
                        ))
                    }
                    targetAsset = asset
                } else {
                    do {
                        let (data, _) = try await self.memorySession.data(from: entry.url)
                        if Task.isCancelled { return }
                        // Cap single track in RAM at 45 MB to stay memory-safe
                        let cappedData = data.count <= 45 * 1024 * 1024 ? data : Data()
                        let asset = AVURLAsset(url: entry.url)
                        _ = try? await asset.load(.isPlayable, .tracks, .duration)
                        await MainActor.run {
                            self.writeRingSlot(RingBufferSlot(
                                songId: entry.song.id,
                                title: entry.song.title,
                                url: entry.url,
                                data: cappedData,
                                asset: asset
                            ))
                        }
                        targetAsset = asset
                        DiagnosticLogger.log(.cache, "Ring-buffer pre-fetched #\(index + 1): '\(entry.song.title)' (\(data.count / 1024) KB)")
                    } catch {
                        continue
                    }
                }

                // Queue the very next track onto AVQueuePlayer for gapless playback
                if index == 0 {
                    await MainActor.run {
                        guard let qPlayer = self.queuePlayer else { return }
                        let alreadyQueued = self.queuedItemSongMap.values.contains(where: { $0.id == entry.song.id })
                        if !alreadyQueued && qPlayer.items().count < 2 {
                            let nextItem = AVPlayerItem(asset: targetAsset)
                            self.queuedItemSongMap[ObjectIdentifier(nextItem)] = entry.song
                            qPlayer.insert(nextItem, after: qPlayer.items().last)
                            self.isGaplessArmed = true
                        }
                    }
                }
            }
        }
    }

    @MainActor
    private func writeRingSlot(_ slot: RingBufferSlot) {
        if let existingIdx = ringSlots.firstIndex(where: { $0.songId == slot.songId }) {
            ringSlots[existingIdx] = slot
        } else if ringSlots.count < ringCapacity {
            ringSlots.append(slot)
        } else {
            ringSlots[ringWriteIndex % ringCapacity] = slot
            ringWriteIndex = (ringWriteIndex + 1) % ringCapacity
        }
        bufferedSongIds = ringSlots.map { $0.songId }
        ringBufferBytes = ringSlots.reduce(0) { $0 + $1.data.count }
    }

    private func inspectAudioSpecs(for item: AVPlayerItem) {
        Task { [weak self] in
            guard let tracks = try? await item.asset.loadTracks(withMediaType: .audio),
                  let audioTrack = tracks.first,
                  let formatDescs = try? await audioTrack.load(.formatDescriptions),
                  let desc = formatDescs.first else { return }

            let asbdPtr = CMAudioFormatDescriptionGetStreamBasicDescription(desc)
            let mediaSubType = CMFormatDescriptionGetMediaSubType(desc)
            let codecStr = Self.fourCharCodeToString(mediaSubType)

            await MainActor.run { [weak self] in
                guard let self = self else { return }
                var specs = self.liveAudioSpecs
                if let asbd = asbdPtr?.pointee {
                    if asbd.mSampleRate > 0 {
                        specs.sampleRateHz = specs.sampleRateHz ?? Int(asbd.mSampleRate)
                    }
                    if asbd.mBitsPerChannel > 0 {
                        specs.bitDepth = specs.bitDepth ?? Int(asbd.mBitsPerChannel)
                    }
                    if asbd.mChannelsPerFrame > 0 {
                        specs.channels = specs.channels ?? Int(asbd.mChannelsPerFrame)
                    }
                }
                if specs.codec == nil || specs.codec?.isEmpty == true {
                    specs.codec = codecStr
                }
                self.liveAudioSpecs = specs
            }
        }
    }

    private static func fourCharCodeToString(_ code: FourCharCode) -> String {
        let bytes: [CChar] = [
            CChar((code >> 24) & 0xff),
            CChar((code >> 16) & 0xff),
            CChar((code >> 8) & 0xff),
            CChar(code & 0xff),
            0
        ]
        return String(cString: bytes).trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    public func play() {
        queuePlayer?.play()
        isPlaying = true
        updateNowPlayingInfo()
    }

    public func pause() {
        queuePlayer?.pause()
        isPlaying = false
        updateNowPlayingInfo()
    }

    public func togglePlayPause() {
        if isPlaying {
            pause()
        } else {
            play()
        }
    }

    public func seek(to seconds: Double) {
        let clamped = max(0, seconds)
        seekGeneration &+= 1
        let currentSeekGen = seekGeneration
        isSeeking = true
        currentTime = clamped
        updateNowPlayingInfo()

        let targetTime = CMTime(seconds: clamped, preferredTimescale: 600)
        let tolerance: CMTime = currentItemIsLocalFile ? .zero : CMTime(seconds: 0.35, preferredTimescale: 600)

        guard let player = queuePlayer else {
            isSeeking = false
            return
        }

        player.seek(to: targetTime, toleranceBefore: tolerance, toleranceAfter: tolerance) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self, self.seekGeneration == currentSeekGen else { return }
                self.isSeeking = false
                if let actual = self.queuePlayer?.currentTime().seconds,
                   !actual.isNaN && !actual.isInfinite && actual >= 0 {
                    self.currentTime = actual
                }
                self.updateNowPlayingInfo()
            }
        }
    }

    public func setVolume(_ vol: Float) {
        self.volume = max(0, min(1, vol))
        queuePlayer?.volume = self.volume
    }

    /// Seamlessly toggles YouTube Video vs True Audio-Only mode while preserving exact playback position.
    public func setAudioOnlyMode(_ audioOnly: Bool, preferredVideoResolution: CGSize = CGSize(width: 3840, height: 2160)) {
        self.isAudioOnlyMode = audioOnly
        self.isVideoStream = !audioOnly && (currentSong?.isYouTubeStream == true)
        guard let item = queuePlayer?.currentItem else { return }

        if audioOnly {
            item.preferredMaximumResolution = CGSize(width: 1, height: 1)
            item.preferredPeakBitRate = 256_000
            applyVideoTrackEnabled(false, on: item)
        } else {
            item.preferredMaximumResolution = preferredVideoResolution
            item.preferredPeakBitRate = 0
            applyVideoTrackEnabled(true, on: item)
        }
    }

    /// Updates the maximum video resolution on the active HLS stream without restarting playback.
    public func setPreferredVideoResolution(_ resolution: CGSize) {
        guard !isAudioOnlyMode, let item = queuePlayer?.currentItem else { return }
        item.preferredMaximumResolution = resolution
        item.preferredPeakBitRate = 0
    }

    /// Toggles closed captions / subtitles on the active AVPlayerItem.
    public func setCaptionsEnabled(_ enabled: Bool) {
        self.captionsEnabled = enabled
        guard let item = queuePlayer?.currentItem else { return }
        Task { @MainActor in
            guard let group = try? await item.asset.loadMediaSelectionGroup(for: .legible) else { return }
            if enabled {
                let englishOption = group.options.first {
                    ($0.extendedLanguageTag ?? "").lowercased().hasPrefix("en")
                } ?? group.options.first
                if let opt = englishOption {
                    item.select(opt, in: group)
                }
            } else {
                item.select(nil, in: group)
            }
        }
    }

    private func applyVideoTrackEnabled(_ enabled: Bool, on item: AVPlayerItem) {
        for track in item.tracks {
            if track.assetTrack?.mediaType == .video {
                track.isEnabled = enabled
            }
        }
        // Also re-apply shortly after tracks populate for freshly opened HLS items
        Task { @MainActor [weak self, weak item] in
            try? await Task.sleep(nanoseconds: 450_000_000)
            guard let self, let item, self.queuePlayer?.currentItem === item else { return }
            let shouldEnable = !self.isAudioOnlyMode
            for track in item.tracks {
                if track.assetTrack?.mediaType == .video {
                    track.isEnabled = shouldEnable
                }
            }
        }
    }

    private func loadArtworkIfNeeded(for song: Song) {
        guard let urlStr = song.coverArt, urlStr != cachedArtworkUrl else {
            return
        }
        cachedArtworkUrl = urlStr
        Task { @MainActor [weak self] in
            guard let image = await ImageCacheService.shared.loadImage(from: urlStr) else { return }
            self?.cachedArtworkImage = image
            self?.updateNowPlayingInfo()
        }
    }

    private func updateNowPlayingInfo() {
        guard let song = currentSong else { return }

        var nowPlayingInfo = [String: Any]()
        nowPlayingInfo[MPMediaItemPropertyTitle] = song.title
        nowPlayingInfo[MPMediaItemPropertyArtist] = song.artist
        nowPlayingInfo[MPMediaItemPropertyAlbumTitle] = song.album ?? ""
        nowPlayingInfo[MPMediaItemPropertyPlaybackDuration] = duration > 0 ? duration : song.duration
        nowPlayingInfo[MPNowPlayingInfoPropertyElapsedPlaybackTime] = currentTime
        nowPlayingInfo[MPNowPlayingInfoPropertyPlaybackRate] = isPlaying ? 1.0 : 0.0

        if let image = cachedArtworkImage {
            let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            nowPlayingInfo[MPMediaItemPropertyArtwork] = artwork
        }

        MPNowPlayingInfoCenter.default().nowPlayingInfo = nowPlayingInfo
    }
}
