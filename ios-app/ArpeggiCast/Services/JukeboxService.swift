import Foundation
import Combine

@MainActor
public final class JukeboxService: ObservableObject {
    @Published public var isAvailable: Bool = false
    @Published public var isActiveMode: Bool = false
    @Published public var isPlaying: Bool = false
    @Published public var currentIndex: Int = -1
    @Published public var position: Double = 0
    @Published public var gain: Float = 0.8
    @Published public var queue: [Song] = []
    @Published public var lastError: String?
    @Published public var isSyncing: Bool = false
    @Published public var lastSyncDate: Date?

    public var currentSong: Song? {
        guard currentIndex >= 0 && currentIndex < queue.count else { return nil }
        return queue[currentIndex]
    }

    public var duration: Double {
        return currentSong?.duration ?? 0
    }

    private let subsonic: SubsonicService
    private var pollTimer: Timer?
    private var interpolationTimer: Timer?
    private var volumeDebounceTask: Task<Void, Never>?
    private var lastGainMutationAt: Date = .distantPast

    // Serializes mutations so rapid clicks never race out of order
    private var pendingChain: Task<Void, Never>?
    private var mutationEpoch: UInt64 = 0
    private var lastServerSyncAt: Date = .distantPast
    private var pollTickCount: Int = 0
    private var isPollingInFlight: Bool = false

    public init(subsonicService: SubsonicService) {
        self.subsonic = subsonicService
    }

    deinit {
        pollTimer?.invalidate()
        interpolationTimer?.invalidate()
    }

    // MARK: - Lifecycle & Polling

