import Foundation
import AVFoundation
import MediaPlayer
import UIKit

public final class AudioPlayerService: ObservableObject {
    @Published public var currentSong: Song?
    @Published public var isPlaying: Bool = false
    @Published public var currentTime: Double = 0
    @Published public var duration: Double = 0
    @Published public var volume: Float = 0.8

    public var onTrackEnded: (() -> Void)?
    public var onRemoteNext: (() -> Void)?
    public var onRemotePrev: (() -> Void)?

    private var player: AVPlayer?
    private var timeObserverToken: Any?
    private var endObserverToken: NSObjectProtocol?
    private var cachedArtworkImage: UIImage?
    private var cachedArtworkUrl: String?

    public init() {
        configureAudioSession()
        setupRemoteCommandCenter()
    }

    deinit {
        if let token = timeObserverToken {
            player?.removeTimeObserver(token)
        }
        if let endToken = endObserverToken {
            NotificationCenter.default.removeObserver(endToken)
        }
    }

    private func configureAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.defaultToSpeaker, .allowBluetooth, .allowAirPlay])
            try session.setActive(true)
        } catch {
            print("[AudioPlayerService] Failed to set AVAudioSession category: \(error)")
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

    public func loadAndPlay(song: Song, overrideUrl: URL? = nil, startTime: Double = 0) {
        guard let url = overrideUrl ?? song.streamUrl else {
            DiagnosticLogger.log(.error, "AudioPlayerService missing URL for '\(song.title)'")
            return
        }
        self.currentSong = song
        DiagnosticLogger.log(.info, "Playing '\(song.title)' from \(url.isFileURL ? "offline cache" : "stream")")

        if let token = timeObserverToken {
            player?.removeTimeObserver(token)
            timeObserverToken = nil
        }
        if let endToken = endObserverToken {
            NotificationCenter.default.removeObserver(endToken)
            endObserverToken = nil
        }

        let playerItem = AVPlayerItem(url: url)
        self.player = AVPlayer(playerItem: playerItem)
        self.player?.volume = volume
        self.currentTime = startTime
        self.duration = song.duration

        endObserverToken = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: playerItem,
            queue: .main
        ) { [weak self] _ in
            self?.onTrackEnded?()
        }

        let interval = CMTime(seconds: 0.25, preferredTimescale: CMTimeScale(NSEC_PER_SEC))
        self.timeObserverToken = player?.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            guard let self = self else { return }
            let secs = time.seconds
            if !secs.isNaN && !secs.isInfinite {
                self.currentTime = secs
            }
            if let itemDuration = self.player?.currentItem?.duration.seconds,
               !itemDuration.isNaN && !itemDuration.isInfinite && itemDuration > 0 {
                self.duration = itemDuration
            } else {
                self.duration = song.duration
            }
            self.updateNowPlayingInfo()
        }

        if startTime > 0 {
            seek(to: startTime)
        }

        loadArtworkIfNeeded(for: song)
        play()
        updateNowPlayingInfo()
    }

    public func play() {
        player?.play()
        isPlaying = true
        updateNowPlayingInfo()
    }

    public func pause() {
        player?.pause()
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
        let targetTime = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        player?.seek(to: targetTime, toleranceBefore: .zero, toleranceAfter: .zero)
        currentTime = max(0, seconds)
        updateNowPlayingInfo()
    }

    public func setVolume(_ vol: Float) {
        self.volume = max(0, min(1, vol))
        player?.volume = self.volume
    }

    private func loadArtworkIfNeeded(for song: Song) {
        guard let urlStr = song.coverArt, urlStr != cachedArtworkUrl, let url = URL(string: urlStr) else {
            return
        }
        cachedArtworkUrl = urlStr
        Task { [weak self] in
            guard let (data, _) = try? await URLSession.shared.data(from: url),
                  let image = UIImage(data: data) else { return }
            await MainActor.run {
                self?.cachedArtworkImage = image
                self?.updateNowPlayingInfo()
            }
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
