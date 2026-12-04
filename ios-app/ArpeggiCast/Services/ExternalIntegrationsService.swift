import Foundation
import CommonCrypto
import Combine

@MainActor
public final class ExternalIntegrationsService: ObservableObject {
    public static let shared = ExternalIntegrationsService()

    // LRCLIB
    @Published public var lrclibEnabled: Bool {
        didSet { UserDefaults.standard.set(lrclibEnabled, forKey: "ext_lrclib_enabled") }
    }

    // MusicBrainz
    @Published public var musicBrainzEnabled: Bool {
        didSet { UserDefaults.standard.set(musicBrainzEnabled, forKey: "ext_mb_enabled") }
    }

    // ListenBrainz
    @Published public var listenBrainzEnabled: Bool {
        didSet { UserDefaults.standard.set(listenBrainzEnabled, forKey: "ext_lb_enabled") }
    }
    @Published public var listenBrainzToken: String {
        didSet { UserDefaults.standard.set(listenBrainzToken, forKey: "ext_lb_token") }
    }

    // Last.fm
    @Published public var lastFmEnabled: Bool {
        didSet { UserDefaults.standard.set(lastFmEnabled, forKey: "ext_lfm_enabled") }
    }
    @Published public var lastFmApiKey: String {
        didSet { UserDefaults.standard.set(lastFmApiKey, forKey: "ext_lfm_api_key") }
    }
    @Published public var lastFmApiSecret: String {
        didSet { UserDefaults.standard.set(lastFmApiSecret, forKey: "ext_lfm_api_secret") }
    }
    @Published public var lastFmUsername: String {
        didSet { UserDefaults.standard.set(lastFmUsername, forKey: "ext_lfm_username") }
    }
    @Published public var lastFmSessionKey: String {
        didSet { UserDefaults.standard.set(lastFmSessionKey, forKey: "ext_lfm_sk") }
    }

    private let session: URLSession
    private let userAgent = "SubMusic-iOS/1.0 (https://github.com/silentpacketkzl/subsonic_cast)"
    private var mbCache: [String: MusicBrainzInfo] = [:]
    private var lastMBRequestAt: Date = .distantPast

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 12
        self.session = URLSession(configuration: config)

