import Foundation

public struct Song: Identifiable, Codable, Hashable {
    public let id: String
    public let title: String
    public let artist: String
    public let artistId: String?
    public let album: String?
    public let albumId: String?
    public let duration: Double
    public let track: Int?
    public let discNumber: Int?
    public let year: Int?
    public let genre: String?
    public let coverArt: String?
    public var streamUrl: URL?
    public let suffix: String?
    public let bitRate: Int?
    public let bitDepth: Int?
    public let samplingRate: Int?
    public let channelCount: Int?
    public let playCount: Int?
    public var starred: Bool
    public let sizeBytes: Int64?
    public let contentType: String?
    public let musicBrainzId: String?
    public let createdAt: Date?
    public let youtubeVideoId: String?
    public let isVideo: Bool
    public let videoResolutionLabel: String?

    public var isYouTubeStream: Bool {
        youtubeVideoId != nil || id.hasPrefix("yt:")
    }

    public var formattedDuration: String {
        guard duration > 0 else { return "0:00" }
        let mins = Int(duration) / 60
        let secs = Int(duration) % 60
        return String(format: "%d:%02d", mins, secs)
    }

    public var isLosslessCodec: Bool {
        let lower = (suffix ?? "").lowercased()
        return ["flac", "alac", "wav", "aiff", "aif", "dsf", "dff", "wv", "ape", "pcm"].contains(lower)
    }

    public var formattedSampleRate: String? {
        guard let sr = samplingRate, sr > 0 else { return nil }
        let khz = Double(sr) / 1000.0
        if khz.truncatingRemainder(dividingBy: 1) == 0 {
            return String(format: "%.0f kHz", khz)
        }
        return String(format: "%.1f kHz", khz)
    }

    public var qualityBadge: String? {
        if isYouTubeStream {
            if let res = videoResolutionLabel, !res.isEmpty {
                if let suffix = suffix?.uppercased(), !suffix.isEmpty {
                    return "\(res) • \(suffix)"
                }
                return res
            }
            if let suffix = suffix?.uppercased(), !suffix.isEmpty {
                if let bitRate = bitRate, bitRate > 0 {
                    return "YT \(suffix) • \(bitRate)k"
                }
                return "YT \(suffix)"
            }
            return isVideo ? "4K YT" : "YT Hi-Res"
        }
        if let suffix = suffix?.uppercased(), !suffix.isEmpty {
            if let bd = bitDepth, bd > 0, let sr = formattedSampleRate {
                return "\(suffix) • \(bd)-bit/\(sr)"
            }
            if let sr = formattedSampleRate, isLosslessCodec {
                return "\(suffix) • \(sr)"
            }
            if let bitRate = bitRate, bitRate > 0 {
                return "\(suffix) • \(bitRate)k"
            }
            return suffix
        }
        return nil
    }

    public init(
        id: String,
        title: String,
        artist: String,
        artistId: String? = nil,
        album: String? = nil,
        albumId: String? = nil,
        duration: Double = 0,
        track: Int? = nil,
        discNumber: Int? = nil,
        year: Int? = nil,
        genre: String? = nil,
        coverArt: String? = nil,
        streamUrl: URL? = nil,
        suffix: String? = nil,
        bitRate: Int? = nil,
        bitDepth: Int? = nil,
        samplingRate: Int? = nil,
        channelCount: Int? = nil,
        playCount: Int? = nil,
        starred: Bool = false,
        sizeBytes: Int64? = nil,
        contentType: String? = nil,
        musicBrainzId: String? = nil,
        createdAt: Date? = nil,
        youtubeVideoId: String? = nil,
        isVideo: Bool = false,
        videoResolutionLabel: String? = nil
    ) {
        self.id = id
        self.title = title
        self.artist = artist
        self.artistId = artistId
        self.album = album
        self.albumId = albumId
        self.duration = duration
        self.track = track
        self.discNumber = discNumber
        self.year = year
        self.genre = genre
        self.coverArt = coverArt
        self.streamUrl = streamUrl
        self.suffix = suffix
        self.bitRate = bitRate
        self.bitDepth = bitDepth
        self.samplingRate = samplingRate
        self.channelCount = channelCount
        self.playCount = playCount
        self.starred = starred
        self.sizeBytes = sizeBytes
        self.contentType = contentType
        self.musicBrainzId = musicBrainzId
        self.createdAt = createdAt
        self.youtubeVideoId = youtubeVideoId
        self.isVideo = isVideo
        self.videoResolutionLabel = videoResolutionLabel
    }
}
