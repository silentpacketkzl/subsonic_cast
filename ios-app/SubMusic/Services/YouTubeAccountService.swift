import Foundation
import AuthenticationServices
import CryptoKit
import Security
import UIKit

public struct YouTubePlaylist: Identifiable, Hashable {
    public let id: String
    public let title: String
    public let description: String
    public let itemCount: Int
    public let thumbnailURL: String?
    public let privacyStatus: String
}

public enum YouTubeAccountError: LocalizedError {
    case missingClientId
    case cancelled
    case missingAuthCode
    case tokenExchangeFailed(String)
    case notSignedIn
    case apiError(String)

    public var errorDescription: String? {
        switch self {
        case .missingClientId:
            return "Configure your Google OAuth iOS Client ID in Settings → YouTube Account before signing in."
        case .cancelled:
            return "Sign-in was cancelled."
        case .missingAuthCode:
            return "Google did not return an authorization code."
        case .tokenExchangeFailed(let msg):
            return "Token exchange failed: \(msg)"
        case .notSignedIn:
            return "Please sign in with your Google account first."
        case .apiError(let msg):
            return msg
        }
    }
}

@MainActor
public final class YouTubeAccountService: NSObject, ObservableObject {
    public static let shared = YouTubeAccountService()

    @Published public var isSignedIn: Bool = false
    @Published public var accountName: String? = nil
    @Published public var accountAvatarURL: String? = nil
    @Published public var playlists: [YouTubePlaylist] = []
    @Published public var isLoadingPlaylists: Bool = false
    @Published public var lastError: String? = nil

    @Published public var oauthClientId: String {
        didSet {
            UserDefaults.standard.set(oauthClientId.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "ytOAuthClientId")
        }
    }

    private let scopes = [
        "https://www.googleapis.com/auth/youtube.readonly",
        "https://www.googleapis.com/auth/youtube"
    ]

    private var authSession: ASWebAuthenticationSession?
    private let keychainService = "com.submusic.youtube.oauth"

    private override init() {
        self.oauthClientId = UserDefaults.standard.string(forKey: "ytOAuthClientId") ?? ""
        super.init()
        if let _ = loadKeychainString(account: "access_token") {
            self.isSignedIn = true
            self.accountName = UserDefaults.standard.string(forKey: "ytAccountName")
            self.accountAvatarURL = UserDefaults.standard.string(forKey: "ytAccountAvatar")
            Task {
                await refreshProfileAndPlaylists()
            }
        }
    }

    public var redirectURI: String {
        let trimmed = oauthClientId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let prefix = trimmed.replacingOccurrences(of: ".apps.googleusercontent.com", with: "")
        return "com.googleusercontent.apps.\(prefix):/oauth2redirect/google"
    }

    public var callbackURLScheme: String {
        let trimmed = oauthClientId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let prefix = trimmed.replacingOccurrences(of: ".apps.googleusercontent.com", with: "")
        return "com.googleusercontent.apps.\(prefix)"
    }

    // MARK: - Google OAuth 2.0 (PKCE S256)

    public func signIn() async throws {
        let clientId = oauthClientId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clientId.isEmpty else {
            lastError = YouTubeAccountError.missingClientId.localizedDescription
            throw YouTubeAccountError.missingClientId
        }

        lastError = nil
        let codeVerifier = generateCodeVerifier()
        let codeChallenge = generateCodeChallenge(from: codeVerifier)
        let state = UUID().uuidString

        var comps = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        comps.queryItems = [
            URLQueryItem(name: "client_id", value: clientId),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: scopes.joined(separator: " ")),
            URLQueryItem(name: "code_challenge", value: codeChallenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "consent"),
            URLQueryItem(name: "state", value: state)
        ]

        guard let authURL = comps.url else { throw YouTubeAccountError.missingAuthCode }

