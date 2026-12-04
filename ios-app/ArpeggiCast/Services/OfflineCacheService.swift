import Foundation
import Combine

@MainActor
public final class OfflineCacheService: ObservableObject {
    public static let shared = OfflineCacheService()

    @Published public private(set) var records: [String: CachedTrackRecord] = [:]
    @Published public private(set) var activeDownloadIds: Set<String> = []
    @Published public var autoCacheLimit: Int {
        didSet {
            UserDefaults.standard.set(autoCacheLimit, forKey: "offline_auto_cache_limit")
            enforceAutoCacheLimit()
        }
    }

    private let fileManager = FileManager.default
    private let cacheFolderURL: URL
    private let audioFolderURL: URL
    private let manifestURL: URL
    private var inFlightTasks: Set<String> = []

    public var downloadedTracks: [CachedTrackRecord] {
        records.values.filter { $0.isPinnedDownload }.sorted { $0.cachedAt > $1.cachedAt }
    }

    public var autoCachedTracks: [CachedTrackRecord] {
        records.values.filter { !$0.isPinnedDownload }.sorted { $0.lastAccessedAt > $1.lastAccessedAt }
    }

    public var totalBytes: Int64 {
        records.values.reduce(0) { $0 + $1.fileSizeBytes }
    }

    public var formattedTotalSize: String {
        let mb = Double(totalBytes) / (1024.0 * 1024.0)
        if mb >= 1024.0 {
            return String(format: "%.2f GB", mb / 1024.0)
        }
        return String(format: "%.1f MB", mb)
    }

    private init() {
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        self.cacheFolderURL = appSupport.appendingPathComponent("SubMusicCache", isDirectory: true)
        self.audioFolderURL = cacheFolderURL.appendingPathComponent("Audio", isDirectory: true)
        self.manifestURL = cacheFolderURL.appendingPathComponent("manifest.json")

        if UserDefaults.standard.object(forKey: "offline_auto_cache_limit") != nil {
            self.autoCacheLimit = UserDefaults.standard.integer(forKey: "offline_auto_cache_limit")
        } else {
            self.autoCacheLimit = 10
        }

        try? fileManager.createDirectory(at: audioFolderURL, withIntermediateDirectories: true)
        loadManifest()
    }

    private func loadManifest() {
        guard let data = try? Data(contentsOf: manifestURL),
              let decoded = try? JSONDecoder().decode([CachedTrackRecord].self, from: data) else {
            return
        }
        var valid: [String: CachedTrackRecord] = [:]
        for item in decoded {
            let fileURL = audioFolderURL.appendingPathComponent(item.localFileName)
            if fileManager.fileExists(atPath: fileURL.path) {
                valid[item.song.id] = item
            }
        }
        self.records = valid
    }

    private func saveManifest() {
        let array = Array(records.values)
        if let data = try? JSONEncoder().encode(array) {
            try? data.write(to: manifestURL, options: .atomic)
        }
    }

    public func isDownloaded(_ songId: String) -> Bool {
        return records[songId]?.isPinnedDownload == true
    }

    public func isCached(_ songId: String) -> Bool {
        return localFileURL(for: songId, touchAccess: false) != nil
    }

    public func localFileURL(for songId: String, touchAccess: Bool = true) -> URL? {
        guard var record = records[songId] else { return nil }
        let fileURL = audioFolderURL.appendingPathComponent(record.localFileName)
        guard fileManager.fileExists(atPath: fileURL.path) else {
            records.removeValue(forKey: songId)
            saveManifest()
            return nil
        }
        if touchAccess {
            record.lastAccessedAt = Date()
            records[songId] = record
            saveManifest()
        }
        return fileURL
    }

    public func autoCacheIfNeeded(song: Song, streamUrl: URL, qualityLabel: String) {
        guard autoCacheLimit > 0 else { return }
        if isCached(song.id) {
            _ = localFileURL(for: song.id, touchAccess: true)
            return
        }
        Task {
            await fetchAndStore(song: song, streamUrl: streamUrl, qualityLabel: qualityLabel, pinned: false)
        }
    }

    public func downloadSong(_ song: Song, streamUrl: URL, qualityLabel: String) {
        if var existing = records[song.id], isCached(song.id) {
            existing.isPinnedDownload = true
            records[song.id] = existing
            saveManifest()
            DiagnosticLogger.log(.cache, "Promoted cached track to Offline Download: \(song.title)")
            return
        }
        Task {
            await fetchAndStore(song: song, streamUrl: streamUrl, qualityLabel: qualityLabel, pinned: true)
        }
    }

