import Foundation
import CoreGraphics

public enum YouTubeStreamQuality: String, CaseIterable, Identifiable, Codable {
    case uhd4K = "4K"
    case hd1080p = "1080p"
    case hd720p = "720p"
    case audioOnly = "Audio"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .uhd4K: return "4K Ultra HD (2160p)"
        case .hd1080p: return "1080p Full HD"
        case .hd720p: return "720p HD"
        case .audioOnly: return "Hi-Res Audio Only"
        }
    }

    public var shortLabel: String {
        switch self {
        case .uhd4K: return "4K 2160p"
        case .hd1080p: return "1080p"
        case .hd720p: return "720p"
        case .audioOnly: return "Hi-Res Audio"
        }
    }

    public var maxHeight: Int? {
        switch self {
        case .uhd4K: return 2160
        case .hd1080p: return 1080
        case .hd720p: return 720
        case .audioOnly: return nil
        }
    }

    public var maxResolution: CGSize {
        switch self {
        case .uhd4K: return CGSize(width: 3840, height: 2160)
        case .hd1080p: return CGSize(width: 1920, height: 1080)
        case .hd720p: return CGSize(width: 1280, height: 720)
        case .audioOnly: return CGSize(width: 1, height: 1)
        }
    }
}

public struct YouTubeVideoQualityOption: Identifiable, Hashable {
    public let id: String
    public let height: Int?
    public let label: String

    public static let auto = YouTubeVideoQualityOption(id: "auto", height: nil, label: "Auto (Best)")

    public static func fromHeight(_ height: Int) -> YouTubeVideoQualityOption {
        let label: String
        switch height {
        case 2160...: label = "4K (2160p)"
        case 1440..<2160: label = "2K (1440p)"
        case 1080..<1440: label = "1080p HD"
        case 720..<1080: label = "720p HD"
        case 480..<720: label = "480p"
        case 360..<480: label = "360p"
        default: label = "\(height)p"
        }
        return YouTubeVideoQualityOption(id: "h-\(height)", height: height, label: label)
    }

    public var maxResolution: CGSize {
        guard let h = height else { return CGSize(width: 3840, height: 2160) }
        let w = Int((Double(h) * 16.0 / 9.0).rounded())
        return CGSize(width: w, height: h)
    }
}

public struct YouTubeMediaItem: Identifiable, Hashable {
    public let id: String
    public let videoId: String
    public let title: String
    public let author: String
    public let durationSeconds: Double
    public let thumbnailURL: String
    public let viewCountText: String?
    public let isLive: Bool

    public init(
        videoId: String,
        title: String,
        author: String,
        durationSeconds: Double,
        thumbnailURL: String,
        viewCountText: String? = nil,
        isLive: Bool = false
    ) {
        self.id = "yt:\(videoId)"
        self.videoId = videoId
        self.title = title
        self.author = author
        self.durationSeconds = durationSeconds
        self.thumbnailURL = thumbnailURL
        self.viewCountText = viewCountText
        self.isLive = isLive
    }

    public var formattedDuration: String {
        if isLive { return "LIVE" }
        guard durationSeconds > 0 else { return "--:--" }
        let total = Int(durationSeconds)
        let hrs = total / 3600
        let mins = (total % 3600) / 60
        let secs = total % 60
        if hrs > 0 {
            return String(format: "%d:%02d:%02d", hrs, mins, secs)
        }
        return String(format: "%d:%02d", mins, secs)
    }
}

public struct YouTubeComment: Identifiable, Hashable {
    public let id: String
    public let author: String
    public let text: String
    public let likeCount: String?
    public let publishedText: String?

    public init(id: String, author: String, text: String, likeCount: String? = nil, publishedText: String? = nil) {
        self.id = id
        self.author = author
        self.text = text
        self.likeCount = likeCount
        self.publishedText = publishedText
    }
}

public struct YouTubeEngagement {
    public let likeCountText: String?
    public let comments: [YouTubeComment]
}

