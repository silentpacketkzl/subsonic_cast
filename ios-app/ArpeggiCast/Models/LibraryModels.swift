import Foundation

public struct Artist: Identifiable, Codable, Hashable {
    public let id: String
    public let name: String
    public let albumCount: Int?
    public let coverArt: String?
    public var starred: Bool

    public init(
        id: String,
        name: String,
        albumCount: Int? = nil,
        coverArt: String? = nil,
        starred: Bool = false
    ) {
        self.id = id
        self.name = name
        self.albumCount = albumCount
        self.coverArt = coverArt
        self.starred = starred
    }
}

public struct Genre: Identifiable, Codable, Hashable {
    public var id: String { name }
    public let name: String
    public let songCount: Int
    public let albumCount: Int

    public init(name: String, songCount: Int = 0, albumCount: Int = 0) {
        self.name = name
        self.songCount = songCount
        self.albumCount = albumCount
    }
}

public struct Playlist: Identifiable, Codable, Hashable {
    public let id: String
    public let name: String
    public let comment: String?
    public let songCount: Int
    public let duration: Double
    public let coverArt: String?
    public let owner: String?
    public let isPublic: Bool?

    public var formattedDuration: String {
        let mins = Int(duration) / 60
        if mins >= 60 {
            return "\(mins / 60) hr \(mins % 60) min"
        }
        return "\(mins) min"
    }

    public init(
        id: String,
        name: String,
        comment: String? = nil,
        songCount: Int = 0,
        duration: Double = 0,
        coverArt: String? = nil,
        owner: String? = nil,
        isPublic: Bool? = nil
    ) {
        self.id = id
        self.name = name
        self.comment = comment
        self.songCount = songCount
        self.duration = duration
        self.coverArt = coverArt
        self.owner = owner
        self.isPublic = isPublic
    }
}

public struct LyricLine: Identifiable, Hashable {
    public let id: Int
    public let startTime: Double
    public let endTime: Double?
    public let text: String

    public init(id: Int, startTime: Double, endTime: Double? = nil, text: String) {
        self.id = id
        self.startTime = startTime
        self.endTime = endTime
        self.text = text
    }
}

public struct SongLyrics: Hashable {
    public let isSynced: Bool
    public let lines: [LyricLine]
    public let plainText: String
    public let lang: String?
    public let source: String

    public var isEmpty: Bool {
        return lines.isEmpty && plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public init(
        isSynced: Bool,
        lines: [LyricLine],
        plainText: String,
        lang: String? = nil,
        source: String = "plain"
    ) {
        self.isSynced = isSynced
        self.lines = lines
        self.plainText = plainText
        self.lang = lang
        self.source = source
    }
}

public struct JukeboxState: Equatable {
    public var currentIndex: Int
    public var playing: Bool
    public var gain: Double
    public var position: Double
    public var entries: [Song]?

    public init(
        currentIndex: Int = -1,
        playing: Bool = false,
        gain: Double = 0.8,
        position: Double = 0,
        entries: [Song]? = nil
    ) {
        self.currentIndex = currentIndex
        self.playing = playing
        self.gain = gain
        self.position = position
        self.entries = entries
    }
}

public enum RepeatMode: String, CaseIterable {
    case off
    case all
    case one

    public var systemImage: String {
        switch self {
        case .off: return "repeat"
        case .all: return "repeat"
        case .one: return "repeat.1"
        }
    }
}

public enum SongSortOption: String, CaseIterable, Identifiable {
    case titleAZ = "Title"
    case artistAZ = "Artist"
    case addedNewest = "Date Added"
    case releaseNewest = "Release Year"
    case albumAZ = "Album"

    public var id: String { rawValue }

    public var defaultAscending: Bool {
        switch self {
        case .titleAZ, .artistAZ, .albumAZ: return true
        case .addedNewest, .releaseNewest: return false
        }
    }
}

public enum AutoPlaylistStrategy: String, CaseIterable, Identifiable, Codable {
    case genreBlend = "Genre Blend"
    case musicBrainzMix = "MusicBrainz Mix"
    case discovery = "Discovery Mix"
    case deepCuts = "Deep Cuts"
    case favoritesMix = "Favorites Mix"
    case decadeMix = "Time Machine"
    case songRadio = "Instant Radio"

    public var id: String { rawValue }

    public var subtitle: String {
        switch self {
        case .genreBlend: return "Balanced mix across your selected music types"
        case .musicBrainzMix: return "Curated using MusicBrainz tags, styles, and recording relations"
        case .discovery: return "Fresh random picks & underplayed tracks"
        case .deepCuts: return "Hidden gems & lower play-count tracks"
        case .favoritesMix: return "Your starred tracks blended with matching styles"
        case .decadeMix: return "Music filtered by era and year range"
        case .songRadio: return "Similar songs & artists inspired by a track"
        }
    }

    public var iconName: String {
        switch self {
        case .genreBlend: return "guitars.fill"
        case .musicBrainzMix: return "brain.head.profile"
        case .discovery: return "sparkles"
        case .deepCuts: return "opticaldisc.fill"
        case .favoritesMix: return "heart.circle.fill"
        case .decadeMix: return "clock.arrow.circlepath"
        case .songRadio: return "dot.radiowaves.left.and.right"
        }
    }
}

public struct SmartMixPreset: Identifiable, Hashable {
    public let id: String
    public let title: String
    public let subtitle: String
    public let strategy: AutoPlaylistStrategy
    public let genres: [String]
    public let fromYear: Int?
    public let toYear: Int?
    public let iconName: String
    public let accentHex: [String]