    public func downloadSongs(_ songs: [Song], streamUrlProvider: @escaping (Song) -> URL?, qualityLabel: String) {
        Task {
            for song in songs {
                if let url = streamUrlProvider(song) ?? song.streamUrl {
                    if let existing = records[song.id], isCached(song.id) {
                        var updated = existing
                        updated.isPinnedDownload = true
                        records[song.id] = updated
                    } else {
                        await fetchAndStore(song: song, streamUrl: url, qualityLabel: qualityLabel, pinned: true)
                    }
                }
            }
            saveManifest()
        }
    }

    private func fetchAndStore(song: Song, streamUrl: URL, qualityLabel: String, pinned: Bool) async {
        guard !inFlightTasks.contains(song.id) else { return }
        inFlightTasks.insert(song.id)
        if pinned { activeDownloadIds.insert(song.id) }

        defer {
            inFlightTasks.remove(song.id)
            activeDownloadIds.remove(song.id)
        }

        do {
            let (tempUrl, response) = try await URLSession.shared.download(from: streamUrl)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                DiagnosticLogger.log(.error, "Cache download HTTP \(http.statusCode) for \(song.title)")
                return
            }

            let ext = resolveExtension(song: song, response: response)
            let safeId = song.id.replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: ":", with: "_")
            let fileName = "\(safeId).\(ext)"
            let destUrl = audioFolderURL.appendingPathComponent(fileName)

            if fileManager.fileExists(atPath: destUrl.path) {
                try? fileManager.removeItem(at: destUrl)
            }
            try fileManager.moveItem(at: tempUrl, to: destUrl)

            let attrs = try? fileManager.attributesOfItem(atPath: destUrl.path)
            let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0

            let now = Date()
            let record = CachedTrackRecord(
                song: song,
                localFileName: fileName,
                fileSizeBytes: size,
                isPinnedDownload: pinned,
                lastAccessedAt: now,
                cachedAt: now,
                qualityLabel: qualityLabel
            )
            records[song.id] = record
            if !pinned {
                enforceAutoCacheLimit()
            }
            saveManifest()
            DiagnosticLogger.log(.cache, "\(pinned ? "Downloaded" : "Auto-cached") '\(song.title)' (\(record.formattedSize), \(qualityLabel))")
        } catch {
            DiagnosticLogger.log(.error, "Failed caching '\(song.title)': \(error.localizedDescription)")
        }
    }

    private func resolveExtension(song: Song, response: URLResponse) -> String {
        if let mime = response.mimeType?.lowercased() {
            if mime.contains("mpeg") || mime.contains("mp3") { return "mp3" }
            if mime.contains("flac") { return "flac" }
            if mime.contains("mp4") || mime.contains("aac") || mime.contains("m4a") { return "m4a" }
            if mime.contains("opus") { return "opus" }
            if mime.contains("ogg") { return "ogg" }
            if mime.contains("wav") { return "wav" }
        }
        if let suffix = song.suffix?.lowercased(), !suffix.isEmpty {
            return suffix
        }
        return "mp3"
    }

    private func enforceAutoCacheLimit() {
        let unpinned = records.values
            .filter { !$0.isPinnedDownload }
            .sorted { $0.lastAccessedAt > $1.lastAccessedAt }

        guard unpinned.count > autoCacheLimit else {
            saveManifest()
            return
        }

        let toEvict = unpinned.dropFirst(max(0, autoCacheLimit))
        for item in toEvict {
            let fileUrl = audioFolderURL.appendingPathComponent(item.localFileName)
            try? fileManager.removeItem(at: fileUrl)
            records.removeValue(forKey: item.song.id)
            DiagnosticLogger.log(.cache, "Evicted old auto-cache track: \(item.song.title)")
        }
        saveManifest()
    }

    public func removeTrack(songId: String) {
        if let rec = records.removeValue(forKey: songId) {
            let fileUrl = audioFolderURL.appendingPathComponent(rec.localFileName)
            try? fileManager.removeItem(at: fileUrl)
            saveManifest()
            DiagnosticLogger.log(.cache, "Removed offline file: \(rec.song.title)")
        }
    }

    public func clearAutoCache() {
        let unpinned = records.values.filter { !$0.isPinnedDownload }
        for item in unpinned {
            let fileUrl = audioFolderURL.appendingPathComponent(item.localFileName)
            try? fileManager.removeItem(at: fileUrl)
            records.removeValue(forKey: item.song.id)
        }
        saveManifest()
        DiagnosticLogger.log(.cache, "Cleared auto-cache (\(unpinned.count) tracks)")
    }

    public func clearAllDownloads() {
        let all = Array(records.values)
        for item in all {
            let fileUrl = audioFolderURL.appendingPathComponent(item.localFileName)
            try? fileManager.removeItem(at: fileUrl)
        }
        records.removeAll()
        saveManifest()
        DiagnosticLogger.log(.cache, "Cleared all cached & downloaded tracks (\(all.count) tracks)")
    }
}
