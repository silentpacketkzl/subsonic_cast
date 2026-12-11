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

    // Fanart.tv
    @Published public var fanartEnabled: Bool {
        didSet { UserDefaults.standard.set(fanartEnabled, forKey: "ext_fanart_enabled") }
    }
    @Published public var fanartApiKey: String {
        didSet { UserDefaults.standard.set(fanartApiKey, forKey: "ext_fanart_api_key") }
    }

    // ListenBrainz
    @Published public var listenBrainzEnabled: Bool {
        didSet { UserDefaults.standard.set(listenBrainzEnabled, forKey: "ext_lb_enabled") }
    }
    @Published public var listenBrainzToken: String {
        didSet { UserDefaults.standard.set(listenBrainzToken, forKey: "ext_lb_token") }
    }

    // AudioMuse-AI (Self-Hosted Sonic Analysis)
    @Published public var audioMuseEnabled: Bool {
        didSet { UserDefaults.standard.set(audioMuseEnabled, forKey: "ext_am_enabled") }
    }
    @Published public var audioMuseOpenSubsonicEnabled: Bool {
        didSet { UserDefaults.standard.set(audioMuseOpenSubsonicEnabled, forKey: "ext_am_opensubsonic") }
    }
    @Published public var audioMuseUrl: String {
        didSet { UserDefaults.standard.set(audioMuseUrl, forKey: "ext_am_url") }
    }
    @Published public var audioMuseUsername: String {
        didSet { UserDefaults.standard.set(audioMuseUsername, forKey: "ext_am_username") }
    }
    @Published public var audioMusePassword: String {
        didSet { UserDefaults.standard.set(audioMusePassword, forKey: "ext_am_password") }
    }

    // Server / DAC Hardware Volume Control (via Arpeggi Connect server.js on host PC)
    @Published public var serverVolumeEnabled: Bool {
        didSet { UserDefaults.standard.set(serverVolumeEnabled, forKey: "ext_srv_vol_enabled") }
    }
    @Published public var serverVolumeUrl: String {
        didSet { UserDefaults.standard.set(serverVolumeUrl, forKey: "ext_srv_vol_url") }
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
    private let audioMuseSession: URLSession
    private let userAgent = "SubMusic-iOS/1.0 (https://github.com/silentpacketkzl/subsonic_cast)"
    @Published public private(set) var lastAudioMuseError: String?
    private var mbCache: [String: MusicBrainzInfo] = [:]
    private var artistMBIDCache: [String: String] = [:]
    private var fanartCache: [String: FanartArtistAssets] = [:]
    private var lastMBRequestAt: Date = .distantPast

    private init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 12
        self.session = URLSession(configuration: config)

        let amConfig = URLSessionConfiguration.default
        amConfig.timeoutIntervalForRequest = 60
        amConfig.timeoutIntervalForResource = 120
        amConfig.httpCookieStorage = HTTPCookieStorage.shared
        amConfig.httpCookieAcceptPolicy = .always
        self.audioMuseSession = URLSession(configuration: amConfig)

        let defaults = UserDefaults.standard
        self.lrclibEnabled = defaults.object(forKey: "ext_lrclib_enabled") == nil ? true : defaults.bool(forKey: "ext_lrclib_enabled")
        self.musicBrainzEnabled = defaults.object(forKey: "ext_mb_enabled") == nil ? true : defaults.bool(forKey: "ext_mb_enabled")
        self.fanartEnabled = defaults.object(forKey: "ext_fanart_enabled") == nil ? true : defaults.bool(forKey: "ext_fanart_enabled")
        self.fanartApiKey = defaults.string(forKey: "ext_fanart_api_key") ?? ""
        self.listenBrainzEnabled = defaults.bool(forKey: "ext_lb_enabled")
        self.listenBrainzToken = defaults.string(forKey: "ext_lb_token") ?? ""
        self.lastFmEnabled = defaults.bool(forKey: "ext_lfm_enabled")
        self.lastFmApiKey = defaults.string(forKey: "ext_lfm_api_key") ?? ""
        self.lastFmApiSecret = defaults.string(forKey: "ext_lfm_api_secret") ?? ""
        self.lastFmUsername = defaults.string(forKey: "ext_lfm_username") ?? ""
        self.lastFmSessionKey = defaults.string(forKey: "ext_lfm_sk") ?? ""
        self.audioMuseEnabled = defaults.bool(forKey: "ext_am_enabled")
        self.audioMuseOpenSubsonicEnabled = defaults.object(forKey: "ext_am_opensubsonic") == nil ? true : defaults.bool(forKey: "ext_am_opensubsonic")
        self.audioMuseUrl = defaults.string(forKey: "ext_am_url") ?? ""
        self.audioMuseUsername = defaults.string(forKey: "ext_am_username") ?? ""
        self.audioMusePassword = defaults.string(forKey: "ext_am_password") ?? ""
        self.serverVolumeEnabled = defaults.bool(forKey: "ext_srv_vol_enabled")
        self.serverVolumeUrl = defaults.string(forKey: "ext_srv_vol_url") ?? ""
    }

    // MARK: - LRCLIB Auto Lyrics

    public func fetchLRCLIBLyrics(song: Song) async -> SongLyrics? {
        guard lrclibEnabled else { return nil }

        var plainFallback: SongLyrics? = nil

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
                if parsed.isSynced {
                    DiagnosticLogger.log(.lyrics, "LRCLIB exact karaoke match found for '\(song.title)'")
                    return parsed
                }
                plainFallback = parsed
            }
        }

        // 2. Search via /api/search for synced karaoke lyrics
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
                if let syncedDict = arr.first(where: { ($0["syncedLyrics"] as? String)?.isEmpty == false }),
                   let parsed = parseLRCLIBRecord(syncedDict) {
                    DiagnosticLogger.log(.lyrics, "LRCLIB search karaoke match for '\(song.title)'")
                    return parsed
                }
                if plainFallback == nil,
                   let plainDict = arr.first(where: { ($0["plainLyrics"] as? String)?.isEmpty == false }),
                   let parsed = parseLRCLIBRecord(plainDict) {
                    DiagnosticLogger.log(.lyrics, "LRCLIB search plain match for '\(song.title)'")
                    return parsed
                }
            }
        }

        if let plainFallback = plainFallback {
            DiagnosticLogger.log(.lyrics, "LRCLIB plain match for '\(song.title)'")
            return plainFallback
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

    private func throttleMusicBrainz() async {
        let elapsed = Date().timeIntervalSince(lastMBRequestAt)
        if elapsed < 1.1 {
            try? await Task.sleep(nanoseconds: UInt64((1.1 - elapsed) * 1_000_000_000))
        }
        lastMBRequestAt = Date()
    }

    public func lookupMusicBrainz(song: Song) async -> MusicBrainzInfo? {
        guard musicBrainzEnabled else { return nil }
        if let cached = mbCache[song.id] {
            return cached
        }

        await throttleMusicBrainz()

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
            var artistType: String?
            var lifeSpan: String?
            var disambiguation: String?
            if let credits = best["artist-credit"] as? [[String: Any]],
               let firstCredit = credits.first,
               let artistObj = firstCredit["artist"] as? [String: Any] {
                artistMBID = artistObj["id"] as? String
                artistCountry = artistObj["country"] as? String
                artistType = artistObj["type"] as? String
                disambiguation = artistObj["disambiguation"] as? String
            }

            var releaseMBID: String?
            var releaseTitle: String?
            var releaseDate: String?
            var releaseCountry: String?
            var labelName: String?
            if let releases = best["releases"] as? [[String: Any]], let rel = releases.first {
                releaseMBID = rel["id"] as? String
                releaseTitle = rel["title"] as? String
                releaseDate = rel["date"] as? String
                releaseCountry = rel["country"] as? String
            }

            var isrcCode: String?
            if let isrcs = best["isrcs"] as? [String] {
                isrcCode = isrcs.first
            }

            var tagSet: [String] = []
            if let rawTags = best["tags"] as? [[String: Any]] {
                tagSet = rawTags.compactMap { $0["name"] as? String }
            }

            // Enrich recording details (label / ISRC) and artist details (country / lifespan / tags)
            if let recId = recordingMBID {
                await throttleMusicBrainz()
                if let detailUrl = URL(string: "https://musicbrainz.org/ws/2/recording/\(recId)?inc=releases+tags+isrcs+artists&fmt=json") {
                    var dReq = URLRequest(url: detailUrl)
                    dReq.setValue(userAgent, forHTTPHeaderField: "User-Agent")
                    if let (dData, dResp) = try? await session.data(for: dReq),
                       (dResp as? HTTPURLResponse)?.statusCode == 200,
                       let dJson = try? JSONSerialization.jsonObject(with: dData) as? [String: Any] {
                        if let isrcs = dJson["isrcs"] as? [String], let firstIsrc = isrcs.first {
                            isrcCode = firstIsrc
                        }
                        if let rels = dJson["releases"] as? [[String: Any]], let firstRel = rels.first {
                            releaseDate = releaseDate ?? (firstRel["date"] as? String)
                            releaseCountry = releaseCountry ?? (firstRel["country"] as? String)
                            if let labels = firstRel["label-info"] as? [[String: Any]],
                               let labelObj = labels.first?["label"] as? [String: Any] {
                                labelName = labelObj["name"] as? String
                            }
                        }
                        if let recTags = dJson["tags"] as? [[String: Any]] {
                            for t in recTags {
                                if let n = t["name"] as? String, !tagSet.contains(n) {
                                    tagSet.append(n)
                                }
                            }
                        }
                    }
                }
            }

            if let artId = artistMBID {
                artistMBIDCache[song.artist.lowercased()] = artId
                await throttleMusicBrainz()
                if let artUrl = URL(string: "https://musicbrainz.org/ws/2/artist/\(artId)?inc=tags&fmt=json") {
                    var aReq = URLRequest(url: artUrl)
                    aReq.setValue(userAgent, forHTTPHeaderField: "User-Agent")
                    if let (aData, aResp) = try? await session.data(for: aReq),
                       (aResp as? HTTPURLResponse)?.statusCode == 200,
                       let aJson = try? JSONSerialization.jsonObject(with: aData) as? [String: Any] {
                        artistCountry = artistCountry ?? (aJson["country"] as? String)
                        artistType = artistType ?? (aJson["type"] as? String)
                        disambiguation = disambiguation ?? (aJson["disambiguation"] as? String)
                        if let ls = aJson["life-span"] as? [String: Any], let begin = ls["begin"] as? String {
                            let end = (ls["end"] as? String) ?? ((ls["ended"] as? Bool) == true ? "?" : "Present")
                            lifeSpan = "\(begin) – \(end)"
                        }
                        if let artTags = aJson["tags"] as? [[String: Any]] {
                            for t in artTags.sorted(by: { ($0["count"] as? Int ?? 0) > ($1["count"] as? Int ?? 0) }) {
                                if let n = t["name"] as? String, !tagSet.contains(n) {
                                    tagSet.append(n)
                                }
                            }
                        }
                    }
                }
            }

            let info = MusicBrainzInfo(
                recordingMBID: recordingMBID,
                artistMBID: artistMBID,
                releaseMBID: releaseMBID,
                artistCountry: artistCountry,
                artistType: artistType,
                lifeSpan: lifeSpan,
                disambiguation: disambiguation,
                tags: Array(tagSet.prefix(8)),
                releaseDate: releaseDate,
                releaseTitle: releaseTitle,
                releaseCountry: releaseCountry,
                label: labelName,
                isrc: isrcCode
            )
            mbCache[song.id] = info
            DiagnosticLogger.log(.network, "MusicBrainz enriched '\(song.title)' (MBID \(recordingMBID ?? "none"), tags=\(info.tags.count))")
            return info
        } catch {
            DiagnosticLogger.log(.error, "MusicBrainz lookup error: \(error.localizedDescription)")
            return nil
        }
    }

    public func lookupArtistMBID(artistName: String) async -> String? {
        let key = artistName.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let cached = artistMBIDCache[key] {
            return cached
        }
        guard musicBrainzEnabled || fanartEnabled else { return nil }
        await throttleMusicBrainz()

        let clean = artistName.replacingOccurrences(of: "\"", with: "")
        var comps = URLComponents(string: "https://musicbrainz.org/ws/2/artist")
        comps?.queryItems = [
            URLQueryItem(name: "query", value: "artist:\"\(clean)\""),
            URLQueryItem(name: "fmt", value: "json"),
            URLQueryItem(name: "limit", value: "1")
        ]
        guard let url = comps?.url else { return nil }
        var req = URLRequest(url: url)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await session.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let artists = json["artists"] as? [[String: Any]],
              let mbid = artists.first?["id"] as? String else {
            return nil
        }
        artistMBIDCache[key] = mbid
        return mbid
    }

    public func fetchMusicBrainzArtistsForTags(_ tags: [String], limit: Int = 12) async -> [String] {
        guard !tags.isEmpty else { return [] }
        var discovered: [String] = []
        for tag in tags.prefix(3) {
            await throttleMusicBrainz()
            let cleanTag = tag.replacingOccurrences(of: "\"", with: "")
            var comps = URLComponents(string: "https://musicbrainz.org/ws/2/artist")
            comps?.queryItems = [
                URLQueryItem(name: "query", value: "tag:\"\(cleanTag)\""),
                URLQueryItem(name: "fmt", value: "json"),
                URLQueryItem(name: "limit", value: "\(limit)")
            ]
            guard let url = comps?.url else { continue }
            var req = URLRequest(url: url)
            req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
            if let (data, resp) = try? await session.data(for: req),
               (resp as? HTTPURLResponse)?.statusCode == 200,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let artists = json["artists"] as? [[String: Any]] {
                for a in artists {
                    if let name = a["name"] as? String, !discovered.contains(name) {
                        discovered.append(name)
                    }
                }
            }
        }
        DiagnosticLogger.log(.network, "MusicBrainz tag mix matched \(discovered.count) artists for tags \(tags.prefix(3).joined(separator: ", "))")
        return discovered
    }

    // MARK: - Fanart.tv

    public func fetchFanartArtistAssets(artistName: String, preferredMBID: String? = nil) async -> FanartArtistAssets? {
        let key = fanartApiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard fanartEnabled, !key.isEmpty else { return nil }

        var resolvedMBID = preferredMBID
        if resolvedMBID == nil || resolvedMBID?.isEmpty == true {
            resolvedMBID = await lookupArtistMBID(artistName: artistName)
        }
        guard let mbid = resolvedMBID, !mbid.isEmpty else { return nil }

        if let cached = fanartCache[mbid] {
            return cached
        }

        guard let url = URL(string: "https://webservice.fanart.tv/v3/music/\(mbid)?api_key=\(key)") else {
            return nil
        }
        var req = URLRequest(url: url)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        do {
            let (data, resp) = try await session.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard code == 200,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                DiagnosticLogger.log(.network, "Fanart.tv returned HTTP \(code) for \(artistName)")
                return nil
            }

            let thumb = bestFanartUrl(from: json["artistthumb"])
            let bg = bestFanartUrl(from: json["artistbackground"])
            let logo = bestFanartUrl(from: json["hdmusiclogo"]) ?? bestFanartUrl(from: json["musiclogo"])

            let assets = FanartArtistAssets(
                artistMBID: mbid,
                artistThumbUrl: thumb,
                artistBackgroundUrl: bg,
                hdMusicLogoUrl: logo
            )
            fanartCache[mbid] = assets
            DiagnosticLogger.log(.network, "Fanart.tv loaded artwork for '\(artistName)' (bg=\(bg != nil), logo=\(logo != nil))")
            return assets
        } catch {
            DiagnosticLogger.log(.error, "Fanart.tv error: \(error.localizedDescription)")
            return nil
        }
    }

    private func bestFanartUrl(from value: Any?) -> String? {
        guard let arr = value as? [[String: Any]], !arr.isEmpty else { return nil }
        let sorted = arr.sorted {
            (Int($0["likes"] as? String ?? "0") ?? 0) > (Int($1["likes"] as? String ?? "0") ?? 0)
        }
        return sorted.first?["url"] as? String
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

    // MARK: - AudioMuse-AI Sonic Analysis Client

    public var isAudioMuseDirectConfigured: Bool {
        audioMuseEnabled && !normalizedAudioMuseBaseUrl.isEmpty
    }

    private var normalizedAudioMuseBaseUrl: String {
        var raw = audioMuseUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return "" }
        if !raw.lowercased().hasPrefix("http://") && !raw.lowercased().hasPrefix("https://") {
            raw = "http://" + raw
        }
        while raw.hasSuffix("/") {
            raw.removeLast()
        }
        return raw
    }

    public func testAudioMuseConnection() async -> (success: Bool, message: String) {
        let base = normalizedAudioMuseBaseUrl
        guard !base.isEmpty else {
            return (false, "✕ Please enter your AudioMuse-AI server URL.")
        }

        if let data = await performAudioMuseRequest(path: "/health"),
           !data.isEmpty {
            DiagnosticLogger.log(.network, "AudioMuse-AI /health succeeded")
            return (true, "✓ Connected to AudioMuse-AI server!")
        }
        if let json = await performAudioMuseJSON(path: "/api/playlists") {
            let clusters = parseAudioMuseClusters(from: json)
            DiagnosticLogger.log(.network, "AudioMuse-AI /api/playlists succeeded (\(clusters.count) clusters)")
            return (true, "✓ Connected to AudioMuse-AI (\(clusters.count) clusters)")
        }
        if await loginToAudioMuseIfNeeded() {
            return (true, "✓ Authenticated to AudioMuse-AI server!")
        }
        return (false, "✕ Could not reach AudioMuse-AI at \(base)")
    }

    public func clapSearchAudioMuse(query: String, limit: Int = 25) async -> [AudioMuseTrackHit] {
        guard isAudioMuseDirectConfigured else { return [] }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        lastAudioMuseError = nil

        // 1. Primary: POST /api/clap/search
        if let json = await performAudioMuseJSON(
            path: "/api/clap/search",
            method: "POST",
            jsonBody: ["query": trimmed, "limit": limit]
        ) {
            let hits = extractAudioMuseHits(from: json)
            if !hits.isEmpty {
                DiagnosticLogger.log(.network, "AudioMuse CLAP returned \(hits.count) hits for '\(trimmed)'")
                return hits
            }
        }

        // 2. Fallback: POST /chat/api/chatPlaylist (for AI chat planner setups)
        if let json = await performAudioMuseJSON(
            path: "/chat/api/chatPlaylist",
            method: "POST",
            jsonBody: ["userInput": trimmed]
        ) {
            let hits = extractAudioMuseHits(from: json)
            if !hits.isEmpty {
                DiagnosticLogger.log(.network, "AudioMuse chatPlaylist returned \(hits.count) hits for '\(trimmed)'")
                return Array(hits.prefix(limit))
            }
        }

        return []
    }

    public func similarTracksAudioMuse(song: Song, limit: Int = 25) async -> [AudioMuseTrackHit] {
        guard isAudioMuseDirectConfigured else { return [] }

        if let json = await performAudioMuseJSON(
            path: "/api/similar_tracks",
            queryItems: [
                URLQueryItem(name: "item_id", value: song.id),
                URLQueryItem(name: "n", value: "\(limit)"),
                URLQueryItem(name: "eliminate_duplicates", value: "true")
            ]
        ) {
            let hits = extractAudioMuseHits(from: json)
            if !hits.isEmpty {
                DiagnosticLogger.log(.network, "AudioMuse similar_tracks matched id='\(song.id)' (\(hits.count) hits)")
                return hits
            }
        }

        // Title + Artist fallback if media server IDs differ from AudioMuse catalog IDs
        if let json = await performAudioMuseJSON(
            path: "/api/similar_tracks",
            queryItems: [
                URLQueryItem(name: "title", value: song.title),
                URLQueryItem(name: "artist", value: song.artist),
                URLQueryItem(name: "n", value: "\(limit)"),
                URLQueryItem(name: "eliminate_duplicates", value: "true")
            ]
        ) {
            let hits = extractAudioMuseHits(from: json)
            if !hits.isEmpty {
                DiagnosticLogger.log(.network, "AudioMuse similar_tracks matched '\(song.title)' (\(hits.count) hits)")
                return hits
            }
        }

        return []
    }

    public func findPathAudioMuse(startSong: Song, endSong: Song, maxSteps: Int = 20) async -> [AudioMuseTrackHit] {
        guard isAudioMuseDirectConfigured else { return [] }

        if let json = await performAudioMuseJSON(
            path: "/api/find_path",
            queryItems: [
                URLQueryItem(name: "start_song_id", value: startSong.id),
                URLQueryItem(name: "end_song_id", value: endSong.id),
                URLQueryItem(name: "max_steps", value: "\(maxSteps)")
            ]
        ) {
            let hits = extractAudioMuseHits(from: json)
            if !hits.isEmpty {
                DiagnosticLogger.log(.network, "AudioMuse find_path returned \(hits.count) hops")
                return hits
            }
        }

        return []
    }

    public func fetchAudioMusePlaylists() async -> [AudioMuseClusterPlaylist] {
        guard isAudioMuseDirectConfigured else { return [] }
        guard let json = await performAudioMuseJSON(path: "/api/playlists") else { return [] }
        return parseAudioMuseClusters(from: json)
    }

    private func performAudioMuseJSON(
        path: String,
        method: String = "GET",
        queryItems: [URLQueryItem] = [],
        jsonBody: [String: Any]? = nil
    ) async -> Any? {
        guard let data = await performAudioMuseRequest(
            path: path,
            method: method,
            queryItems: queryItems,
            jsonBody: jsonBody
        ) else {
            return nil
        }
        return try? JSONSerialization.jsonObject(with: data)
    }

    private func performAudioMuseRequest(
        path: String,
        method: String = "GET",
        queryItems: [URLQueryItem] = [],
        jsonBody: [String: Any]? = nil,
        allowReauth: Bool = true
    ) async -> Data? {
        let base = normalizedAudioMuseBaseUrl
        guard !base.isEmpty else { return nil }

        var comps = URLComponents(string: base + path)
        if !queryItems.isEmpty {
            comps?.queryItems = queryItems
        }
        guard let url = comps?.url else { return nil }

        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 60
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        if let jsonBody = jsonBody {
            req.httpBody = try? JSONSerialization.data(withJSONObject: jsonBody)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        do {
            let (data, resp) = try await audioMuseSession.data(for: req)
            let http = resp as? HTTPURLResponse
            let code = http?.statusCode ?? 0
            let redirectedToLogin = http?.url?.path.hasSuffix("/login") == true
            if (code == 401 || code == 403 || redirectedToLogin), allowReauth, await loginToAudioMuseIfNeeded() {
                return await performAudioMuseRequest(
                    path: path,
                    method: method,
                    queryItems: queryItems,
                    jsonBody: jsonBody,
                    allowReauth: false
                )
            }
            guard (200...299).contains(code) else {
                let serverMsg = extractAudioMuseErrorMessage(from: data) ?? "HTTP \(code)"
                lastAudioMuseError = serverMsg
                DiagnosticLogger.log(.error, "AudioMuse \(path) HTTP \(code): \(serverMsg)")
                return nil
            }
            return data
        } catch {
            lastAudioMuseError = error.localizedDescription
            DiagnosticLogger.log(.error, "AudioMuse \(path) failed: \(error.localizedDescription)")
            return nil
        }
    }

    private func extractAudioMuseErrorMessage(from data: Data) -> String? {
        guard !data.isEmpty,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        for key in ["error", "message", "detail"] {
            if let msg = json[key] as? String, !msg.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return msg
            }
        }
        return nil
    }

    private func loginToAudioMuseIfNeeded() async -> Bool {
        let user = audioMuseUsername.trimmingCharacters(in: .whitespacesAndNewlines)
        let pass = audioMusePassword
        guard !user.isEmpty || !pass.isEmpty else {
            lastAudioMuseError = "AudioMuse-AI requires authentication. Enter Username & Password in Settings."
            return false
        }
        let base = normalizedAudioMuseBaseUrl

        // 1. Modern AudioMuse-AI auth endpoint: POST /auth with JSON {"user": ..., "password": ...}
        if let authUrl = URL(string: base + "/auth") {
            var req = URLRequest(url: authUrl)
            req.httpMethod = "POST"
            req.httpBody = try? JSONSerialization.data(withJSONObject: ["user": user, "password": pass])
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
            req.setValue(userAgent, forHTTPHeaderField: "User-Agent")

            if let (_, resp) = try? await audioMuseSession.data(for: req),
               let http = resp as? HTTPURLResponse {
                if (200...399).contains(http.statusCode) {
                    DiagnosticLogger.log(.network, "AudioMuse-AI /auth session authenticated")
                    return true
                }
                if http.statusCode != 404 {
                    DiagnosticLogger.log(.error, "AudioMuse-AI /auth failed with HTTP \(http.statusCode)")
                    if http.statusCode == 401 {
                        lastAudioMuseError = "AudioMuse-AI authentication failed (invalid username or password)."
                        return false
                    }
                }
            }
        }

        // 2. Legacy fallback: POST /login
        guard let url = URL(string: base + "/login") else { return false }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.httpBody = formUrlEncodedBody(["username": user, "password": pass])
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        if let (_, resp) = try? await audioMuseSession.data(for: req),
           let http = resp as? HTTPURLResponse,
           (200...399).contains(http.statusCode) {
            DiagnosticLogger.log(.network, "AudioMuse-AI /login session authenticated")
            return true
        }
        return false
    }

    private func extractAudioMuseHits(from json: Any) -> [AudioMuseTrackHit] {
        var rawItems: [[String: Any]] = []
        if let arr = json as? [[String: Any]] {
            rawItems = arr
        } else if let dict = json as? [String: Any] {
            let candidateKeys = ["results", "query_results", "tracks", "playlist", "path", "items", "songs", "matches"]
            for key in candidateKeys {
                if let nested = dict[key] as? [[String: Any]], !nested.isEmpty {
                    rawItems = nested
                    break
                }
            }
            if rawItems.isEmpty, let responseDict = dict["response"] as? [String: Any] {
                for key in candidateKeys {
                    if let nested = responseDict[key] as? [[String: Any]], !nested.isEmpty {
                        rawItems = nested
                        break
                    }
                }
            } else if rawItems.isEmpty, let responseArr = dict["response"] as? [[String: Any]], !responseArr.isEmpty {
                rawItems = responseArr
            }
        }
        return rawItems.compactMap { dict in
            let itemId = stringValue(from: dict["item_id"])
                ?? stringValue(from: dict["song_id"])
                ?? stringValue(from: dict["id"])
                ?? ""
            let title = (dict["title"] as? String) ?? ""
            let artist = (dict["author"] as? String) ?? (dict["artist"] as? String) ?? ""
            guard !itemId.isEmpty || !title.isEmpty else { return nil }
            let score = doubleValue(from: dict["similarity"])
                ?? doubleValue(from: dict["score"])
                ?? doubleValue(from: dict["distance"])
            return AudioMuseTrackHit(itemId: itemId, title: title, artist: artist, score: score)
        }
    }

    private func stringValue(from value: Any?) -> String? {
        if let s = value as? String { return s }
        if let n = value as? NSNumber { return n.stringValue }
        return nil
    }

    private func doubleValue(from value: Any?) -> Double? {
        if let d = value as? Double { return d }
        if let n = value as? NSNumber { return n.doubleValue }
        if let s = value as? String { return Double(s) }
        return nil
    }

    private func parseAudioMuseClusters(from json: Any) -> [AudioMuseClusterPlaylist] {
        var array: [[String: Any]] = []
        if let arr = json as? [[String: Any]] {
            array = arr
        } else if let dict = json as? [String: Any], let arr = dict["playlists"] as? [[String: Any]] {
            array = arr
        }
        return array.enumerated().compactMap { idx, item in
            let name = (item["name"] as? String) ?? (item["title"] as? String) ?? "Cluster #\(idx + 1)"
            let id = (item["playlist_id"] as? String) ?? (item["id"] as? String) ?? "cluster-\(idx)"
            let tracks = extractAudioMuseHits(from: item)
            return AudioMuseClusterPlaylist(id: id, name: name, tracks: tracks)
        }
    }

    // MARK: - Server / DAC Hardware Volume Control

    public func resolvedServerVolumeBaseUrl(navidromeUrl: String) -> String {
        var raw = serverVolumeUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if raw.isEmpty {
            let navTrimmed = navidromeUrl.trimmingCharacters(in: .whitespacesAndNewlines)
            if let comps = URLComponents(string: navTrimmed.lowercased().hasPrefix("http") ? navTrimmed : "http://" + navTrimmed),
               let host = comps.host, !host.isEmpty {
                let scheme = comps.scheme ?? "http"
                return "\(scheme)://\(host):8080"
            }
            return ""
        }
        if !raw.lowercased().hasPrefix("http://") && !raw.lowercased().hasPrefix("https://") {
            raw = "http://" + raw
        }
        while raw.hasSuffix("/") {
            raw.removeLast()
        }
        return raw
    }

    public func isServerVolumeConfigured(navidromeUrl: String) -> Bool {
        serverVolumeEnabled && !resolvedServerVolumeBaseUrl(navidromeUrl: navidromeUrl).isEmpty
    }

    public func fetchServerVolume(navidromeUrl: String) async -> (volume: Float, deviceName: String?)? {
        let base = resolvedServerVolumeBaseUrl(navidromeUrl: navidromeUrl)
        guard !base.isEmpty, let url = URL(string: base + "/api/system-volume") else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 5
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (json["ok"] as? Bool) == true,
              let vol = doubleValue(from: json["volume"]) else {
            return nil
        }
        let devName = json["deviceName"] as? String
        return (Float(max(0, min(1, vol))), devName)
    }

    public func setServerVolume(_ volume: Float, navidromeUrl: String) async -> (volume: Float, deviceName: String?)? {
        let base = resolvedServerVolumeBaseUrl(navidromeUrl: navidromeUrl)
        guard !base.isEmpty, let url = URL(string: base + "/api/system-volume") else { return nil }
        let clamped = max(0, min(1, volume))
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 5
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["volume": Double(clamped)])
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")

        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200...299).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              (json["ok"] as? Bool) == true,
              let vol = doubleValue(from: json["volume"]) else {
            return nil
        }
        let devName = json["deviceName"] as? String
        return (Float(max(0, min(1, vol))), devName)
    }

    public func testServerVolumeConnection(navidromeUrl: String) async -> (success: Bool, message: String) {
        let base = resolvedServerVolumeBaseUrl(navidromeUrl: navidromeUrl)
        guard !base.isEmpty else {
            return (false, "✕ Enter your PC Companion URL (e.g. http://192.168.1.50:8080).")
        }
        if let res = await fetchServerVolume(navidromeUrl: navidromeUrl) {
            let pct = Int((res.volume * 100).rounded())
            let dev = res.deviceName ?? "Windows Audio / DAC"
            return (true, "✓ Connected to \(dev) (\(pct)% volume)")
        }
        return (false, "✕ Could not reach PC Companion at \(base)/api/system-volume (start server.js on the PC).")
    }
}