    public func startMonitoring() {
        stopMonitoring()
        refreshFullState()

        // Smooth 0.25s position interpolation when Jukebox is playing
        interpolationTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                guard self.isActiveMode, self.isPlaying else { return }
                let maxDur = self.duration
                if maxDur > 0 {
                    let softCeiling = maxDur > 2.0 ? maxDur - 1.5 : maxDur
                    if self.position < softCeiling {
                        self.position = min(softCeiling, self.position + 0.25)
                    } else {
                        // Near server track boundary: hold just shy of 100% and poll server state
                        self.pollStatusNow()
                    }
                } else {
                    self.position += 0.25
                }
            }
        }

        // Lightweight server status polling (every 2s when active, 5s when idle)
        pollTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self = self else { return }
                guard self.subsonic.isConfigured else { return }
                self.pollTickCount += 1

                if !self.isActiveMode && !self.isPlaying {
                    // When not actively using Jukebox, poll less aggressively (every 10s)
                    if self.pollTickCount % 5 != 0 { return }
                } else if !self.isPlaying {
                    // When paused in Jukebox mode, poll every 4s
                    if self.pollTickCount % 2 != 0 { return }
                }

                self.pollStatusNow()
            }
        }
    }

    public func stopMonitoring() {
        pollTimer?.invalidate()
        pollTimer = nil
        interpolationTimer?.invalidate()
        interpolationTimer = nil
    }

    public func setActiveMode(_ active: Bool) {
        self.isActiveMode = active
        if active {
            refreshFullState()
        }
    }

    // MARK: - Serial Command Execution

    private func enqueueMutation(_ operation: @escaping () async throws -> JukeboxState?) {
        mutationEpoch &+= 1
        let previous = pendingChain
        pendingChain = Task { @MainActor [weak self] in
            if let previous = previous {
                _ = await previous.result
            }
            guard let self = self else { return }
            do {
                if let state = try await operation() {
                    self.applyStatus(state, forcePosition: true)
                }
                self.isAvailable = true
                self.lastError = nil
            } catch {
                self.handleError(error)
            }
        }
    }

    // MARK: - Sync & Polling

    public func refreshFullState() {
        guard subsonic.isConfigured else {
            isAvailable = false
            lastError = "Configure Navidrome server first."
            DiagnosticLogger.log(.jukebox, "Jukebox refresh skipped: Navidrome server not configured")
            return
        }
        let epochAtStart = mutationEpoch
        isSyncing = true
        DiagnosticLogger.log(.jukebox, "Refreshing Navidrome Jukebox state...")
        Task { @MainActor [weak self] in
            guard let self = self else { return }
            defer { self.isSyncing = false }
            do {
                let state = try await self.subsonic.jukeboxGet()
                guard epochAtStart == self.mutationEpoch else { return }
                let wasAvailable = self.isAvailable
                self.isAvailable = true
                self.lastError = nil
                self.applyFullState(state)
                if !wasAvailable {
                    DiagnosticLogger.log(.jukebox, "Connected to Navidrome Jukebox (\(state.entries?.count ?? 0) queued, playing=\(state.playing))")
                }
            } catch {
                self.handleError(error)
            }
        }
    }

    private func pollStatusNow() {
        guard subsonic.isConfigured, !isPollingInFlight else { return }
        // Skip poll if a mutation just completed < 0.8s ago
        if Date().timeIntervalSince(lastServerSyncAt) < 0.8 { return }

        let epochAtStart = mutationEpoch
        isPollingInFlight = true

        Task { @MainActor [weak self] in
            guard let self = self else { return }
            defer { self.isPollingInFlight = false }
            do {
                let state = try await self.subsonic.jukeboxStatus()
                guard epochAtStart == self.mutationEpoch else { return }
                self.isAvailable = true
                self.lastError = nil

                let indexChanged = state.currentIndex != self.currentIndex
                let outOfBounds = state.currentIndex >= self.queue.count
                let periodicQueueCheck = (self.pollTickCount % 6 == 0)

                self.applyStatus(state, forcePosition: indexChanged)

                if self.queue.isEmpty || outOfBounds || periodicQueueCheck {
                    let full = try await self.subsonic.jukeboxGet()
                    guard epochAtStart == self.mutationEpoch else { return }
                    self.applyFullState(full)
                }
            } catch {
                self.handleError(error)
            }
        }
    }

    private func applyStatus(_ state: JukeboxState, forcePosition: Bool) {
        self.lastSyncDate = Date()
        self.lastServerSyncAt = Date()
        self.currentIndex = state.currentIndex
        self.isPlaying = state.playing
        if Date().timeIntervalSince(lastGainMutationAt) > 1.5 {
            self.gain = Float(max(0, min(1, state.gain)))
        }

        // Smoothly reconcile position without jitter
        let drift = abs(self.position - state.position)
        if forcePosition || !state.playing || drift > 1.8 {
            self.position = max(0, state.position)
        }
    }

    private func applyFullState(_ state: JukeboxState) {
        if let entries = state.entries {
            self.queue = entries
        }
        applyStatus(state, forcePosition: true)
    }

    private func handleError(_ error: Error) {
        let message: String
        if let subErr = error as? SubsonicError {
            switch subErr {
            case .apiError(let code, let apiMsg):
                if code == 50 {
                    self.isAvailable = false
                    message = "User lacks Jukebox permission in Navidrome (error 50)."
                } else {
                    message = "Jukebox error (\(code)): \(apiMsg)"
                }
            default:
                message = subErr.localizedDescription
            }
        } else {
            message = "Cannot communicate with Navidrome Jukebox: \(error.localizedDescription)"
        }
        let changed = (self.lastError != message)
        self.lastError = message
        if changed {
            DiagnosticLogger.log(.error, "Jukebox communication failed: \(message)")
        }
    }

    // MARK: - Playback Controls

    public func playQueue(_ songs: [Song], startIndex: Int = 0, offsetSeconds: Int = 0, autoStart: Bool = true) {
        guard !songs.isEmpty else { return }
        let safeIndex = max(0, min(startIndex, songs.count - 1))

        // Optimistic update
        self.queue = songs
        self.currentIndex = safeIndex
        self.position = Double(max(0, offsetSeconds))
        self.isPlaying = autoStart

        DiagnosticLogger.log(.jukebox, "Jukebox playQueue: \(songs.count) tracks, startIndex=\(safeIndex), offset=\(offsetSeconds)s, autoStart=\(autoStart)")
        let ids = songs.map { $0.id }
        enqueueMutation { [subsonic] in
            _ = try await subsonic.jukeboxSet(songIds: ids)
            var state = try await subsonic.jukeboxSkip(index: safeIndex, offset: offsetSeconds > 0 ? offsetSeconds : nil)
            if autoStart {
                state = try await subsonic.jukeboxStart()
            } else {
                state = try await subsonic.jukeboxStop()
            }
            return state
        }
    }

    public func start() {
        isPlaying = true
        enqueueMutation { [subsonic] in
            try await subsonic.jukeboxStart()
        }
    }

    public func stop() {
        isPlaying = false
        enqueueMutation { [subsonic] in
            try await subsonic.jukeboxStop()
        }
    }

    public func togglePlayPause() {
        if isPlaying {
            stop()
        } else {
            start()
        }
    }

    public func skipTo(index: Int, offsetSeconds: Int = 0, startPlaying: Bool = true) {
        guard index >= 0 && index < queue.count else { return }
        currentIndex = index
        position = Double(max(0, offsetSeconds))
        if startPlaying { isPlaying = true }

        enqueueMutation { [subsonic] in
            var state = try await subsonic.jukeboxSkip(index: index, offset: offsetSeconds > 0 ? offsetSeconds : nil)
            if startPlaying && !state.playing {
                state = try await subsonic.jukeboxStart()
            }
            return state
        }
    }

    public func next() {
        guard !queue.isEmpty else { return }
        let nextIdx = (currentIndex + 1) % queue.count
        skipTo(index: nextIdx, offsetSeconds: 0, startPlaying: true)
    }

    public func prev() {
        guard !queue.isEmpty else { return }
        if position > 3 {
            seek(to: 0)
            return
        }
        let prevIdx = (currentIndex - 1 + queue.count) % queue.count
        skipTo(index: prevIdx, offsetSeconds: 0, startPlaying: true)
    }

    public func seek(to seconds: Double) {
        let targetIdx = max(0, currentIndex)
        guard !queue.isEmpty, targetIdx < queue.count else { return }
        let clampedSeconds = max(0, Int(seconds.rounded()))
        self.position = Double(clampedSeconds)
        let shouldKeepPlaying = self.isPlaying

        enqueueMutation { [subsonic] in
            var state = try await subsonic.jukeboxSkip(index: targetIdx, offset: clampedSeconds)
            if shouldKeepPlaying && !state.playing {
                state = try await subsonic.jukeboxStart()
            }
            return state
        }
    }

    public func setGain(_ newGain: Float) {
        let clamped = max(0, min(1, newGain))
        self.gain = clamped
        self.lastGainMutationAt = Date()
        volumeDebounceTask?.cancel()
        volumeDebounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 80_000_000)
            guard let self = self, !Task.isCancelled else { return }
            self.lastGainMutationAt = Date()
            self.enqueueMutation { [subsonic] in
                try await subsonic.jukeboxSetGain(Double(clamped))
            }
        }
    }

    // MARK: - Queue Management

    public func addSongs(_ songs: [Song]) {
        guard !songs.isEmpty else { return }
        queue.append(contentsOf: songs)
        DiagnosticLogger.log(.jukebox, "Jukebox addSongs: \(songs.count) track(s)")
        let ids = songs.map { $0.id }
        enqueueMutation { [subsonic] in
            try await subsonic.jukeboxAdd(songIds: ids)
        }
    }

    public func playNext(_ song: Song) {
        if queue.isEmpty {
            playQueue([song], startIndex: 0)
            return
        }
        let insertIdx = max(0, min(currentIndex + 1, queue.count))
        var updated = queue
        updated.insert(song, at: insertIdx)
        self.queue = updated
        let wasPlaying = self.isPlaying
        let curIdx = max(0, self.currentIndex)
        let curPos = Int(self.position)

        let ids = updated.map { $0.id }
        enqueueMutation { [subsonic] in
            _ = try await subsonic.jukeboxSet(songIds: ids)
            var state = try await subsonic.jukeboxSkip(index: curIdx, offset: curPos > 0 ? curPos : nil)
            if wasPlaying && !state.playing {
                state = try await subsonic.jukeboxStart()
            }
            return state
        }
    }

    public func removeSong(at index: Int) {
        guard index >= 0 && index < queue.count else { return }
        queue.remove(at: index)
        if index < currentIndex {
            currentIndex -= 1
        } else if index == currentIndex && currentIndex >= queue.count {
            currentIndex = max(-1, queue.count - 1)
        }

        enqueueMutation { [subsonic] in
            try await subsonic.jukeboxRemove(index: index)
        }
    }

    public func shuffle() {
        guard !queue.isEmpty else { return }
        enqueueMutation { [subsonic] in
            _ = try await subsonic.jukeboxShuffle()
            return try await subsonic.jukeboxGet()
        }
    }

    public func clear() {
        queue = []
        currentIndex = -1
        position = 0
        isPlaying = false
        enqueueMutation { [subsonic] in
            try await subsonic.jukeboxClear()
        }
    }
}