public struct YouTubeResolvedStream {
    public let videoId: String
    public let title: String
    public let author: String
    public let durationSeconds: Double
    public let thumbnailURL: String
    public let streamURL: URL
    public let hlsURL: URL?
    public let audioOnlyURL: URL?
    public let isVideo: Bool
    public let resolutionLabel: String
    public let audioCodec: String
    public let audioBitrateKbps: Int
    public let audioSampleRateHz: Int
    public let maxAvailableHeight: Int
    public let availableHeights: [Int]
    public let hasCaptions: Bool
}

public enum OpenTubeXError: LocalizedError {
    case invalidURL
    case playabilityError(String)
    case noPlayableStream
    case networkError(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "Invalid YouTube video ID or URL."
        case .playabilityError(let reason):
            return reason
        case .noPlayableStream:
            return "No playable 4K or Hi-Res stream found for this video."
        case .networkError(let msg):
            return msg
        }
    }
}

@MainActor
public final class OpenTubeXYouTubeService: ObservableObject {
    public static let shared = OpenTubeXYouTubeService()

    @Published public var preferredQuality: YouTubeStreamQuality {
        didSet {
            UserDefaults.standard.set(preferredQuality.rawValue, forKey: "openTubeXDefaultQuality")
        }
    }

    @Published public var backgroundPlaybackEnabled: Bool {
        didSet {
            UserDefaults.standard.set(backgroundPlaybackEnabled, forKey: "openTubeXBackgroundPlayback")
        }
    }

    @Published public var isSearching: Bool = false
    @Published public var isResolving: Bool = false
    @Published public var lastError: String? = nil

    private var cachedVisitorData: String?
    private let session: URLSession

    private init() {
        let savedQuality = UserDefaults.standard.string(forKey: "openTubeXDefaultQuality")
        self.preferredQuality = YouTubeStreamQuality(rawValue: savedQuality ?? "") ?? .uhd4K
        if UserDefaults.standard.object(forKey: "openTubeXBackgroundPlayback") == nil {
            self.backgroundPlaybackEnabled = true
        } else {
            self.backgroundPlaybackEnabled = UserDefaults.standard.bool(forKey: "openTubeXBackgroundPlayback")
        }

        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 18
        cfg.timeoutIntervalForResource = 30
        self.session = URLSession(configuration: cfg)
    }

    // MARK: - URL / Video ID Parsing

    public func extractVideoId(from input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil {
            return trimmed
        }
        guard let url = URL(string: trimmed),
              let host = url.host?.lowercased() else {
            return nil
        }
        if host.contains("youtu.be") {
            let candidate = url.pathComponents.dropFirst().first ?? ""
            if candidate.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil {
                return candidate
            }
        }
        if host.contains("youtube.com") || host.contains("youtube-nocookie.com") {
            if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
               let v = comps.queryItems?.first(where: { $0.name == "v" })?.value,
               v.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil {
                return v
            }
            let parts = url.pathComponents
            for marker in ["shorts", "live", "embed", "v"] {
                if let idx = parts.firstIndex(of: marker), parts.indices.contains(idx + 1) {
                    let candidate = parts[idx + 1]
                    if candidate.range(of: "^[A-Za-z0-9_-]{11}$", options: .regularExpression) != nil {
                        return candidate
                    }
                }
            }
        }
        return nil
    }

    // MARK: - Innertube Search (No Login Required)

    public func search(query: String) async throws -> [YouTubeMediaItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        isSearching = true
        lastError = nil
        defer { isSearching = false }

        if let directId = extractVideoId(from: trimmed) {
            let resolved = try await resolveStream(videoId: directId, quality: preferredQuality)
            return [
                YouTubeMediaItem(
                    videoId: resolved.videoId,
                    title: resolved.title,
                    author: resolved.author,
                    durationSeconds: resolved.durationSeconds,
                    thumbnailURL: resolved.thumbnailURL,
                    viewCountText: resolved.resolutionLabel,
                    isLive: false
                )
            ]
        }

        guard let url = URL(string: "https://www.youtube.com/youtubei/v1/search?prettyPrint=false") else {
            throw OpenTubeXError.invalidURL
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(
            "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15",
            forHTTPHeaderField: "User-Agent"
        )
        request.setValue("https://www.youtube.com", forHTTPHeaderField: "Origin")
        request.setValue("https://www.youtube.com/", forHTTPHeaderField: "Referer")

        let body: [String: Any] = [
            "context": [
                "client": [
                    "clientName": "WEB",
                    "clientVersion": "2.20260623.01.00",
                    "hl": "en",
                    "gl": "US"
                ]
            ],
            "query": trimmed
        ]
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw OpenTubeXError.networkError("YouTube search request failed.")
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return []
        }

        var items: [YouTubeMediaItem] = []
        var seenIds = Set<String>()
        collectVideoRenderers(from: json, into: &items, seenIds: &seenIds)
        return items
    }

