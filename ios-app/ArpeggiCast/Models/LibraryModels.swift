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

public enum AutoPlaylistStrategy: String, CaseIterable, Identifiable, Codable {
    case genreBlend = "Genre Blend"
    case discovery = "Discovery Mix"
    case deepCuts = "Deep Cuts"
    case favoritesMix = "Favorites Mix"
    case decadeMix = "Time Machine"
    case songRadio = "Instant Radio"

    public var id: String { rawValue }

    public var subtitle: String {
        switch self {
        case .genreBlend: return "Balanced mix across your selected music types"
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
