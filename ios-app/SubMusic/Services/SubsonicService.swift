import Foundation
import CommonCrypto

public enum SubsonicError: LocalizedError {
    case notConfigured
    case invalidURL
    case httpError(Int)
    case apiError(code: Int, message: String)
    case decodingError(String)

    public var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Navidrome server is not configured."
        case .invalidURL:
            return "Invalid Navidrome server URL."
        case .httpError(let code):
            return "Server returned HTTP \(code)."
        case .apiError(let code, let message):
            return "Subsonic error \(code): \(message)"
        case .decodingError(let msg):
            return "Failed to parse server response: \(msg)"
        }
    }
}

public final class SubsonicService: ObservableObject {
    @Published public var serverUrl: String = ""
    @Published public var username: String = ""
    public var password: String = ""
    public let clientName: String = "SubMusic-iOS"
    public let apiVersion: String = "1.16.1"

    private let session: URLSession

    public var isConfigured: Bool {
        return !serverUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
               !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 30
        self.session = URLSession(configuration: config)

        self.serverUrl = UserDefaults.standard.string(forKey: "subsonic_server_url") ?? ""
        self.username = UserDefaults.standard.string(forKey: "subsonic_username") ?? ""
        self.password = UserDefaults.standard.string(forKey: "subsonic_password") ?? ""
    }

    public func saveCredentials(serverUrl: String, username: String, password: String) {
        self.serverUrl = serverUrl
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        self.username = username.trimmingCharacters(in: .whitespacesAndNewlines)
        self.password = password

        UserDefaults.standard.set(self.serverUrl, forKey: "subsonic_server_url")
        UserDefaults.standard.set(self.username, forKey: "subsonic_username")
        UserDefaults.standard.set(self.password, forKey: "subsonic_password")
    }

    // MARK: - Auth & URL Building