        let defaults = UserDefaults.standard
        self.lrclibEnabled = defaults.object(forKey: "ext_lrclib_enabled") == nil ? true : defaults.bool(forKey: "ext_lrclib_enabled")
        self.musicBrainzEnabled = defaults.object(forKey: "ext_mb_enabled") == nil ? true : defaults.bool(forKey: "ext_mb_enabled")
        self.listenBrainzEnabled = defaults.bool(forKey: "ext_lb_enabled")
        self.listenBrainzToken = defaults.string(forKey: "ext_lb_token") ?? ""
        self.lastFmEnabled = defaults.bool(forKey: "ext_lfm_enabled")
        self.lastFmApiKey = defaults.string(forKey: "ext_lfm_api_key") ?? ""
        self.lastFmApiSecret = defaults.string(forKey: "ext_lfm_api_secret") ?? ""
        self.lastFmUsername = defaults.string(forKey: "ext_lfm_username") ?? ""
        self.lastFmSessionKey = defaults.string(forKey: "ext_lfm_sk") ?? ""
    }

    // MARK: - LRCLIB Auto Lyrics

    public func fetchLRCLIBLyrics(song: Song) async -> SongLyrics? {
        guard lrclibEnabled else { return nil }

        // 1. Exact match via /api/get
        var getComps = URLComponents(string: "https://lrclib.net/api/get")
        var items = [
            URLQueryItem(name: "artist_name", value: song.artist),
            URLQueryItem(name: "track_name", value: song.title)
        ]
        if let album = song.album, !album.isEmpty {
            items.append(URLQueryItem(name: "album_name", value: album))
        }
        if song.duration > 0 {
            items.append(URLQueryItem(name: "duration", value: "\(Int(song.duration.rounded()))"))
        }
        getComps?.queryItems = items

        if let url = getComps?.url {
            var req = URLRequest(url: url)
            req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            if let (data, resp) = try? await session.data(for: req),
               let http = resp as? HTTPURLResponse, http.statusCode == 200,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let parsed = parseLRCLIBRecord(json) {
                DiagnosticLogger.log(.lyrics, "LRCLIB exact match found for '\(song.title)' (synced=\(parsed.isSynced))")
                return parsed
            }
        }

        // 2. Fallback search via /api/search
        var searchComps = URLComponents(string: "https://lrclib.net/api/search")
        searchComps?.queryItems = [
            URLQueryItem(name: "track_name", value: song.title),
            URLQueryItem(name: "artist_name", value: song.artist)
        ]
        if let url = searchComps?.url {
            var req = URLRequest(url: url)
            req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            if let (data, resp) = try? await session.data(for: req),
               let http = resp as? HTTPURLResponse, http.statusCode == 200,
               let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                // Prefer synced result
                if let syncedDict = arr.first(where: { ($0["syncedLyrics"] as? String)?.isEmpty == false }),
                   let parsed = parseLRCLIBRecord(syncedDict) {
                    DiagnosticLogger.log(.lyrics, "LRCLIB search synced match for '\(song.title)'")
                    return parsed
                }
                if let plainDict = arr.first(where: { ($0["plainLyrics"] as? String)?.isEmpty == false }),
                   let parsed = parseLRCLIBRecord(plainDict) {
                    DiagnosticLogger.log(.lyrics, "LRCLIB search plain match for '\(song.title)'")
                    return parsed
                }
            }
        }

        DiagnosticLogger.log(.lyrics, "LRCLIB found no lyrics for '\(song.title)' by \(song.artist)")
        return nil
    }

    private func parseLRCLIBRecord(_ dict: [String: Any]) -> SongLyrics? {
        if let synced = dict["syncedLyrics"] as? String,
           !synced.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let parsed = SubsonicService.parseLRCStatic(synced, source: "lrclib") {
            return parsed
        }
        if let plain = dict["plainLyrics"] as? String,
           !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let lines = plain.components(separatedBy: .newlines).enumerated().map {
                LyricLine(id: $0.offset, startTime: 0, text: $0.element)
            }
            return SongLyrics(isSynced: false, lines: lines, plainText: plain, source: "lrclib")
        }
        return nil
    }

    // MARK: - MusicBrainz Metadata Enrichment

    public func lookupMusicBrainz(song: Song) async -> MusicBrainzInfo? {
        guard musicBrainzEnabled else { return nil }
        if let cached = mbCache[song.id] {
            return cached
        }

        // Respect MusicBrainz 1 req/sec rate limit
        let elapsed = Date().timeIntervalSince(lastMBRequestAt)
        if elapsed < 1.1 {
            try? await Task.sleep(nanoseconds: UInt64((1.1 - elapsed) * 1_000_000_000))
        }
        lastMBRequestAt = Date()

        let cleanTitle = song.title.replacingOccurrences(of: "\"", with: "")
        let cleanArtist = song.artist.replacingOccurrences(of: "\"", with: "")
        let luceneQuery = "recording:\"\(cleanTitle)\" AND artist:\"\(cleanArtist)\""

        var comps = URLComponents(string: "https://musicbrainz.org/ws/2/recording")
        comps?.queryItems = [
            URLQueryItem(name: "query", value: luceneQuery),
            URLQueryItem(name: "fmt", value: "json"),
            URLQueryItem(name: "limit", value: "3")
        ]
        guard let url = comps?.url else { return nil }

        var req = URLRequest(url: url)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, http.statusCode == 200,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let recordings = json["recordings"] as? [[String: Any]],
                  let best = recordings.first else {
                DiagnosticLogger.log(.network, "MusicBrainz: no recording match for '\(song.title)'")
                return nil
            }

            let recordingMBID = best["id"] as? String ?? song.musicBrainzId
            var artistMBID: String?
            var artistCountry: String?
            var disambiguation: String?
            if let credits = best["artist-credit"] as? [[String: Any]],
               let firstCredit = credits.first,
               let artistObj = firstCredit["artist"] as? [String: Any] {
                artistMBID = artistObj["id"] as? String
                artistCountry = artistObj["country"] as? String
                disambiguation = artistObj["disambiguation"] as? String
            }

            var releaseMBID: String?
            var releaseTitle: String?
            var releaseDate: String?
            if let releases = best["releases"] as? [[String: Any]], let rel = releases.first {
                releaseMBID = rel["id"] as? String
                releaseTitle = rel["title"] as? String
                releaseDate = rel["date"] as? String
            }

            var tags: [String] = []
            if let rawTags = best["tags"] as? [[String: Any]] {
                tags = rawTags.compactMap { $0["name"] as? String }.prefix(6).map { $0 }
            }

            let info = MusicBrainzInfo(
                recordingMBID: recordingMBID,
                artistMBID: artistMBID,
                releaseMBID: releaseMBID,
                artistCountry: artistCountry,
                disambiguation: disambiguation,
                tags: tags,
                releaseDate: releaseDate,
                releaseTitle: releaseTitle
            )
            mbCache[song.id] = info
            DiagnosticLogger.log(.network, "MusicBrainz matched '\(song.title)' -> MBID \(recordingMBID ?? "none")")
            return info
        } catch {
            DiagnosticLogger.log(.error, "MusicBrainz lookup error: \(error.localizedDescription)")
            return nil
        }
    }

    // MARK: - ListenBrainz

    public func validateListenBrainzToken(_ token: String) async -> (valid: Bool, username: String?, message: String) {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: "https://api.listenbrainz.org/1/validate-token") else {
            return (false, nil, "Enter a ListenBrainz user token.")
        }
        var req = URLRequest(url: url)
        req.setValue("Token \(trimmed)", forHTTPHeaderField: "Authorization")
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        do {
            let (data, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let valid = json["valid"] as? Bool, valid {
                let user = json["user_name"] as? String
                DiagnosticLogger.log(.scrobble, "ListenBrainz token valid for user '\(user ?? "unknown")'")
                return (true, user, "✓ Connected as \(user ?? "ListenBrainz user")")
            }
            return (false, nil, "✕ Invalid token (HTTP \(code))")
        } catch {
            return (false, nil, "✕ ListenBrainz check failed: \(error.localizedDescription)")
        }
    }

    public func submitListenBrainz(song: Song, isNowPlaying: Bool) async {
        let token = listenBrainzToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard listenBrainzEnabled, !token.isEmpty,
              let url = URL(string: "https://api.listenbrainz.org/1/submit-listens") else { return }

        let mbInfo = mbCache[song.id]
        var additionalInfo: [String: Any] = [
            "media_player": "SubMusic iOS",
            "submission_client": "SubMusic"
        ]
        if song.duration > 0 {
            additionalInfo["duration_ms"] = Int(song.duration * 1000)
        }
        if let recId = mbInfo?.recordingMBID ?? song.musicBrainzId {
            additionalInfo["recording_mbid"] = recId
        }
        if let relId = mbInfo?.releaseMBID {
            additionalInfo["release_mbid"] = relId
        }
        if let artId = mbInfo?.artistMBID {
            additionalInfo["artist_mbids"] = [artId]
        }

        var trackMeta: [String: Any] = [
            "artist_name": song.artist,
            "track_name": song.title,
            "additional_info": additionalInfo
        ]
        if let album = song.album, !album.isEmpty {
            trackMeta["release_name"] = album
        }

        var listenItem: [String: Any] = ["track_metadata": trackMeta]
        if !isNowPlaying {
            listenItem["listened_at"] = Int(Date().timeIntervalSince1970)
        }

        let body: [String: Any] = [
            "listen_type": isNowPlaying ? "playing_now" : "single",
            "payload": [listenItem]
        ]

        guard let bodyData = try? JSONSerialization.data(withJSONObject: body) else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = bodyData
        req.setValue("Token \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        do {
            let (_, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if (200...299).contains(code) {
                DiagnosticLogger.log(.scrobble, "ListenBrainz \(isNowPlaying ? "playing_now" : "listen") OK: \(song.title)")
            } else {
                DiagnosticLogger.log(.error, "ListenBrainz HTTP \(code) for '\(song.title)'")
            }
        } catch {
            DiagnosticLogger.log(.error, "ListenBrainz error: \(error.localizedDescription)")
        }
    }

    // MARK: - Last.fm

    public func authenticateLastFm(username: String, password: String) async -> (success: Bool, message: String) {
        let key = lastFmApiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = lastFmApiSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !secret.isEmpty, !username.isEmpty, !password.isEmpty else {
            return (false, "Enter Last.fm API Key, API Secret, Username, and Password.")
        }

        var params: [String: String] = [
            "method": "auth.getMobileSession",
            "username": username.trimmingCharacters(in: .whitespacesAndNewlines),
            "password": password,
            "api_key": key
        ]
        params["api_sig"] = lastFmSignature(params: params, secret: secret)
        params["format"] = "json"

        guard let bodyData = formUrlEncodedBody(params),
              let url = URL(string: "https://ws.audioscrobbler.com/2.0/") else {
            return (false, "Invalid Last.fm request.")
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = bodyData
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        do {
            let (data, _) = try await session.data(for: req)
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                if let sessionObj = json["session"] as? [String: Any],
                   let sk = sessionObj["key"] as? String {
                    let name = sessionObj["name"] as? String ?? username
                    self.lastFmSessionKey = sk
                    self.lastFmUsername = name
                    self.lastFmEnabled = true
                    DiagnosticLogger.log(.scrobble, "Last.fm authenticated as '\(name)'")
                    return (true, "✓ Signed in to Last.fm as \(name)")
                }
                if let msg = json["message"] as? String {
                    return (false, "✕ Last.fm: \(msg)")
                }
            }
            return (false, "✕ Failed to parse Last.fm response.")
        } catch {
            return (false, "✕ Last.fm error: \(error.localizedDescription)")
        }
    }

    public func submitLastFm(song: Song, isNowPlaying: Bool) async {
        let key = lastFmApiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = lastFmApiSecret.trimmingCharacters(in: .whitespacesAndNewlines)
        let sk = lastFmSessionKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard lastFmEnabled, !key.isEmpty, !secret.isEmpty, !sk.isEmpty else { return }

        var params: [String: String] = [
            "method": isNowPlaying ? "track.updateNowPlaying" : "track.scrobble",
            "artist": song.artist,
            "track": song.title,
            "api_key": key,
            "sk": sk
        ]
        if let album = song.album, !album.isEmpty {
            params["album"] = album
        }
        if song.duration > 0 {
            params["duration"] = "\(Int(song.duration))"
        }
        if !isNowPlaying {
            params["timestamp"] = "\(Int(Date().timeIntervalSince1970))"
        }
        params["api_sig"] = lastFmSignature(params: params, secret: secret)
        params["format"] = "json"

        guard let bodyData = formUrlEncodedBody(params),
              let url = URL(string: "https://ws.audioscrobbler.com/2.0/") else { return }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = bodyData
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        do {
            let (data, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if (200...299).contains(code) {
                DiagnosticLogger.log(.scrobble, "Last.fm \(isNowPlaying ? "nowPlaying" : "scrobble") OK: \(song.title)")
            } else {
                let text = String(data: data, encoding: .utf8) ?? ""
                DiagnosticLogger.log(.error, "Last.fm HTTP \(code): \(text)")
            }
        } catch {
            DiagnosticLogger.log(.error, "Last.fm request failed: \(error.localizedDescription)")
        }
    }

    public func fetchLastFmSimilarTrackTitles(song: Song, limit: Int = 15) async -> [(artist: String, track: String)] {
        let key = lastFmApiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return [] }

        var comps = URLComponents(string: "https://ws.audioscrobbler.com/2.0/")
        comps?.queryItems = [
            URLQueryItem(name: "method", value: "track.getSimilar"),
            URLQueryItem(name: "artist", value: song.artist),
            URLQueryItem(name: "track", value: song.title),
            URLQueryItem(name: "limit", value: "\(limit)"),
            URLQueryItem(name: "api_key", value: key),
            URLQueryItem(name: "format", value: "json")
        ]
        guard let url = comps?.url else { return [] }
        do {
            let (data, _) = try await session.data(from: url)
            guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let sim = json["similartracks"] as? [String: Any],
                  let tracks = sim["track"] as? [[String: Any]] else { return [] }
            return tracks.compactMap { item in
                guard let name = item["name"] as? String,
                      let artistObj = item["artist"] as? [String: Any],
                      let artistName = artistObj["name"] as? String else { return nil }
                return (artistName, name)
            }
        } catch {
            return []
        }
    }

    private func lastFmSignature(params: [String: String], secret: String) -> String {
        let sorted = params.keys.sorted().map { "\($0)\(params[$0] ?? "")" }.joined() + secret
        return md5(sorted)
    }

    private func formUrlEncodedBody(_ params: [String: String]) -> Data? {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+&=")
        let query = params
            .map { key, val in
                let ek = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
                let ev = val.addingPercentEncoding(withAllowedCharacters: allowed) ?? val
                return "\(ek)=\(ev)"
            }
            .joined(separator: "&")
        return query.data(using: .utf8)
    }

    private func md5(_ string: String) -> String {
        let length = Int(CC_MD5_DIGEST_LENGTH)
        var digest = [UInt8](repeating: 0, count: length)
        if let data = string.data(using: .utf8) {
            _ = data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
                CC_MD5(bytes.baseAddress, CC_LONG(data.count), &digest)
            }
        }
        return (0..<length).map { String(format: "%02x", digest[$0]) }.joined()
    }
}