    public init(
        id: String = UUID().uuidString,
        title: String,
        subtitle: String,
        strategy: AutoPlaylistStrategy,
        genres: [String] = [],
        fromYear: Int? = nil,
        toYear: Int? = nil,
        iconName: String? = nil,
        accentHex: [String] = ["#FA2D48", "#8E2DE2"]
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.strategy = strategy
        self.genres = genres
        self.fromYear = fromYear
        self.toYear = toYear
        self.iconName = iconName ?? strategy.iconName
        self.accentHex = accentHex
    }
}

public enum AudioQualityPreset: String, CaseIterable, Identifiable, Codable {
    case original = "original"
    case mp3_320 = "mp3_320"
    case mp3_256 = "mp3_256"
    case mp3_192 = "mp3_192"
    case mp3_128 = "mp3_128"
    case aac_256 = "aac_256"
    case opus_128 = "opus_128"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .original: return "Original (Lossless / Native)"
        case .mp3_320: return "High (MP3 320 kbps)"
        case .mp3_256: return "Standard+ (MP3 256 kbps)"
        case .mp3_192: return "Balanced (MP3 192 kbps)"
        case .mp3_128: return "Data Saver (MP3 128 kbps)"
        case .aac_256: return "AAC 256 kbps"
        case .opus_128: return "Opus 128 kbps"
        }
    }

    public var shortLabel: String {
        switch self {
        case .original: return "Original"
        case .mp3_320: return "MP3 320k"
        case .mp3_256: return "MP3 256k"
        case .mp3_192: return "MP3 192k"
        case .mp3_128: return "MP3 128k"
        case .aac_256: return "AAC 256k"
        case .opus_128: return "Opus 128k"
        }
    }

    public var subsonicFormat: String? {
        switch self {
        case .original: return nil
        case .mp3_320, .mp3_256, .mp3_192, .mp3_128: return "mp3"
        case .aac_256: return "aac"
        case .opus_128: return "opus"
        }
    }

    public var maxBitRate: Int? {
        switch self {
        case .original: return nil
        case .mp3_320: return 320
        case .mp3_256, .aac_256: return 256
        case .mp3_192: return 192
        case .mp3_128, .opus_128: return 128
        }
    }
}

public enum NetworkConnectionType: String, Equatable {
    case wifi = "Wi-Fi"
    case cellular = "Cellular"
    case other = "Network"
}

public struct CachedTrackRecord: Identifiable, Codable, Hashable {
    public var id: String { song.id }
    public var song: Song
    public let localFileName: String
    public let fileSizeBytes: Int64
    public var isPinnedDownload: Bool
    public var lastAccessedAt: Date
    public let cachedAt: Date
    public let qualityLabel: String

    public var formattedSize: String {
        let mb = Double(fileSizeBytes) / (1024.0 * 1024.0)
        return String(format: "%.1f MB", mb)
    }
}

public struct MusicBrainzInfo: Hashable {
    public let recordingMBID: String?
    public let artistMBID: String?
    public let releaseMBID: String?
    public let artistCountry: String?
    public let artistType: String?
    public let lifeSpan: String?
    public let disambiguation: String?
    public let tags: [String]
    public let releaseDate: String?
    public let releaseTitle: String?
    public let releaseCountry: String?
    public let label: String?
    public let isrc: String?

    public var isEmpty: Bool {
        return recordingMBID == nil && artistMBID == nil && tags.isEmpty && artistCountry == nil && label == nil && isrc == nil
    }
}

public struct FanartArtistAssets: Hashable {
    public let artistMBID: String
    public let artistThumbUrl: String?
    public let artistBackgroundUrl: String?
    public let hdMusicLogoUrl: String?
}

public struct LiveStreamAudioSpecs: Equatable {
    public var codec: String?
    public var bitDepth: Int?
    public var sampleRateHz: Int?
    public var channels: Int?
    public var bitRateKbps: Int?
}

public enum SignalQualityTier: String {
    case lossless = "Lossless"
    case high = "High Quality"
    case enhanced = "Processed / Transcoded"
}

public struct SignalPathNode: Identifiable, Hashable {
    public let id: String
    public let stage: String
    public let title: String
    public let detail: String
    public let iconName: String
    public let tier: SignalQualityTier
}

public enum LibrarySearchScope: String, CaseIterable, Identifiable {
    case all = "All"
    case artist = "Artists"
    case album = "Albums"
    case song = "Songs"

    public var id: String { rawValue }
}

public enum DiagnosticCategory: String, CaseIterable, Identifiable {
    case info = "INFO"
    case network = "NET"
    case jukebox = "JUKEBOX"
    case cache = "CACHE"
    case lyrics = "LYRICS"
    case scrobble = "SCROBBLE"
    case error = "ERROR"

    public var id: String { rawValue }
}

public struct DiagnosticLogEntry: Identifiable, Hashable {
    public let id: UUID
    public let timestamp: Date
    public let category: DiagnosticCategory
    public let message: String

    public init(id: UUID = UUID(), timestamp: Date = Date(), category: DiagnosticCategory, message: String) {
        self.id = id
        self.timestamp = timestamp
        self.category = category
        self.message = message
    }
}
