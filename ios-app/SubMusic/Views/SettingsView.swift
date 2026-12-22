import SwiftUI

public struct SettingsView: View {
    @EnvironmentObject var libraryVM: LibraryViewModel
    @EnvironmentObject var playerVM: PlayerViewModel
    @EnvironmentObject var cacheService: OfflineCacheService
    @EnvironmentObject var networkMonitor: NetworkMonitorService
    @EnvironmentObject var integrations: ExternalIntegrationsService
    @EnvironmentObject var logger: DiagnosticLogger
    @ObservedObject private var ytService = OpenTubeXYouTubeService.shared
    @ObservedObject private var ytAccount = YouTubeAccountService.shared

    @State private var serverUrl: String = ""
    @State private var username: String = ""
    @State private var password: String = ""
    @State private var pingStatus: String = ""
    @State private var isTesting: Bool = false

    @State private var lbTestStatus: String = ""
    @State private var amTestStatus: String = ""
    @State private var srvVolTestStatus: String = ""
    @State private var lastFmPassword: String = ""
    @State private var lastFmStatus: String = ""

    public var body: some View {
        NavigationStack {
            Form {
                serverSectionGroup
                playbackAndOfflineSectionGroup
                integrationsSectionGroup
                diagnosticsAndCastSectionGroup
                aboutSectionGroup
            }
            .navigationTitle("Settings")
            .safeAreaInset(edge: .bottom) {
                Color.clear.frame(height: playerVM.displayedSong != nil ? 80 : 12)
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    NavigationLink(destination: DiagnosticLogView()) {
                        Image(systemName: "ladybug.fill")
                            .foregroundColor(.pink)
                    }
                }
            }
            .onAppear {
                self.serverUrl = libraryVM.subsonicService.serverUrl
                self.username = libraryVM.subsonicService.username
                self.password = libraryVM.subsonicService.password
            }
        }
    }

    @ViewBuilder
    private var serverSectionGroup: some View {
        // 1. Navidrome Server
        Section(
            header: Text("Navidrome / OpenSubsonic Server"),
            footer: Text("Connect to your self-hosted Navidrome or Subsonic media server.")
        ) {
            TextField("Server URL (http://192.168.1.100:4533)", text: $serverUrl)
                .autocapitalization(.none)
                .disableAutocorrection(true)
                .keyboardType(.URL)

            TextField("Username", text: $username)
                .autocapitalization(.none)
                .disableAutocorrection(true)

            SecureField("Password / Token", text: $password)
        }

        if !pingStatus.isEmpty {
            Section {
                Text(pingStatus)
                    .font(.footnote)
                    .foregroundColor(pingStatus.contains("✓") ? .green : .red)
            }
        }

        Section {
            Button(action: testConnection) {
                HStack {
                    Text("Test Connection")
                    if isTesting {
                        Spacer()
                        ProgressView()
                    }
                }
            }

            Button(action: saveSettings) {
                Text("Save & Sync Library")
                    .fontWeight(.semibold)
                    .foregroundColor(.pink)
            }
        }
    }

    @ViewBuilder
    private var playbackAndOfflineSectionGroup: some View {
        // 2. Audio Quality (Wi-Fi vs Cellular)
        Section(
            header: Text("Audio Streaming Quality"),
            footer: Text("Current network: \(networkMonitor.connectionType.rawValue) • Using \(networkMonitor.activeQuality.displayName).")
        ) {
            Picker("Wi-Fi Quality", selection: $networkMonitor.wifiQuality) {
                ForEach(AudioQualityPreset.allCases) { preset in
                    Text(preset.displayName).tag(preset)
                }
            }

            Picker("Cellular Quality", selection: $networkMonitor.cellularQuality) {
                ForEach(AudioQualityPreset.allCases) { preset in
                    Text(preset.displayName).tag(preset)
                }
            }

            HStack {
                Text("Active Stream Profile")
                Spacer()
                Text("\(networkMonitor.connectionType.rawValue) • \(networkMonitor.activeQuality.shortLabel)")
                    .foregroundColor(.pink)
            }

            HStack {
                Text("Gapless Ring Buffer")
                Spacer()
                let mb = Double(playerVM.localPlayer.ringBufferBytes) / (1024.0 * 1024.0)
                Text("\(playerVM.localPlayer.bufferedSongIds.count) tracks (\(String(format: "%.1f MB", mb)))")
                    .foregroundColor(.cyan)
            }
        }

        Section(
            header: Text("OpenTubeX YouTube Streaming"),
            footer: Text("Streams YouTube video up to 4K (2160p) and Hi-Res audio in the background without requiring a YouTube Premium login.")
        ) {
            Picker("Default YouTube Quality", selection: $ytService.preferredQuality) {
                ForEach(YouTubeStreamQuality.allCases) { quality in
                    Text(quality.displayName).tag(quality)
                }
            }

            Toggle("Background & Lock-Screen Playback", isOn: $ytService.backgroundPlaybackEnabled)
                .tint(.pink)
        }

        Section(
            header: Text("YouTube Account (OAuth 2.0)"),
            footer: Text("Optional: Sign in with Google (youtube.readonly & youtube scopes) to sync existing YouTube playlists, create new ones, and like tracks.")
        ) {
            TextField("Google iOS OAuth Client ID", text: $ytAccount.oauthClientId)
                .autocapitalization(.none)
                .disableAutocorrection(true)

            if ytAccount.isSignedIn {
                HStack {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                    Text(ytAccount.accountName ?? "Signed in to YouTube")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("\(ytAccount.playlists.count) playlists")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Button("Refresh YouTube Playlists") {
                    Task { await ytAccount.refreshProfileAndPlaylists() }
                }

                Button("Sign Out of YouTube", role: .destructive) {
                    ytAccount.signOut()
                }
            } else {
                Button("Sign in with Google") {
                    Task { try? await ytAccount.signIn() }
                }
                .foregroundColor(.pink)
                .fontWeight(.semibold)
            }

            if let err = ytAccount.lastError {
                Text(err)
                    .font(.caption)
                    .foregroundColor(.red)
            }
        }

        // 3. Offline Caching & Downloads
        Section(
            header: Text("Offline Caching & Downloads"),
            footer: Text("Auto-cache keeps your most recently played songs locally. Explicitly downloaded tracks are never auto-evicted.")
        ) {
            Picker("Auto-Cache Recent Plays", selection: $cacheService.autoCacheLimit) {
                Text("Off").tag(0)
                Text("Last 5 songs").tag(5)
                Text("Last 10 songs").tag(10)
                Text("Last 25 songs").tag(25)
                Text("Last 50 songs").tag(50)
                Text("Last 100 songs").tag(100)
            }

            HStack {
                Text("Downloaded / Auto-Cached")
                Spacer()
                Text("\(cacheService.downloadedTracks.count) / \(cacheService.autoCachedTracks.count) (\(cacheService.formattedTotalSize))")
                    .foregroundColor(.secondary)
            }

            Button("Clear Auto-Cache") {
                cacheService.clearAutoCache()
            }
            .foregroundColor(.orange)

            Button("Clear All Offline Downloads") {
                cacheService.clearAllDownloads()
            }
            .foregroundColor(.red)
        }
    }

    @ViewBuilder
    private var integrationsSectionGroup: some View {
        // 4. Lyrics, Metadata & Artwork (LRCLIB + MusicBrainz + Fanart.tv)
        Section(
            header: Text("Lyrics, Metadata & Artwork"),
            footer: Text("LRCLIB fetches synced lyrics. MusicBrainz enriches track credits & Auto Mix tags. Fanart.tv (free key at fanart.tv) loads HD artist backdrops and logos.")
        ) {
            Toggle("Auto-Fetch Lyrics from LRCLIB", isOn: $integrations.lrclibEnabled)
            Toggle("MusicBrainz Metadata & Auto Mix", isOn: $integrations.musicBrainzEnabled)
            Toggle("Fanart.tv Artist Artwork", isOn: $integrations.fanartEnabled)
            SecureField("Fanart.tv Personal API Key", text: $integrations.fanartApiKey)
                .autocapitalization(.none)
                .disableAutocorrection(true)
        }

        // 4b. AudioMuse-AI (Self-Hosted Sonic Analysis)
        Section(
            header: Text("AudioMuse-AI (Sonic Analysis)"),
            footer: Text("Connect your self-hosted AudioMuse-AI server for CLAP text playlists, Sonic Paths & AI Clusters, or enable cassette-navidrome / Navidrome OpenSubsonic sonic plugins.")
        ) {
            Toggle("Enable AudioMuse-AI Server", isOn: $integrations.audioMuseEnabled)
            if integrations.audioMuseEnabled {
                TextField("AudioMuse-AI URL (http://192.168.1.100:8000)", text: $integrations.audioMuseUrl)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                    .keyboardType(.URL)

                TextField("Username (Optional)", text: $integrations.audioMuseUsername)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)

                SecureField("Password (Optional)", text: $integrations.audioMusePassword)

                Button("Test AudioMuse-AI Connection") {
                    Task {
                        let res = await integrations.testAudioMuseConnection()
                        amTestStatus = res.message
                    }
                }

                if !amTestStatus.isEmpty {
                    Text(amTestStatus)
                        .font(.footnote)
                        .foregroundColor(amTestStatus.contains("✓") ? .green : .red)
                }
            }

            Toggle("Navidrome OpenSubsonic Sonic Plugin", isOn: $integrations.audioMuseOpenSubsonicEnabled)
        }

        // 4c. Server / DAC Hardware Volume Control
        Section(
            header: Text("Server / DAC Volume Control"),
            footer: Text("When casting to Navidrome Server Jukebox, control your Windows PC / connected USB DAC master volume via Arpeggi Connect (server.js) instead of software player gain. Leave URL blank to auto-detect port 8080 on your Navidrome host.")
        ) {
            Toggle("Control PC / DAC Volume in Jukebox", isOn: $integrations.serverVolumeEnabled)
            if integrations.serverVolumeEnabled {
                TextField("PC Companion URL (http://192.168.1.50:8080)", text: $integrations.serverVolumeUrl)
                    .autocapitalization(.none)
                    .disableAutocorrection(true)
                    .keyboardType(.URL)

                Button("Test PC / DAC Volume") {
                    Task {
                        let res = await integrations.testServerVolumeConnection(navidromeUrl: libraryVM.subsonicService.serverUrl)
                        srvVolTestStatus = res.message
                    }
                }

                if !srvVolTestStatus.isEmpty {
                    Text(srvVolTestStatus)
                        .font(.footnote)
                        .foregroundColor(srvVolTestStatus.contains("✓") ? .green : .red)
                }
            }
        }

        // 5. ListenBrainz
        Section(
            header: Text("ListenBrainz"),
            footer: Text("Find your user token at listenbrainz.org/settings/. Sends playing_now and listens with MusicBrainz IDs.")
        ) {
            Toggle("Enable ListenBrainz Scrobbling", isOn: $integrations.listenBrainzEnabled)
            SecureField("ListenBrainz User Token", text: $integrations.listenBrainzToken)
                .autocapitalization(.none)
                .disableAutocorrection(true)

            Button("Verify ListenBrainz Token") {
                Task {
                    let res = await integrations.validateListenBrainzToken(integrations.listenBrainzToken)
                    lbTestStatus = res.message
                }
            }

            if !lbTestStatus.isEmpty {
                Text(lbTestStatus)
                    .font(.footnote)
                    .foregroundColor(lbTestStatus.contains("✓") ? .green : .red)
            }
        }

        // 6. Last.fm
        Section(
            header: Text("Last.fm"),
            footer: Text("Enter your Last.fm API Key & Secret (last.fm/api/account/create) and sign in to scrobble and enhance Song Radio suggestions.")
        ) {
            Toggle("Enable Last.fm Scrobbling", isOn: $integrations.lastFmEnabled)
            TextField("Last.fm API Key", text: $integrations.lastFmApiKey)
                .autocapitalization(.none)
                .disableAutocorrection(true)
            SecureField("Last.fm API Secret", text: $integrations.lastFmApiSecret)
                .autocapitalization(.none)
                .disableAutocorrection(true)
            TextField("Last.fm Username", text: $integrations.lastFmUsername)
                .autocapitalization(.none)
                .disableAutocorrection(true)
            SecureField("Last.fm Password (for sign-in)", text: $lastFmPassword)

            Button("Sign In to Last.fm") {
                Task {
                    let res = await integrations.authenticateLastFm(
                        username: integrations.lastFmUsername,
                        password: lastFmPassword
                    )
                    lastFmStatus = res.message
                    if res.success {
                        lastFmPassword = ""
                    }
                }
            }

            if !integrations.lastFmSessionKey.isEmpty {
                HStack {
                    Text("Session Status")
                    Spacer()
                    Text("Signed in (\(integrations.lastFmUsername))")
                        .foregroundColor(.green)
                }
            }

            if !lastFmStatus.isEmpty {
                Text(lastFmStatus)
                    .font(.footnote)
                    .foregroundColor(lastFmStatus.contains("✓") ? .green : .red)
            }
        }
    }

    @ViewBuilder
    private var diagnosticsAndCastSectionGroup: some View {
        // 7. Navidrome Jukebox
        Section(
            header: Text("Navidrome Jukebox (Server Audio)"),
            footer: Text("Requires Navidrome Jukebox enabled (ND_JUKEBOX_ENABLED=true) and Jukebox permission on your user account.")
        ) {
            HStack {
                Text("Jukebox Status")
                Spacer()
                if playerVM.jukeboxService.isAvailable {
                    Text(playerVM.jukeboxService.isPlaying ? "Playing" : "Connected")
                        .foregroundColor(.green)
                } else {
                    Text("Unavailable")
                        .foregroundColor(.orange)
                }
            }

            HStack {
                Text("Server Queue")
                Spacer()
                Text("\(playerVM.jukeboxService.queue.count) tracks")
                    .foregroundColor(.secondary)
            }

            if let err = playerVM.jukeboxService.lastError {
                Text(err)
                    .font(.caption)
                    .foregroundColor(.orange)
            }

            Button("Refresh Jukebox Status") {
                playerVM.jukeboxService.refreshFullState()
            }
        }

        // 8. Diagnostics & Debug Logs
        Section(header: Text("Diagnostics")) {
            NavigationLink(destination: DiagnosticLogView()) {
                HStack {
                    Label("Debug & Diagnostic Logs", systemImage: "ladybug.fill")
                    Spacer()
                    let errCount = logger.entries.filter { $0.category == .error }.count
                    if errCount > 0 {
                        Text("\(errCount) errors")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.red)
                    } else {
                        Text("\(logger.entries.count) events")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var aboutSectionGroup: some View {
        // 10. About
        Section(header: Text("About")) {
            HStack {
                Text("App Name")
                Spacer()
                Text("SubMusic")
                    .foregroundColor(.secondary)
            }

            HStack {
                Text("Version")
                Spacer()
                Text(appVersionLabel)
                    .foregroundColor(.secondary)
            }

            HStack {
                Text("Developer")
                Spacer()
                Text("Kyaw Zin Latt")
                    .foregroundColor(.secondary)
            }

            if let githubURL = URL(string: "https://github.com/silentpacketkzl") {
                Link(destination: githubURL) {
                    HStack {
                        Text("GitHub")
                            .foregroundColor(.primary)
                        Spacer()
                        HStack(spacing: 4) {
                            Text("github.com/silentpacketkzl")
                            Image(systemName: "arrow.up.right.square")
                                .font(.caption)
                        }
                        .foregroundColor(.pink)
                    }
                }
            }

            if let repoURL = URL(string: "https://github.com/silentpacketkzl/subsonic_cast") {
                Link(destination: repoURL) {
                    HStack {
                        Text("Source Code")
                            .foregroundColor(.primary)
                        Spacer()
                        HStack(spacing: 4) {
                            Text("subsonic_cast")
                            Image(systemName: "arrow.up.right.square")
                                .font(.caption)
                        }
                        .foregroundColor(.pink)
                    }
                }
            }
        }
    }

    private func testConnection() {
        guard !serverUrl.isEmpty, !username.isEmpty else {
            pingStatus = "Please enter Server URL and Username."
            return
        }

        isTesting = true
        pingStatus = "Testing connection..."

        libraryVM.subsonicService.saveCredentials(serverUrl: serverUrl, username: username, password: password)

        Task {
            do {
                let success = try await libraryVM.subsonicService.ping()
                isTesting = false
                pingStatus = success ? "✓ Successfully connected to Navidrome!" : "✕ Server replied with an error."
                DiagnosticLogger.log(.network, "Navidrome ping \(success ? "succeeded" : "failed")")
                if success {
                    playerVM.jukeboxService.refreshFullState()
                }
            } catch {
                isTesting = false
                pingStatus = "✕ Connection failed: \(error.localizedDescription)"
                DiagnosticLogger.log(.error, "Navidrome ping failed: \(error.localizedDescription)")
            }
        }
    }

    private var appVersionLabel: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.1.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "3"
        return "\(short) (\(build))"
    }

    private func saveSettings() {
        libraryVM.subsonicService.saveCredentials(serverUrl: serverUrl, username: username, password: password)
        libraryVM.loadInitialData()
        playerVM.reconnectServicesAfterSettingsChange()
        pingStatus = "✓ Settings saved! Syncing library & Jukebox..."
    }
}