        let callbackURL: URL = try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(
                url: authURL,
                callbackURLScheme: callbackURLScheme
            ) { url, error in
                if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
                    continuation.resume(throwing: YouTubeAccountError.cancelled)
                    return
                }
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let url = url else {
                    continuation.resume(throwing: YouTubeAccountError.missingAuthCode)
                    return
                }
                continuation.resume(returning: url)
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.authSession = session
            session.start()
        }

        guard let callbackComps = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false),
              let code = callbackComps.queryItems?.first(where: { $0.name == "code" })?.value else {
            throw YouTubeAccountError.missingAuthCode
        }

        try await exchangeCodeForTokens(code: code, codeVerifier: codeVerifier, clientId: clientId)
        self.isSignedIn = true
        await refreshProfileAndPlaylists()
    }

    public func signOut() {
        deleteKeychainString(account: "access_token")
        deleteKeychainString(account: "refresh_token")
        UserDefaults.standard.removeObject(forKey: "ytTokenExpiry")
        UserDefaults.standard.removeObject(forKey: "ytAccountName")
        UserDefaults.standard.removeObject(forKey: "ytAccountAvatar")
        isSignedIn = false
        accountName = nil
        accountAvatarURL = nil
        playlists = []
        lastError = nil
    }

    private func exchangeCodeForTokens(code: String, codeVerifier: String, clientId: String) async throws {
        guard let url = URL(string: "https://oauth2.googleapis.com/token") else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")

        var bodyComps = URLComponents()
        bodyComps.queryItems = [
            URLQueryItem(name: "client_id", value: clientId),
            URLQueryItem(name: "code", value: code),
            URLQueryItem(name: "code_verifier", value: codeVerifier),
            URLQueryItem(name: "grant_type", value: "authorization_code"),
            URLQueryItem(name: "redirect_uri", value: redirectURI)
        ]
        req.httpBody = bodyComps.query?.data(using: .utf8)

        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let accessToken = json["access_token"] as? String else {
            let errText = String(data: data, encoding: .utf8) ?? "Unknown error"
            throw YouTubeAccountError.tokenExchangeFailed(errText)
        }

        saveKeychainString(accessToken, account: "access_token")
        if let refresh = json["refresh_token"] as? String {
            saveKeychainString(refresh, account: "refresh_token")
        }
        let expiresIn = (json["expires_in"] as? Double) ?? 3500
        UserDefaults.standard.set(Date().timeIntervalSince1970 + expiresIn - 60, forKey: "ytTokenExpiry")
    }

    private func validAccessToken() async throws -> String {
        guard isSignedIn else { throw YouTubeAccountError.notSignedIn }
        let expiry = UserDefaults.standard.double(forKey: "ytTokenExpiry")
        if Date().timeIntervalSince1970 < expiry,
           let token = loadKeychainString(account: "access_token"), !token.isEmpty {
            return token
        }

        guard let refreshToken = loadKeychainString(account: "refresh_token"), !refreshToken.isEmpty else {
            if let existing = loadKeychainString(account: "access_token"), !existing.isEmpty {
                return existing
            }
            throw YouTubeAccountError.notSignedIn
        }

        let clientId = oauthClientId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clientId.isEmpty, let url = URL(string: "https://oauth2.googleapis.com/token") else {
            throw YouTubeAccountError.missingClientId
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var bodyComps = URLComponents()
        bodyComps.queryItems = [
            URLQueryItem(name: "client_id", value: clientId),
            URLQueryItem(name: "refresh_token", value: refreshToken),
            URLQueryItem(name: "grant_type", value: "refresh_token")
        ]
        req.httpBody = bodyComps.query?.data(using: .utf8)

        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let newToken = json["access_token"] as? String else {
            throw YouTubeAccountError.notSignedIn
        }

        saveKeychainString(newToken, account: "access_token")
        let expiresIn = (json["expires_in"] as? Double) ?? 3500
        UserDefaults.standard.set(Date().timeIntervalSince1970 + expiresIn - 60, forKey: "ytTokenExpiry")
        return newToken
    }

    // MARK: - YouTube Data API v3: Channel, Playlists, Playlist Items, Likes, Comments

    public func refreshProfileAndPlaylists() async {
        guard isSignedIn else { return }
        await fetchChannelProfile()
        await fetchPlaylists()
    }

    private func fetchChannelProfile() async {
        guard let token = try? await validAccessToken(),
              let url = URL(string: "https://www.googleapis.com/youtube/v3/channels?part=snippet&mine=true") else { return }
        var req = URLRequest(url: url)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        guard let (data, response) = try? await URLSession.shared.data(for: req),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = json["items"] as? [[String: Any]],
              let snippet = items.first?["snippet"] as? [String: Any] else { return }

        let name = snippet["title"] as? String
        let avatar = ((snippet["thumbnails"] as? [String: Any])?["default"] as? [String: Any])?["url"] as? String
        self.accountName = name
        self.accountAvatarURL = avatar
        UserDefaults.standard.set(name, forKey: "ytAccountName")
        UserDefaults.standard.set(avatar, forKey: "ytAccountAvatar")
    }

    public func fetchPlaylists() async {
        guard isSignedIn else { return }
        isLoadingPlaylists = true
        lastError = nil
        defer { isLoadingPlaylists = false }

        do {
            let token = try await validAccessToken()
            guard let url = URL(string: "https://www.googleapis.com/youtube/v3/playlists?part=snippet,contentDetails,status&mine=true&maxResults=50") else { return }
            var req = URLRequest(url: url)
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw YouTubeAccountError.apiError("Failed to fetch YouTube playlists.")
            }

            let items = json["items"] as? [[String: Any]] ?? []
            self.playlists = items.compactMap { item in
                guard let id = item["id"] as? String,
                      let snippet = item["snippet"] as? [String: Any] else { return nil }
                let title = snippet["title"] as? String ?? "Untitled Playlist"
                let desc = snippet["description"] as? String ?? ""
                let thumbs = snippet["thumbnails"] as? [String: Any]
                let thumbURL = ((thumbs?["high"] as? [String: Any])?["url"] as? String)
                    ?? ((thumbs?["medium"] as? [String: Any])?["url"] as? String)
                    ?? ((thumbs?["default"] as? [String: Any])?["url"] as? String)
                let count = (item["contentDetails"] as? [String: Any])?["itemCount"] as? Int ?? 0
                let privacy = (item["status"] as? [String: Any])?["privacyStatus"] as? String ?? "private"
                return YouTubePlaylist(
                    id: id,
                    title: title,
                    description: desc,
                    itemCount: count,
                    thumbnailURL: thumbURL,
                    privacyStatus: privacy
                )
            }
        } catch {
            self.lastError = error.localizedDescription
        }
    }

    public func fetchPlaylistVideos(playlistId: String) async throws -> [YouTubeMediaItem] {
        let token = try await validAccessToken()
        var comps = URLComponents(string: "https://www.googleapis.com/youtube/v3/playlistItems")!
        comps.queryItems = [
            URLQueryItem(name: "part", value: "snippet,contentDetails"),
            URLQueryItem(name: "playlistId", value: playlistId),
            URLQueryItem(name: "maxResults", value: "50")
        ]
        guard let url = comps.url else { return [] }

        var req = URLRequest(url: url)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw YouTubeAccountError.apiError("Failed to load playlist items.")
        }

        let items = json["items"] as? [[String: Any]] ?? []
        return items.compactMap { item in
            guard let snippet = item["snippet"] as? [String: Any],
                  let resourceId = snippet["resourceId"] as? [String: Any],
                  let videoId = resourceId["videoId"] as? String, !videoId.isEmpty else { return nil }
            let title = snippet["title"] as? String ?? "Untitled Video"
            let author = (snippet["videoOwnerChannelTitle"] as? String)
                ?? (snippet["channelTitle"] as? String)
                ?? "YouTube"
            let thumbs = snippet["thumbnails"] as? [String: Any]
            let thumb = ((thumbs?["high"] as? [String: Any])?["url"] as? String)
                ?? ((thumbs?["medium"] as? [String: Any])?["url"] as? String)
                ?? "https://i.ytimg.com/vi/\(videoId)/hqdefault.jpg"
            return YouTubeMediaItem(
                videoId: videoId,
                title: title,
                author: author,
                durationSeconds: 0,
                thumbnailURL: thumb
            )
        }
    }

    public func createPlaylist(title: String, description: String = "", privacyStatus: String = "private") async throws -> YouTubePlaylist {
        let token = try await validAccessToken()
        guard let url = URL(string: "https://www.googleapis.com/youtube/v3/playlists?part=snippet,status") else {
            throw YouTubeAccountError.apiError("Invalid endpoint.")
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let payload: [String: Any] = [
            "snippet": [
                "title": title.trimmingCharacters(in: .whitespacesAndNewlines),
                "description": description
            ],
            "status": [
                "privacyStatus": privacyStatus
            ]
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (data, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = json["id"] as? String else {
            throw YouTubeAccountError.apiError("Could not create YouTube playlist.")
        }

        let created = YouTubePlaylist(
            id: id,
            title: title,
            description: description,
            itemCount: 0,
            thumbnailURL: nil,
            privacyStatus: privacyStatus
        )
        playlists.insert(created, at: 0)
        return created
    }

    public func addVideoToPlaylist(videoId: String, playlistId: String) async throws {
        let token = try await validAccessToken()
        guard let url = URL(string: "https://www.googleapis.com/youtube/v3/playlistItems?part=snippet") else {
            throw YouTubeAccountError.apiError("Invalid endpoint.")
        }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let payload: [String: Any] = [
            "snippet": [
                "playlistId": playlistId,
                "resourceId": [
                    "kind": "youtube#video",
                    "videoId": videoId
                ]
            ]
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: payload)

        let (_, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw YouTubeAccountError.apiError("Could not add track to playlist.")
        }
        await fetchPlaylists()
    }

    public func rateVideo(videoId: String, like: Bool) async throws {
        let token = try await validAccessToken()
        var comps = URLComponents(string: "https://www.googleapis.com/youtube/v3/videos/rate")!
        comps.queryItems = [
            URLQueryItem(name: "id", value: videoId),
            URLQueryItem(name: "rating", value: like ? "like" : "none")
        ]
        guard let url = comps.url else { return }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (_, response) = try await URLSession.shared.data(for: req)
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw YouTubeAccountError.apiError("Could not update like status.")
        }
    }

    public func fetchVideoComments(videoId: String) async -> [YouTubeComment] {
        guard isSignedIn, let token = try? await validAccessToken() else { return [] }
        var comps = URLComponents(string: "https://www.googleapis.com/youtube/v3/commentThreads")!
        comps.queryItems = [
            URLQueryItem(name: "part", value: "snippet"),
            URLQueryItem(name: "videoId", value: videoId),
            URLQueryItem(name: "maxResults", value: "25"),
            URLQueryItem(name: "order", value: "relevance")
        ]
        guard let url = comps.url else { return [] }
        var req = URLRequest(url: url)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")

        guard let (data, response) = try? await URLSession.shared.data(for: req),
              let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = json["items"] as? [[String: Any]] else {
            return []
        }

        return items.compactMap { item in
            guard let id = item["id"] as? String,
                  let top = (item["snippet"] as? [String: Any])?["topLevelComment"] as? [String: Any],
                  let snippet = top["snippet"] as? [String: Any],
                  let text = snippet["textOriginal"] as? String else { return nil }
            let author = snippet["authorDisplayName"] as? String ?? "YouTube User"
            let likes = snippet["likeCount"] as? Int ?? 0
            let published = snippet["publishedAt"] as? String
            return YouTubeComment(
                id: id,
                author: author,
                text: text,
                likeCount: likes > 0 ? "\(likes)" : nil,
                publishedText: published.map { String($0.prefix(10)) }
            )
        }
    }

    // MARK: - PKCE & Keychain Helpers

    private func generateCodeVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private func generateCodeChallenge(from verifier: String) -> String {
        let digest = SHA256.hash(data: Data(verifier.utf8))
        return Data(digest).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private func saveKeychainString(_ value: String, account: String) {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        var attrs = query
        attrs[kSecValueData as String] = data
        SecItemAdd(attrs as CFDictionary, nil)
    }

    private func loadKeychainString(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private func deleteKeychainString(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

extension YouTubeAccountService: ASWebAuthenticationPresentationContextProviding {
    public func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow } ?? ASPresentationAnchor()
    }
}