    private static func md5(_ string: String) -> String {
        let length = Int(CC_MD5_DIGEST_LENGTH)
        var digest = [UInt8](repeating: 0, count: length)
        if let data = string.data(using: .utf8) {
            _ = data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
                CC_MD5(bytes.baseAddress, CC_LONG(data.count), &digest)
            }
        }
        return (0..<length).map { String(format: "%02x", digest[$0]) }.joined()
    }

    private func generateSalt(length: Int = 8) -> String {
        let chars = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
        return String((0..<length).compactMap { _ in chars.randomElement() })
    }

    private func buildUrl(endpoint: String, queryPairs: [(String, String)] = []) -> URL? {
        guard isConfigured else { return nil }
        let salt = generateSalt()
        let token = SubsonicService.md5(password + salt)

        guard var components = URLComponents(string: "\(serverUrl)/rest/\(endpoint).view") else {
            return nil
        }
        var queryItems = [
            URLQueryItem(name: "u", value: username),
            URLQueryItem(name: "t", value: token),
            URLQueryItem(name: "s", value: salt),
            URLQueryItem(name: "v", value: apiVersion),
            URLQueryItem(name: "c", value: clientName),
            URLQueryItem(name: "f", value: "json")
        ]
        for (key, value) in queryPairs {
            queryItems.append(URLQueryItem(name: key, value: value))
        }
        components.queryItems = queryItems
        return components.url
    }

    private func buildUrl(endpoint: String, extraParams: [String: String]) -> URL? {
        return buildUrl(endpoint: endpoint, queryPairs: extraParams.map { ($0.key, $0.value) })
    }

    private func requestSubsonic(endpoint: String, queryPairs: [(String, String)] = []) async throws -> [String: Any] {
        guard isConfigured else { throw SubsonicError.notConfigured }
        guard let url = buildUrl(endpoint: endpoint, queryPairs: queryPairs) else {
            throw SubsonicError.invalidURL
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(from: url)
        } catch {
            DiagnosticLogger.log(.error, "Subsonic \(endpoint) network error: \(error.localizedDescription)")
            throw error
        }

        if let httpResponse = response as? HTTPURLResponse, !(200...299).contains(httpResponse.statusCode) {
            DiagnosticLogger.log(.error, "Subsonic \(endpoint) HTTP \(httpResponse.statusCode)")
            throw SubsonicError.httpError(httpResponse.statusCode)
        }

        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let subResponse = json["subsonic-response"] as? [String: Any] else {
            DiagnosticLogger.log(.error, "Subsonic \(endpoint) invalid JSON response")
            throw SubsonicError.decodingError("Missing subsonic-response")
        }

        if let status = subResponse["status"] as? String, status != "ok" {
            let errObj = subResponse["error"] as? [String: Any]
            let code = errObj?["code"] as? Int ?? 0
            let msg = errObj?["message"] as? String ?? "Unknown Subsonic error"
            DiagnosticLogger.log(.error, "Subsonic \(endpoint) error \(code): \(msg)")
            throw SubsonicError.apiError(code: code, message: msg)
        }

        return subResponse
    }

    // Defensive helper: Subsonic JSON occasionally returns single object instead of array
    private func extractDictArray(_ value: Any?) -> [[String: Any]] {
        if let arr = value as? [[String: Any]] {
            return arr
        }
        if let single = value as? [String: Any] {
            return [single]
        }
        return []
    }

    // MARK: - Ping

    public func ping() async throws -> Bool {
        let sub = try await requestSubsonic(endpoint: "ping")
        return (sub["status"] as? String) == "ok"
    }

    // MARK: - Mapping Helpers

    private func mapAlbum(_ dict: [String: Any]) -> Album {
        let id = dict["id"] as? String ?? ""
        let title = dict["title"] as? String ?? dict["name"] as? String ?? "Unknown Album"
        let artist = dict["artist"] as? String ?? "Unknown Artist"
        let coverArtId = dict["coverArt"] as? String ?? id
        let coverUrl = getCoverArtUrl(coverArtId: coverArtId)?.absoluteString
        let starred = (dict["starred"] as? String) != nil || (dict["starred"] as? Bool) == true

        return Album(
            id: id,
            title: title,
            artist: artist,
            artistId: dict["artistId"] as? String,
            coverArt: coverUrl,
            songCount: dict["songCount"] as? Int,
            duration: (dict["duration"] as? Double) ?? (dict["duration"] as? Int).map(Double.init),
            year: dict["year"] as? Int,
            genre: dict["genre"] as? String,
            starred: starred,
            playCount: dict["playCount"] as? Int
        )
    }

    private func mapSong(_ dict: [String: Any], fallbackAlbumId: String? = nil) -> Song {
        let id = dict["id"] as? String ?? ""
        let title = dict["title"] as? String ?? "Unknown Title"
        let artist = dict["artist"] as? String ?? "Unknown Artist"
        let album = dict["album"] as? String
        let albumId = dict["albumId"] as? String ?? fallbackAlbumId
        let coverArtId = dict["coverArt"] as? String ?? albumId ?? id
        let coverUrl = getCoverArtUrl(coverArtId: coverArtId)?.absoluteString
        let durationVal = (dict["duration"] as? Double) ?? (dict["duration"] as? Int).map(Double.init) ?? 0
        let starred = (dict["starred"] as? String) != nil || (dict["starred"] as? Bool) == true
        let sizeVal = (dict["size"] as? Int64) ?? (dict["size"] as? Int).map(Int64.init)
        let bitDepthVal = dict["bitDepth"] as? Int
        let sampleRateVal = dict["samplingRate"] as? Int
        let channelsVal = dict["channelCount"] as? Int
        let createdDate = Self.parseISO8601Date(dict["created"] as? String)

        return Song(
            id: id,
            title: title,
            artist: artist,
            artistId: dict["artistId"] as? String,
            album: album,
            albumId: albumId,
            duration: durationVal,
            track: dict["track"] as? Int,
            discNumber: dict["discNumber"] as? Int,
            year: dict["year"] as? Int,
            genre: dict["genre"] as? String,
            coverArt: coverUrl,
            streamUrl: getStreamUrl(songId: id),
            suffix: dict["suffix"] as? String,
            bitRate: dict["bitRate"] as? Int,
            bitDepth: bitDepthVal,
            samplingRate: sampleRateVal,
            channelCount: channelsVal,
            playCount: dict["playCount"] as? Int,
            starred: starred,
            sizeBytes: sizeVal,
            contentType: dict["contentType"] as? String,
            musicBrainzId: dict["musicBrainzId"] as? String,
            createdAt: createdDate
        )
    }

    private static let isoFormatterWithFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let isoFormatterStandard: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static func parseISO8601Date(_ str: String?) -> Date? {
        guard let str = str, !str.isEmpty else { return nil }
        return isoFormatterWithFractional.date(from: str) ?? isoFormatterStandard.date(from: str)
    }

    private func mapArtist(_ dict: [String: Any]) -> Artist {
        let id = dict["id"] as? String ?? ""
        let name = dict["name"] as? String ?? "Unknown Artist"
        let coverId = dict["coverArt"] as? String ?? id
        let coverUrl = getCoverArtUrl(coverArtId: coverId)?.absoluteString
        let starred = (dict["starred"] as? String) != nil
        return Artist(
            id: id,
            name: name,
            albumCount: dict["albumCount"] as? Int,
            coverArt: coverUrl,
            starred: starred
        )
    }

    private func mapPlaylist(_ dict: [String: Any]) -> Playlist {
        let id = dict["id"] as? String ?? ""
        let name = dict["name"] as? String ?? "Untitled Playlist"
        let coverId = dict["coverArt"] as? String ?? id
        let coverUrl = getCoverArtUrl(coverArtId: coverId)?.absoluteString
        let durationVal = (dict["duration"] as? Double) ?? (dict["duration"] as? Int).map(Double.init) ?? 0
        return Playlist(
            id: id,
            name: name,
            comment: dict["comment"] as? String,
            songCount: dict["songCount"] as? Int ?? 0,
            duration: durationVal,
            coverArt: coverUrl,
            owner: dict["owner"] as? String,
            isPublic: dict["public"] as? Bool
        )
    }

    // MARK: - Albums & Artists

    public func getAlbumList(type: String = "recent", size: Int = 30, offset: Int = 0) async throws -> [Album] {
        guard isConfigured else { return fallbackAlbums }
        let sub = try await requestSubsonic(
            endpoint: "getAlbumList2",
            queryPairs: [("type", type), ("size", "\(size)"), ("offset", "\(offset)")]
        )
        guard let albumList = sub["albumList2"] as? [String: Any] else { return [] }
        return extractDictArray(albumList["album"]).map { mapAlbum($0) }
    }

    public func getRecentAlbums(size: Int = 30) async throws -> [Album] {
        return try await getAlbumList(type: "recent", size: size)
    }

    public func getAlbumSongs(albumId: String) async throws -> [Song] {
        guard isConfigured else {
            return fallbackSongs.filter { $0.albumId == albumId }
        }
        let sub = try await requestSubsonic(endpoint: "getAlbum", queryPairs: [("id", albumId)])
        guard let albumObj = sub["album"] as? [String: Any] else { return [] }
        return extractDictArray(albumObj["song"]).map { mapSong($0, fallbackAlbumId: albumId) }
    }

    public func getArtists() async throws -> [Artist] {
        guard isConfigured else { return fallbackArtists }
        let sub = try await requestSubsonic(endpoint: "getArtists")
        guard let artistsObj = sub["artists"] as? [String: Any] else { return [] }
        let indices = extractDictArray(artistsObj["index"])
        var result: [Artist] = []
        for idx in indices {
            let entries = extractDictArray(idx["artist"])
            result.append(contentsOf: entries.map { mapArtist($0) })
        }
        return result
    }

    public func getArtist(artistId: String) async throws -> (artist: Artist, albums: [Album]) {
        guard isConfigured else {
            let artist = fallbackArtists.first(where: { $0.id == artistId }) ?? fallbackArtists[0]
            let albums = fallbackAlbums.filter { $0.artist == artist.name }
            return (artist, albums)
        }
        let sub = try await requestSubsonic(endpoint: "getArtist", queryPairs: [("id", artistId)])
        guard let artistObj = sub["artist"] as? [String: Any] else {
            throw SubsonicError.decodingError("Missing artist object")
        }
        let artist = mapArtist(artistObj)
        let albums = extractDictArray(artistObj["album"]).map { mapAlbum($0) }
        return (artist, albums)
    }

    public func getArtistInfo(artistId: String) async -> (biography: String?, musicBrainzId: String?, similarArtists: [Artist]) {
        guard isConfigured else { return (nil, nil, []) }
        guard let sub = try? await requestSubsonic(endpoint: "getArtistInfo2", queryPairs: [("id", artistId)]),
              let info = sub["artistInfo2"] as? [String: Any] else {
            return (nil, nil, [])
        }
        let rawBio = (info["biography"] as? String)?
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let bio = (rawBio?.isEmpty == false) ? rawBio : nil
        let mbid = (info["musicBrainzId"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let similar = extractDictArray(info["similarArtist"]).map { mapArtist($0) }
        return (bio, mbid, similar)
    }

    public func getArtistMusicBrainzId(artistId: String) async -> String? {
        return await getArtistInfo(artistId: artistId).musicBrainzId
    }

    public func getAllSongs(maxLimit: Int = 50000) async throws -> [Song] {
        guard isConfigured else { return fallbackSongs }
        var collected: [Song] = []
        var seenIds = Set<String>()
        let pageSize = 500
        var offset = 0

        while collected.count < maxLimit {
            let sub = try await requestSubsonic(
                endpoint: "search3",
                queryPairs: [
                    ("query", ""),
                    ("songCount", "\(pageSize)"),
                    ("songOffset", "\(offset)"),
                    ("albumCount", "0"),
                    ("artistCount", "0")
                ]
            )
            guard let result = sub["searchResult3"] as? [String: Any] else { break }
            let page = extractDictArray(result["song"]).map { mapSong($0) }
            if page.isEmpty { break }

            var addedAny = false
            for s in page where !seenIds.contains(s.id) {
                seenIds.insert(s.id)
                collected.append(s)
                addedAny = true
            }
            if page.count < pageSize || !addedAny { break }
            offset += page.count
        }

        if collected.isEmpty {
            // Fallback for servers that don't match empty search3 query
            let albums = try await getAlbumList(type: "alphabeticalByName", size: 500)
            for alb in albums {
                if let songs = try? await getAlbumSongs(albumId: alb.id) {
                    for s in songs where !seenIds.contains(s.id) {
                        seenIds.insert(s.id)
                        collected.append(s)
                    }
                }
            }
        }
        return collected
    }

    // MARK: - Genres, Random & Similar Songs

    public func getGenres() async throws -> [Genre] {
        guard isConfigured else { return fallbackGenres }
        let sub = try await requestSubsonic(endpoint: "getGenres")
        guard let genresObj = sub["genres"] as? [String: Any] else { return [] }
        return extractDictArray(genresObj["genre"]).compactMap { dict in
            let name = (dict["value"] as? String) ?? (dict["name"] as? String) ?? ""
            guard !name.isEmpty else { return nil }
            return Genre(
                name: name,
                songCount: dict["songCount"] as? Int ?? 0,
                albumCount: dict["albumCount"] as? Int ?? 0
            )
        }.sorted { $0.songCount > $1.songCount }
    }

    public func getSongsByGenre(genre: String, count: Int = 40, offset: Int = 0) async throws -> [Song] {
        guard isConfigured else {
            let filtered = fallbackSongs.filter { ($0.genre ?? "").localizedCaseInsensitiveContains(genre) }
            return filtered.isEmpty ? fallbackSongs : filtered
        }
        let sub = try await requestSubsonic(
            endpoint: "getSongsByGenre",
            queryPairs: [("genre", genre), ("count", "\(count)"), ("offset", "\(offset)")]
        )
        guard let container = sub["songsByGenre"] as? [String: Any] else { return [] }
        return extractDictArray(container["song"]).map { mapSong($0) }
    }

    public func getRandomSongs(size: Int = 30, genre: String? = nil, fromYear: Int? = nil, toYear: Int? = nil) async throws -> [Song] {
        guard isConfigured else {
            return fallbackSongs.shuffled()
        }
        var pairs: [(String, String)] = [("size", "\(size)")]
        if let genre = genre, !genre.isEmpty {
            pairs.append(("genre", genre))
        }
        if let fromYear = fromYear {
            pairs.append(("fromYear", "\(fromYear)"))
        }
        if let toYear = toYear {
            pairs.append(("toYear", "\(toYear)"))
        }
        let sub = try await requestSubsonic(endpoint: "getRandomSongs", queryPairs: pairs)
        guard let container = sub["randomSongs"] as? [String: Any] else { return [] }
        return extractDictArray(container["song"]).map { mapSong($0) }
    }

    public func getSimilarSongs2(id: String, count: Int = 25) async throws -> [Song] {
        guard isConfigured else { return fallbackSongs.filter { $0.id != id } }
        let sub = try await requestSubsonic(
            endpoint: "getSimilarSongs2",
            queryPairs: [("id", id), ("count", "\(count)")]
        )
        guard let container = sub["similarSongs2"] as? [String: Any] else { return [] }
        return extractDictArray(container["song"]).map { mapSong($0) }
    }

    // OpenSubsonic sonicSimilarity extension (cassette-navidrome / Navidrome AudioMuse-AI plugin)
    public func getSonicSimilarTracks(id: String, count: Int = 25) async throws -> [Song] {
        guard isConfigured else { return fallbackSongs.filter { $0.id != id } }
        let sub = try await requestSubsonic(
            endpoint: "getSonicSimilarTracks",
            queryPairs: [("id", id), ("count", "\(count)")]
        )
        return parseSonicMatchArray(sub["sonicMatch"])
    }

    public func findSonicPath(startSongId: String, endSongId: String, count: Int = 25) async throws -> [Song] {
        guard isConfigured else { return fallbackSongs }
        let sub = try await requestSubsonic(
            endpoint: "findSonicPath",
            queryPairs: [
                ("startSongId", startSongId),
                ("endSongId", endSongId),
                ("count", "\(count)")
            ]
        )
        return parseSonicMatchArray(sub["sonicMatch"])
    }

    private func parseSonicMatchArray(_ raw: Any?) -> [Song] {
        let items = extractDictArray(raw)
        var songs: [Song] = []
        songs.reserveCapacity(items.count)
        for item in items {
            if let entry = item["entry"] as? [String: Any] {
                songs.append(mapSong(entry))
            } else if item["id"] != nil {
                songs.append(mapSong(item))
            }
        }
        return songs
    }

    // MARK: - Starred & Scrobble

    public func getStarred() async throws -> (albums: [Album], artists: [Artist], songs: [Song]) {
        guard isConfigured else {
            return (
                fallbackAlbums.filter { $0.starred },
                fallbackArtists.filter { $0.starred },
                fallbackSongs.filter { $0.starred }
            )
        }
        let sub = try await requestSubsonic(endpoint: "getStarred2")
        guard let starred = sub["starred2"] as? [String: Any] else { return ([], [], []) }
        let albums = extractDictArray(starred["album"]).map { mapAlbum($0) }
        let artists = extractDictArray(starred["artist"]).map { mapArtist($0) }
        let songs = extractDictArray(starred["song"]).map { mapSong($0) }
        return (albums, artists, songs)
    }

    public func getSong(songId: String) async throws -> Song? {
        guard isConfigured else {
            return fallbackSongs.first(where: { $0.id == songId })
        }
        let sub = try await requestSubsonic(endpoint: "getSong", queryPairs: [("id", songId)])
        guard let songObj = sub["song"] as? [String: Any] else { return nil }
        return mapSong(songObj)
    }

    public func setStarred(songId: String, starred: Bool) async throws {
        guard isConfigured else { return }
        let endpoint = starred ? "star" : "unstar"
        _ = try await requestSubsonic(endpoint: endpoint, queryPairs: [("id", songId)])
        DiagnosticLogger.log(.network, "Subsonic \(endpoint) succeeded for songId=\(songId)")
    }

    public func scrobble(songId: String, submission: Bool = true) async throws {
        guard isConfigured else { return }
        _ = try await requestSubsonic(
            endpoint: "scrobble",
            queryPairs: [("id", songId), ("submission", submission ? "true" : "false")]
        )
    }

    // MARK: - Playlists

    public func getPlaylists() async throws -> [Playlist] {
        guard isConfigured else { return fallbackPlaylists }
        let sub = try await requestSubsonic(endpoint: "getPlaylists")
        guard let container = sub["playlists"] as? [String: Any] else { return [] }
        return extractDictArray(container["playlist"]).map { mapPlaylist($0) }
    }

    public func getPlaylistSongs(playlistId: String) async throws -> (playlist: Playlist?, songs: [Song]) {
        guard isConfigured else {
            let pl = fallbackPlaylists.first(where: { $0.id == playlistId })
            return (pl, fallbackSongs)
        }
        let sub = try await requestSubsonic(endpoint: "getPlaylist", queryPairs: [("id", playlistId)])
        guard let plObj = sub["playlist"] as? [String: Any] else { return (nil, []) }
        let playlist = mapPlaylist(plObj)
        let songs = extractDictArray(plObj["entry"]).map { mapSong($0) }
        return (playlist, songs)
    }

    public func createPlaylist(name: String, songIds: [String]) async throws -> Playlist? {
        guard isConfigured else {
            return Playlist(id: UUID().uuidString, name: name, songCount: songIds.count, duration: 0)
        }
        var pairs: [(String, String)] = [("name", name)]
        for id in songIds {
            pairs.append(("songId", id))
        }
        let sub = try await requestSubsonic(endpoint: "createPlaylist", queryPairs: pairs)
        if let plObj = sub["playlist"] as? [String: Any] {
            return mapPlaylist(plObj)
        }
        return nil
    }

    public func deletePlaylist(playlistId: String) async throws {
        guard isConfigured else { return }
        _ = try await requestSubsonic(endpoint: "deletePlaylist", queryPairs: [("id", playlistId)])
    }

    // MARK: - Search

    public func search(query: String) async throws -> [Song] {
        let result = try await searchAll(query: query)
        return result.songs
    }

    public func searchAll(query: String) async throws -> (songs: [Song], albums: [Album], artists: [Artist]) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ([], [], []) }
        guard isConfigured else {
            let songs = fallbackSongs.filter {
                $0.title.localizedCaseInsensitiveContains(trimmed) ||
                $0.artist.localizedCaseInsensitiveContains(trimmed) ||
                ($0.genre ?? "").localizedCaseInsensitiveContains(trimmed)
            }
            let albums = fallbackAlbums.filter {
                $0.title.localizedCaseInsensitiveContains(trimmed) ||
                $0.artist.localizedCaseInsensitiveContains(trimmed)
            }
            let artists = fallbackArtists.filter {
                $0.name.localizedCaseInsensitiveContains(trimmed)
            }
            return (songs, albums, artists)
        }

        let sub = try await requestSubsonic(
            endpoint: "search3",
            queryPairs: [
                ("query", trimmed),
                ("songCount", "40"),
                ("albumCount", "20"),
                ("artistCount", "15")
            ]
        )
        guard let result = sub["searchResult3"] as? [String: Any] else { return ([], [], []) }
        let songs = extractDictArray(result["song"]).map { mapSong($0) }
        let albums = extractDictArray(result["album"]).map { mapAlbum($0) }
        let artists = extractDictArray(result["artist"]).map { mapArtist($0) }
        return (songs, albums, artists)
    }

    // MARK: - Lyrics (OpenSubsonic getLyricsBySongId + LRC + legacy getLyrics)

    public func getLyrics(song: Song) async -> SongLyrics? {
        guard isConfigured else {
            return demoLyrics(for: song)
        }

        var plainFallback: SongLyrics? = nil

        // 1. Try OpenSubsonic getLyricsBySongId
        if let sub = try? await requestSubsonic(endpoint: "getLyricsBySongId", queryPairs: [("id", song.id)]),
           let lyricsList = sub["lyricsList"] as? [String: Any] {
            let layers = extractDictArray(lyricsList["structuredLyrics"])
            let preferred = layers.first(where: {
                ($0["synced"] as? Bool ?? false) && (($0["kind"] as? String) ?? "main") == "main"
            }) ?? layers.first(where: {
                $0["synced"] as? Bool ?? false
            }) ?? layers.first

            if let layer = preferred {
                let rawLines = extractDictArray(layer["line"])
                let isSyncedFlag = layer["synced"] as? Bool ?? false
                let lang = layer["lang"] as? String

                var parsedLines: [LyricLine] = []
                var plainChunks: [String] = []

                for (idx, item) in rawLines.enumerated() {
                    let value = (item["value"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let startMs = (item["start"] as? Double) ?? (item["start"] as? Int).map(Double.init)
                    let endMs = (item["end"] as? Double) ?? (item["end"] as? Int).map(Double.init)

                    if let startMs = startMs {
                        parsedLines.append(LyricLine(
                            id: idx,
                            startTime: startMs / 1000.0,
                            endTime: endMs.map { $0 / 1000.0 },
                            text: value.isEmpty ? "♪" : value
                        ))
                    } else if !value.isEmpty {
                        parsedLines.append(LyricLine(id: idx, startTime: 0, text: value))
                    }
                    if !value.isEmpty {
                        plainChunks.append(value)
                    }
                }

                let hasTimestamps = isSyncedFlag || parsedLines.contains(where: { $0.startTime > 0 })
                if !parsedLines.isEmpty {
                    let plainText = plainChunks.joined(separator: "\n")
                    if !hasTimestamps, let lrcParsed = parseLRC(plainText), lrcParsed.isSynced {
                        return lrcParsed
                    }
                    let structured = SongLyrics(
                        isSynced: hasTimestamps,
                        lines: parsedLines,
                        plainText: plainText,
                        lang: lang,
                        source: "structured"
                    )
                    if structured.isSynced {
                        return structured
                    }
                    plainFallback = structured
                }
            }
        }

        // 2. Fallback to legacy Subsonic getLyrics
        if plainFallback == nil,
           let sub = try? await requestSubsonic(
            endpoint: "getLyrics",
            queryPairs: [("artist", song.artist), ("title", song.title)]
           ),
           let lyricsObj = sub["lyrics"] as? [String: Any],
           let value = lyricsObj["value"] as? String,
           !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if let lrc = parseLRC(value), lrc.isSynced {
                return lrc
            }
            let lines = value
                .components(separatedBy: .newlines)
                .enumerated()
                .map { LyricLine(id: $0.offset, startTime: 0, text: $0.element) }
            plainFallback = SongLyrics(isSynced: false, lines: lines, plainText: value, source: "plain")
        }

        // 3. Always query LRCLIB if we don't have synced lyrics yet — override plain lyrics with LRCLIB karaoke lyrics!
        if let lrclib = await ExternalIntegrationsService.shared.fetchLRCLIBLyrics(song: song) {
            if lrclib.isSynced {
                if plainFallback != nil {
                    DiagnosticLogger.log(.lyrics, "Overrode plain Navidrome lyrics with LRCLIB synced karaoke lyrics for '\(song.title)'")
                }
                return lrclib
            }
            return plainFallback ?? lrclib
        }

        return plainFallback
    }

    public func parseLRC(_ raw: String) -> SongLyrics? {
        return Self.parseLRCStatic(raw, source: "lrc")
    }

    public static func parseLRCStatic(_ raw: String, source: String = "lrc") -> SongLyrics? {
        let pattern = #"\[(\d{1,2}):(\d{2})(?:[\.:](\d{1,3}))?\]"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }

        var parsed: [LyricLine] = []
        var plainLines: [String] = []
        let rawLines = raw.components(separatedBy: .newlines)

        for rawLine in rawLines {
            let nsLine = rawLine as NSString
            let matches = regex.matches(in: rawLine, range: NSRange(location: 0, length: nsLine.length))
            guard !matches.isEmpty else { continue }

            var text = rawLine
            if let lastMatch = matches.last {
                let endLoc = lastMatch.range.location + lastMatch.range.length
                if endLoc <= nsLine.length {
                    text = nsLine.substring(from: endLoc).trimmingCharacters(in: .whitespaces)
                }
            }

            for match in matches {
                let mins = Double(nsLine.substring(with: match.range(at: 1))) ?? 0
                let secs = Double(nsLine.substring(with: match.range(at: 2))) ?? 0
                var subsec = 0.0
                if match.range(at: 3).location != NSNotFound {
                    let fracStr = nsLine.substring(with: match.range(at: 3))
                    let fracVal = Double(fracStr) ?? 0
                    subsec = fracStr.count == 3 ? fracVal / 1000.0 : fracVal / 100.0
                }
                let time = mins * 60.0 + secs + subsec
                let display = text.isEmpty ? "♪" : text
                parsed.append(LyricLine(id: parsed.count, startTime: time, text: display))
            }
            if !text.isEmpty {
                plainLines.append(text)
            }
        }

        guard !parsed.isEmpty else { return nil }
        let sorted = parsed.sorted { $0.startTime < $1.startTime }.enumerated().map {
            LyricLine(id: $0.offset, startTime: $0.element.startTime, text: $0.element.text)
        }
        return SongLyrics(
            isSynced: true,
            lines: sorted,
            plainText: plainLines.joined(separator: "\n"),
            source: source
        )
    }

    // MARK: - Navidrome Jukebox Control

    private func parseJukeboxState(from sub: [String: Any], containerKey: String) -> JukeboxState {
        let obj = (sub[containerKey] as? [String: Any]) ?? (sub["jukeboxStatus"] as? [String: Any]) ?? (sub["jukeboxPlaylist"] as? [String: Any]) ?? [:]
        let currentIndex = obj["currentIndex"] as? Int ?? -1
        let playing = obj["playing"] as? Bool ?? false
        let gain = (obj["gain"] as? Double) ?? (obj["gain"] as? Int).map(Double.init) ?? 0.8
        let position = (obj["position"] as? Double) ?? (obj["position"] as? Int).map(Double.init) ?? 0

        var entries: [Song]? = nil
        if obj["entry"] != nil {
            entries = extractDictArray(obj["entry"]).map { mapSong($0) }
        } else if containerKey == "jukeboxPlaylist" {
            entries = []
        }

        return JukeboxState(
            currentIndex: currentIndex,
            playing: playing,
            gain: gain,
            position: position,
            entries: entries
        )
    }

    public func jukeboxGet() async throws -> JukeboxState {
        let sub = try await requestSubsonic(endpoint: "jukeboxControl", queryPairs: [("action", "get")])
        return parseJukeboxState(from: sub, containerKey: "jukeboxPlaylist")
    }

    public func jukeboxStatus() async throws -> JukeboxState {
        let sub = try await requestSubsonic(endpoint: "jukeboxControl", queryPairs: [("action", "status")])
        return parseJukeboxState(from: sub, containerKey: "jukeboxStatus")
    }

    public func jukeboxStart() async throws -> JukeboxState {
        let sub = try await requestSubsonic(endpoint: "jukeboxControl", queryPairs: [("action", "start")])
        return parseJukeboxState(from: sub, containerKey: "jukeboxStatus")
    }

    public func jukeboxStop() async throws -> JukeboxState {
        let sub = try await requestSubsonic(endpoint: "jukeboxControl", queryPairs: [("action", "stop")])
        return parseJukeboxState(from: sub, containerKey: "jukeboxStatus")
    }

    public func jukeboxClear() async throws -> JukeboxState {
        let sub = try await requestSubsonic(endpoint: "jukeboxControl", queryPairs: [("action", "clear")])
        return parseJukeboxState(from: sub, containerKey: "jukeboxStatus")
    }

    public func jukeboxShuffle() async throws -> JukeboxState {
        let sub = try await requestSubsonic(endpoint: "jukeboxControl", queryPairs: [("action", "shuffle")])
        return parseJukeboxState(from: sub, containerKey: "jukeboxStatus")
    }

    public func jukeboxSet(songIds: [String]) async throws -> JukeboxState {
        // Cap URL query size safely to avoid HTTP 414 on large queues
        let cappedIds = Array(songIds.prefix(150))
        var pairs: [(String, String)] = [("action", "set")]
        for id in cappedIds {
            pairs.append(("id", id))
        }
        let sub = try await requestSubsonic(endpoint: "jukeboxControl", queryPairs: pairs)
        return parseJukeboxState(from: sub, containerKey: "jukeboxStatus")
    }

    public func jukeboxAdd(songIds: [String]) async throws -> JukeboxState {
        var pairs: [(String, String)] = [("action", "add")]
        for id in songIds {
            pairs.append(("id", id))
        }
        let sub = try await requestSubsonic(endpoint: "jukeboxControl", queryPairs: pairs)
        return parseJukeboxState(from: sub, containerKey: "jukeboxStatus")
    }

    public func jukeboxRemove(index: Int) async throws -> JukeboxState {
        let sub = try await requestSubsonic(
            endpoint: "jukeboxControl",
            queryPairs: [("action", "remove"), ("index", "\(index)")]
        )
        return parseJukeboxState(from: sub, containerKey: "jukeboxStatus")
    }

    public func jukeboxSkip(index: Int, offset: Int? = nil) async throws -> JukeboxState {
        var pairs: [(String, String)] = [("action", "skip"), ("index", "\(index)")]
        if let offset = offset, offset >= 0 {
            pairs.append(("offset", "\(offset)"))
        }
        let sub = try await requestSubsonic(endpoint: "jukeboxControl", queryPairs: pairs)
        return parseJukeboxState(from: sub, containerKey: "jukeboxStatus")
    }

    public func jukeboxSetGain(_ gain: Double) async throws -> JukeboxState {
        let clamped = max(0.0, min(1.0, gain))
        let formatted = String(format: "%.2f", clamped)
        let sub = try await requestSubsonic(
            endpoint: "jukeboxControl",
            queryPairs: [("action", "setGain"), ("gain", formatted)]
        )
        return parseJukeboxState(from: sub, containerKey: "jukeboxStatus")
    }

    // MARK: - Jukebox Parametric EQ

    public func getJukeboxEQ() async throws -> EQState {
        let sub = try await requestSubsonic(endpoint: "jukeboxEQ", queryPairs: [("action", "get")])
        return parseJukeboxEQ(from: sub)
    }

    public func setJukeboxEQ(_ state: EQState) async throws -> EQState {
        guard isConfigured else { throw SubsonicError.notConfigured }
        guard let url = buildUrl(endpoint: "jukeboxEQ", queryPairs: [("action", "set")]) else {
            throw SubsonicError.invalidURL
        }

        let payload: [String: Any] = [
            "enabled": state.enabled,
            "preamp": state.preamp,
            "activePreset": state.activePreset,
            "bands": state.bands.map { band in
                [
                    "id": band.id,
                    "enabled": band.enabled,
                    "type": band.type.rawValue,
                    "freq": band.freq,
                    "gain": band.gain,
                    "q": band.q
                ] as [String: Any]
            }
        ]

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await session.data(for: request)
        if let httpResponse = response as? HTTPURLResponse, !(200...299).contains(httpResponse.statusCode) {
            throw SubsonicError.httpError(httpResponse.statusCode)
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let subResponse = json["subsonic-response"] as? [String: Any] else {
            throw SubsonicError.decodingError("Missing subsonic-response")
        }
        if let status = subResponse["status"] as? String, status != "ok" {
            let errObj = subResponse["error"] as? [String: Any]
            let code = errObj?["code"] as? Int ?? 0
            let msg = errObj?["message"] as? String ?? "Unknown Subsonic error"
            throw SubsonicError.apiError(code: code, message: msg)
        }
        return parseJukeboxEQ(from: subResponse)
    }

    public func setJukeboxEQPreset(_ presetName: String) async throws -> EQState {
        let sub = try await requestSubsonic(
            endpoint: "jukeboxEQ",
            queryPairs: [("action", "setPreset"), ("preset", presetName)]
        )
        return parseJukeboxEQ(from: sub)
    }

    public func saveJukeboxEQPreset(_ presetName: String) async throws -> EQState {
        let sub = try await requestSubsonic(
            endpoint: "jukeboxEQ",
            queryPairs: [("action", "savePreset"), ("preset", presetName)]
        )
        return parseJukeboxEQ(from: sub)
    }

    public func deleteJukeboxEQPreset(_ presetName: String) async throws -> EQState {
        let sub = try await requestSubsonic(
            endpoint: "jukeboxEQ",
            queryPairs: [("action", "deletePreset"), ("preset", presetName)]
        )
        return parseJukeboxEQ(from: sub)
    }

    public func resetJukeboxEQ() async throws -> EQState {
        let sub = try await requestSubsonic(endpoint: "jukeboxEQ", queryPairs: [("action", "reset")])
        return parseJukeboxEQ(from: sub)
    }

    private func parseJukeboxEQ(from subResponse: [String: Any]) -> EQState {
        guard let eqDict = subResponse["jukeboxEQ"] as? [String: Any] else {
            return EQState()
        }
        let enabled = eqDict["enabled"] as? Bool ?? false
        let preamp = (eqDict["preamp"] as? NSNumber)?.doubleValue ?? 0
        let activePreset = eqDict["activePreset"] as? String ?? "Flat"
        let filter = eqDict["filter"] as? String ?? ""

        let bandDicts = extractDictArray(eqDict["bands"] ?? eqDict["band"])
        let bands: [EQBand] = bandDicts.enumerated().map { idx, d in
            let typeStr = d["type"] as? String ?? "peaking"
            return EQBand(
                id: (d["id"] as? NSNumber)?.intValue ?? (idx + 1),
                enabled: d["enabled"] as? Bool ?? true,
                type: EQFilterType(rawValue: typeStr) ?? .peaking,
                freq: (d["freq"] as? NSNumber)?.doubleValue ?? 1000,
                gain: (d["gain"] as? NSNumber)?.doubleValue ?? 0,
                q: (d["q"] as? NSNumber)?.doubleValue ?? 1.2
            )
        }

        let presetDicts = extractDictArray(eqDict["presets"] ?? eqDict["preset"])
        let presets: [EQPreset] = presetDicts.map { p in
            let pBands = extractDictArray(p["bands"] ?? p["band"]).enumerated().map { idx, d in
                let typeStr = d["type"] as? String ?? "peaking"
                return EQBand(
                    id: (d["id"] as? NSNumber)?.intValue ?? (idx + 1),
                    enabled: d["enabled"] as? Bool ?? true,
                    type: EQFilterType(rawValue: typeStr) ?? .peaking,
                    freq: (d["freq"] as? NSNumber)?.doubleValue ?? 1000,
                    gain: (d["gain"] as? NSNumber)?.doubleValue ?? 0,
                    q: (d["q"] as? NSNumber)?.doubleValue ?? 1.2
                )
            }
            return EQPreset(
                name: p["name"] as? String ?? "Preset",
                builtIn: p["builtIn"] as? Bool ?? false,
                preamp: (p["preamp"] as? NSNumber)?.doubleValue ?? 0,
                bands: pBands
            )
        }

        return EQState(
            enabled: enabled,
            preamp: preamp,
            activePreset: activePreset,
            filter: filter,
            bands: bands.isEmpty ? EQState.defaultBands : bands,
            presets: presets
        )
    }

    // MARK: - Stream & Cover Art URLs

    public func getStreamUrl(songId: String, quality: AudioQualityPreset? = nil) -> URL? {
        var pairs: [(String, String)] = [("id", songId)]
        if let q = quality, let format = q.subsonicFormat, let maxRate = q.maxBitRate {
            pairs.append(("format", format))
            pairs.append(("maxBitRate", "\(maxRate)"))
        }
        return buildUrl(endpoint: "stream", queryPairs: pairs)
    }

    public func getCoverArtUrl(coverArtId: String, size: Int = 600) -> URL? {
        return buildUrl(endpoint: "getCoverArt", extraParams: ["id": coverArtId, "size": "\(size)"])
    }

    // MARK: - Demo Fallback Library

    public var fallbackArtists: [Artist] {
        return [
            Artist(id: "art-1", name: "Celestial Echoes", albumCount: 1, coverArt: "https://picsum.photos/seed/alb1/400/400", starred: true),
            Artist(id: "art-2", name: "Aurora Synth", albumCount: 1, coverArt: "https://picsum.photos/seed/alb2/400/400"),
            Artist(id: "art-3", name: "Velvet Horizon", albumCount: 1, coverArt: "https://picsum.photos/seed/alb3/400/400")
        ]
    }

    public var fallbackGenres: [Genre] {
        return [
            Genre(name: "Synthwave", songCount: 3, albumCount: 1),
            Genre(name: "Lo-Fi Ambient", songCount: 1, albumCount: 1),
            Genre(name: "Dream Pop", songCount: 1, albumCount: 1)
        ]
    }

    public var fallbackPlaylists: [Playlist] {
        return [
            Playlist(id: "pl-1", name: "Night Drive Essentials", comment: "Demo playlist", songCount: 5, duration: 962, coverArt: "https://picsum.photos/seed/alb1/400/400", owner: "demo", isPublic: true)
        ]
    }

    public var fallbackAlbums: [Album] {
        return [
            Album(id: "alb-1", title: "Neon Constellations", artist: "Celestial Echoes", artistId: "art-1", coverArt: "https://picsum.photos/seed/alb1/400/400", songCount: 3, duration: 573, year: 2024, genre: "Synthwave", starred: true),
            Album(id: "alb-2", title: "Solar Winds", artist: "Aurora Synth", artistId: "art-2", coverArt: "https://picsum.photos/seed/alb2/400/400", songCount: 1, duration: 184, year: 2023, genre: "Lo-Fi Ambient"),
            Album(id: "alb-3", title: "Midnight Reverie", artist: "Velvet Horizon", artistId: "art-3", coverArt: "https://picsum.photos/seed/alb3/400/400", songCount: 1, duration: 205, year: 2024, genre: "Dream Pop")
        ]
    }

    public var fallbackSongs: [Song] {
        return [
            Song(id: "song-1", title: "Starlight Drift", artist: "Celestial Echoes", artistId: "art-1", album: "Neon Constellations", albumId: "alb-1", duration: 198, track: 1, year: 2024, genre: "Synthwave", coverArt: "https://picsum.photos/seed/alb1/400/400", streamUrl: URL(string: "https://cdn.freesound.org/previews/682/682052_11861866-lq.mp3"), suffix: "MP3", bitRate: 320, starred: true),
            Song(id: "song-2", title: "Cybernetic Dreams", artist: "Celestial Echoes", artistId: "art-1", album: "Neon Constellations", albumId: "alb-1", duration: 165, track: 2, year: 2024, genre: "Synthwave", coverArt: "https://picsum.photos/seed/alb1/400/400", streamUrl: URL(string: "https://cdn.freesound.org/previews/650/650843_12151124-lq.mp3"), suffix: "FLAC", bitRate: 1411),
            Song(id: "song-3", title: "Orbit Resonance", artist: "Celestial Echoes", artistId: "art-1", album: "Neon Constellations", albumId: "alb-1", duration: 210, track: 3, year: 2024, genre: "Synthwave", coverArt: "https://picsum.photos/seed/alb1/400/400", streamUrl: URL(string: "https://cdn.freesound.org/previews/625/625348_11861866-lq.mp3"), suffix: "FLAC", bitRate: 1411),
            Song(id: "song-4", title: "Golden Hour Dust", artist: "Aurora Synth", artistId: "art-2", album: "Solar Winds", albumId: "alb-2", duration: 184, track: 1, year: 2023, genre: "Lo-Fi Ambient", coverArt: "https://picsum.photos/seed/alb2/400/400", streamUrl: URL(string: "https://cdn.freesound.org/previews/587/587896_11861866-lq.mp3"), suffix: "MP3", bitRate: 320),
            Song(id: "song-5", title: "Twilight Glow", artist: "Velvet Horizon", artistId: "art-3", album: "Midnight Reverie", albumId: "alb-3", duration: 205, track: 1, year: 2024, genre: "Dream Pop", coverArt: "https://picsum.photos/seed/alb3/400/400", streamUrl: URL(string: "https://cdn.freesound.org/previews/563/563604_11861866-lq.mp3"), suffix: "AAC", bitRate: 256, starred: true)
        ]
    }

    private func demoLyrics(for song: Song) -> SongLyrics {
        let sample = """
        [00:01.00] \(song.title)
        [00:05.00] Drift across the midnight sky
        [00:10.00] Analog waves and neon light
        [00:16.00] Connect your Navidrome server in Settings
        [00:22.00] Synced LRC & OpenSubsonic lyrics appear right here
        """
        return parseLRC(sample) ?? SongLyrics(isSynced: false, lines: [], plainText: sample)
    }
}
