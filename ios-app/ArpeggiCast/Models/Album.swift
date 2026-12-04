import Foundation

public struct Album: Identifiable, Codable, Hashable {
    public let id: String
    public let title: String
    public let artist: String
    public let artistId: String?
    public let coverArt: String?
    public let songCount: Int?
    public let duration: Double?
    public let year: Int?
    public let genre: String?
    public var starred: Bool
    public let playCount: Int?

    public var formattedDuration: String {
        guard let duration = duration, duration > 0 else { return "" }
        let totalMins = Int(duration) / 60
        if totalMins >= 60 {
            let hrs = totalMins / 60
            let mins = totalMins % 60
            return "\(hrs) hr \(mins) min"
        }
        return "\(totalMins) min"
    }

    public init(
        id: String,
        title: String,
        artist: String,
        artistId: String? = nil,
        coverArt: String? = nil,
        songCount: Int? = nil,
        duration: Double? = nil,
        year: Int? = nil,
        genre: String? = nil,
        starred: Bool = false,
        playCount: Int? = nil
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.artistId = artistId
        self.coverArt = coverArt
        self.songCount = songCount
        self.duration = duration
        self.year = year
        self.genre = genre
        self.starred = starred
        self.playCount = playCount
    }
}