    private func collectVideoRenderers(from node: Any, into items: inout [YouTubeMediaItem], seenIds: inout Set<String>) {
        if let dict = node as? [String: Any] {
            if let vr = dict["videoRenderer"] as? [String: Any],
               let item = parseVideoRenderer(vr),
               !seenIds.contains(item.videoId) {
                seenIds.insert(item.videoId)
                items.append(item)
                return
            }
            for value in dict.values {
                collectVideoRenderers(from: value, into: &items, seenIds: &seenIds)
            }
        } else if let array = node as? [Any] {
            for element in array {
                collectVideoRenderers(from: element, into: &items, seenIds: &seenIds)
            }
        }
    }

    private func parseVideoRenderer(_ vr: [String: Any]) -> YouTubeMediaItem? {
        guard let videoId = vr["videoId"] as? String, !videoId.isEmpty else { return nil }
        let title = extractText(from: vr["title"]) ?? "Untitled Video"
        let author = extractText(from: vr["ownerText"])
            ?? extractText(from: vr["longBylineText"])
            ?? extractText(from: vr["shortBylineText"])
            ?? "YouTube"
        let lengthText = extractText(from: vr["lengthText"]) ?? ""
        let durationSeconds = parseDurationString(lengthText)
        let viewCountText = extractText(from: vr["shortViewCountText"]) ?? extractText(from: vr["viewCountText"])

        let thumbs = (vr["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]]
        let rawThumb = thumbs?.last?["url"] as? String
        let thumbnailURL = rawThumb ?? "https://i.ytimg.com/vi/\(videoId)/hqdefault.jpg"

        let badges = vr["badges"] as? [[String: Any]] ?? []
        let isLive = lengthText.isEmpty && badges.contains { badge in
            let label = ((badge["metadataBadgeRenderer"] as? [String: Any])?["style"] as? String) ?? ""
            return label.contains("LIVE")
        }

        return YouTubeMediaItem(
            videoId: videoId,
            title: title,
            author: author,
            durationSeconds: durationSeconds,
            thumbnailURL: thumbnailURL,
            viewCountText: viewCountText,
            isLive: isLive
        )
    }

    private func extractText(from obj: Any?) -> String? {
        guard let dict = obj as? [String: Any] else { return nil }
        if let simple = dict["simpleText"] as? String {
            return simple
        }
        if let runs = dict["runs"] as? [[String: Any]] {
            let joined = runs.compactMap { $0["text"] as? String }.joined()
            return joined.isEmpty ? nil : joined
        }
        return nil
    }

    private func parseDurationString(_ text: String) -> Double {
        let parts = text.split(separator: ":").compactMap { Double($0) }
        guard !parts.isEmpty else { return 0 }
        if parts.count == 3 {
            return parts[0] * 3600 + parts[1] * 60 + parts[2]
        } else if parts.count == 2 {
            return parts[0] * 60 + parts[1]
        }
        return parts[0]
    }

    // MARK: - OpenTubeX Stream Resolution (VISIONOS -> iOS Innertube, No Login)

    public func resolveStream(videoId: String, quality: YouTubeStreamQuality? = nil) async throws -> YouTubeResolvedStream {
        let targetQuality = quality ?? preferredQuality
        isResolving = true
        lastError = nil
        defer { isResolving = false }

        let visitor = await fetchVisitorDataIfNeeded()

        if let visionResponse = try? await requestPlayer(videoId: videoId, client: .visionOS, visitorData: visitor),
           let resolved = extractResolvedStream(from: visionResponse, videoId: videoId, quality: targetQuality) {
            return resolved
        }

        let iosResponse = try await requestPlayer(videoId: videoId, client: .ios, visitorData: visitor)
        if let resolved = extractResolvedStream(from: iosResponse, videoId: videoId, quality: targetQuality) {
            return resolved
        }

        if let playability = iosResponse["playabilityStatus"] as? [String: Any],
           let reason = playability["reason"] as? String, !reason.isEmpty {
            throw OpenTubeXError.playabilityError(reason)
        }
        throw OpenTubeXError.noPlayableStream
    }

    public func makeSong(from item: YouTubeMediaItem, resolved: YouTubeResolvedStream, forceAudioOnly: Bool = false) -> Song {
        let isVideo = !forceAudioOnly && resolved.isVideo
        // Always prefer HLS manifest when available because it never fails with HTTP 403
        // on YouTube Music tracks and supports seamless Video <-> Audio-Only track switching.
        let effectiveURL = resolved.hlsURL ?? (forceAudioOnly ? (resolved.audioOnlyURL ?? resolved.streamURL) : resolved.streamURL)
        return Song(
            id: "yt:\(resolved.videoId)",
            title: resolved.title.isEmpty ? item.title : resolved.title,
            artist: resolved.author.isEmpty ? item.author : resolved.author,
            album: "YouTube Music",
            duration: resolved.durationSeconds > 0 ? resolved.durationSeconds : item.durationSeconds,
            coverArt: resolved.thumbnailURL.isEmpty ? item.thumbnailURL : resolved.thumbnailURL,
            streamUrl: effectiveURL,
            suffix: resolved.audioCodec,
            bitRate: resolved.audioBitrateKbps > 0 ? resolved.audioBitrateKbps : nil,
            bitDepth: 24,
            samplingRate: resolved.audioSampleRateHz > 0 ? resolved.audioSampleRateHz : 48000,
            channelCount: 2,
            contentType: resolved.hlsURL != nil ? "application/x-mpegURL" : "audio/mp4",
            source: .youtube,
            youtubeVideoId: resolved.videoId,
            isVideo: isVideo,
            videoResolutionLabel: forceAudioOnly ? "Audio Only" : resolved.resolutionLabel
        )
    }

    // MARK: - Likes & Comments (Innertube /next)

    public func fetchVideoEngagement(videoId: String) async -> YouTubeEngagement {
        guard let url = URL(string: "https://www.youtube.com/youtubei/v1/next?prettyPrint=false") else {
            return YouTubeEngagement(likeCountText: nil, comments: [])
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(InnertubeClient.visionOS.userAgent, forHTTPHeaderField: "User-Agent")

        let body: [String: Any] = [
            "context": [
                "client": [
                    "clientName": "WEB",
                    "clientVersion": "2.20260623.01.00",
                    "hl": "en",
                    "gl": "US"
                ]
            ],
            "videoId": videoId
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)

        guard let (data, response) = try? await session.data(for: request),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return YouTubeEngagement(likeCountText: nil, comments: [])
        }

        var likeText: String? = nil
        var comments: [YouTubeComment] = []
        extractEngagement(from: json, likeText: &likeText, comments: &comments)
        return YouTubeEngagement(likeCountText: likeText, comments: comments)
    }

    private func extractEngagement(from node: Any, likeText: inout String?, comments: inout [YouTubeComment]) {
        if let dict = node as? [String: Any] {
            if likeText == nil,
               let likeModel = dict["likeButtonViewModel"] as? [String: Any],
               let toggleModel = likeModel["toggleButtonViewModel"] as? [String: Any],
               let inner = toggleModel["toggleButtonViewModel"] as? [String: Any],
               let defaultModel = inner["defaultButtonViewModel"] as? [String: Any],
               let buttonModel = defaultModel["buttonViewModel"] as? [String: Any],
               let title = buttonModel["title"] as? String, !title.isEmpty {
                likeText = title
            }
            if likeText == nil,
               let segmented = dict["segmentedLikeDislikeButtonRenderer"] as? [String: Any],
               let likeBtn = segmented["likeButton"] as? [String: Any],
               let toggle = likeBtn["toggleButtonRenderer"] as? [String: Any],
               let title = extractText(from: toggle["defaultText"]) {
                likeText = title
            }
            if let commentRenderer = dict["commentRenderer"] as? [String: Any],
               let content = extractText(from: commentRenderer["contentText"]), !content.isEmpty {
                let author = extractText(from: commentRenderer["authorText"]) ?? "YouTube User"
                let likes = extractText(from: commentRenderer["voteCount"])
                let published = extractText(from: commentRenderer["publishedTimeText"])
                let cid = (commentRenderer["commentId"] as? String) ?? UUID().uuidString
                if !comments.contains(where: { $0.id == cid }) {
                    comments.append(YouTubeComment(id: cid, author: author, text: content, likeCount: likes, publishedText: published))
                }
            }
            for value in dict.values {
                extractEngagement(from: value, likeText: &likeText, comments: &comments)
            }
        } else if let array = node as? [Any] {
            for element in array {
                extractEngagement(from: element, likeText: &likeText, comments: &comments)
            }
        }
    }

    // MARK: - Innertube Internals

    private enum InnertubeClient {
        case visionOS
        case ios

        var clientPayload: [String: Any] {
            switch self {
            case .visionOS:
                return [
                    "clientName": "VISIONOS",
                    "clientVersion": "1.02",
                    "deviceMake": "Apple",
                    "deviceModel": "RealityDevice17,1",
                    "platform": "MOBILE",
                    "osName": "visionOS",
                    "osVersion": "26.5.23O471",
                    "hl": "en",
                    "gl": "US"
                ]
            case .ios:
                return [
                    "clientName": "IOS",
                    "clientVersion": "20.11.6",
                    "deviceMake": "Apple",
                    "deviceModel": "iPhone10,4",
                    "platform": "MOBILE",
                    "osName": "iOS",
                    "osVersion": "16.7.7.20H330",
                    "hl": "en",
                    "gl": "US"
                ]
            }
        }

        var userAgent: String {
            switch self {
            case .visionOS:
                return "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15"
            case .ios:
                return "com.google.ios.youtube/20.11.6 (iPhone10,4; U; CPU iOS 16_7_7 like Mac OS X)"
            }
        }
    }

    private func fetchVisitorDataIfNeeded() async -> String? {
        if let cachedVisitorData { return cachedVisitorData }
        guard let url = URL(string: "https://www.youtube.com/youtubei/v1/visitor_id?prettyPrint=false") else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(InnertubeClient.visionOS.userAgent, forHTTPHeaderField: "User-Agent")
        let body: [String: Any] = ["context": ["client": InnertubeClient.visionOS.clientPayload]]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        guard let (data, _) = try? await session.data(for: req),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let responseContext = json["responseContext"] as? [String: Any],
              let visitorData = responseContext["visitorData"] as? String,
              !visitorData.isEmpty else {
            return nil
        }
        self.cachedVisitorData = visitorData
        return visitorData
    }

    private func requestPlayer(videoId: String, client: InnertubeClient, visitorData: String?) async throws -> [String: Any] {
        guard let url = URL(string: "https://www.youtube.com/youtubei/v1/player?prettyPrint=false&alt=json") else {
            throw OpenTubeXError.invalidURL
        }
        var clientDict = client.clientPayload
        if let visitorData {
            clientDict["visitorData"] = visitorData
        }

        let body: [String: Any] = [
            "context": ["client": clientDict],
            "videoId": videoId,
            "racyCheckOk": true,
            "contentCheckOk": true
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(client.userAgent, forHTTPHeaderField: "User-Agent")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw OpenTubeXError.networkError("Innertube player request failed.")
        }
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw OpenTubeXError.networkError("Invalid Innertube player JSON.")
        }
        return json
    }

    private func extractResolvedStream(from json: [String: Any], videoId: String, quality: YouTubeStreamQuality) -> YouTubeResolvedStream? {
        let playability = json["playabilityStatus"] as? [String: Any]
        let status = playability?["status"] as? String ?? ""
        guard status == "OK" else { return nil }

        let details = json["videoDetails"] as? [String: Any]
        let title = details?["title"] as? String ?? "YouTube Video"
        let author = details?["author"] as? String ?? "YouTube"
        let durationSeconds = Double(details?["lengthSeconds"] as? String ?? "0") ?? 0
        let thumbs = (details?["thumbnail"] as? [String: Any])?["thumbnails"] as? [[String: Any]]
        let thumbnailURL = (thumbs?.last?["url"] as? String) ?? "https://i.ytimg.com/vi/\(videoId)/maxresdefault.jpg"

        let captionsRoot = (json["captions"] as? [String: Any])?["playerCaptionsTracklistRenderer"] as? [String: Any]
        let captionTracks = captionsRoot?["captionTracks"] as? [[String: Any]] ?? []
        let hasCaptions = !captionTracks.isEmpty

        guard let streamingData = json["streamingData"] as? [String: Any] else { return nil }
        let hlsURL = (streamingData["hlsManifestUrl"] as? String).flatMap(URL.init(string:))

        let adaptiveFormats = streamingData["adaptiveFormats"] as? [[String: Any]] ?? []
        let muxedFormats = streamingData["formats"] as? [[String: Any]] ?? []

        let audioFormats = adaptiveFormats.filter { fmt in
            let mime = (fmt["mimeType"] as? String ?? "").lowercased()
            return mime.hasPrefix("audio/mp4") && (fmt["url"] as? String) != nil
        }
        let bestAudio = audioFormats.max {
            ($0["bitrate"] as? Int ?? 0) < ($1["bitrate"] as? Int ?? 0)
        }
        let audioOnlyURL = (bestAudio?["url"] as? String).flatMap(URL.init(string:))
        let audioBitrateKbps = max(128, ((bestAudio?["bitrate"] as? Int) ?? 128_000) / 1000)
        let audioSampleRateHz = Int(bestAudio?["audioSampleRate"] as? String ?? "48000") ?? 48000
        let audioCodec = "AAC"

        let rawHeights = adaptiveFormats.compactMap { $0["height"] as? Int }.filter { $0 >= 144 }
        let uniqueHeights = Array(Set(rawHeights)).sorted(by: >)
        let maxHeight = uniqueHeights.first ?? 1080
        let availableHeights = uniqueHeights.isEmpty ? [2160, 1440, 1080, 720, 480, 360] : uniqueHeights

        let muxedURL = (muxedFormats.last?["url"] as? String).flatMap(URL.init(string:))

        // Prefer HLS manifest even for audio-only (video tracks are disabled in AVPlayerItem)
        // to avoid HTTP 403 PO-token rejections on direct adaptive audio URLs.
        let chosenURL = hlsURL ?? muxedURL ?? audioOnlyURL
        guard let finalURL = chosenURL else { return nil }

        let isAudioOnly = (quality == .audioOnly)
        let resolutionLabel: String
        if isAudioOnly {
            resolutionLabel = "Audio Only"
        } else if hlsURL != nil {
            switch quality {
            case .uhd4K:
                resolutionLabel = maxHeight >= 2160 ? "4K 2160p" : (maxHeight >= 1440 ? "1440p" : "1080p HD")
            case .hd1080p:
                resolutionLabel = "1080p HD"
            case .hd720p:
                resolutionLabel = "720p HD"
            case .audioOnly:
                resolutionLabel = "Audio Only"
            }
        } else {
            resolutionLabel = "720p MP4"
        }

        return YouTubeResolvedStream(
            videoId: videoId,
            title: title,
            author: author,
            durationSeconds: durationSeconds,
            thumbnailURL: thumbnailURL,
            streamURL: finalURL,
            hlsURL: hlsURL,
            audioOnlyURL: audioOnlyURL,
            isVideo: !isAudioOnly && (hlsURL != nil || muxedURL != nil),
            resolutionLabel: resolutionLabel,
            audioCodec: audioCodec,
            audioBitrateKbps: audioBitrateKbps,
            audioSampleRateHz: audioSampleRateHz,
            maxAvailableHeight: maxHeight,
            availableHeights: availableHeights,
            hasCaptions: hasCaptions
        )
    }
}
