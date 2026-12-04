import SwiftUI

public struct SettingsView: View {
    @EnvironmentObject var libraryVM: LibraryViewModel
    @EnvironmentObject var playerVM: PlayerViewModel
    @EnvironmentObject var cacheService: OfflineCacheService
    @EnvironmentObject var networkMonitor: NetworkMonitorService
    @EnvironmentObject var integrations: ExternalIntegrationsService
    @EnvironmentObject var logger: DiagnosticLogger

    @State private var serverUrl: String = ""
    @State private var username: String = ""
    @State private var password: String = ""
    @State private var relayHost: String = ""
    @State private var relayPort: String = "8080"
    @State private var pingStatus: String = ""
    @State private var isTesting: Bool = false

    @State private var lbTestStatus: String = ""
    @State private var lastFmPassword: String = ""
    @State private var lastFmStatus: String = ""

    public var body: some View {
        NavigationStack {
            Form {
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

                // 4. Lyrics & Metadata (LRCLIB + MusicBrainz)
                Section(
                    header: Text("Lyrics & Metadata"),
                    footer: Text("LRCLIB automatically fetches synced LRC lyrics when Navidrome has none. MusicBrainz enriches track credits and MBIDs.")
                ) {
                    Toggle("Auto-Fetch Lyrics from LRCLIB", isOn: $integrations.lrclibEnabled)
                    Toggle("MusicBrainz Metadata Enrichment", isOn: $integrations.musicBrainzEnabled)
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

                // 8. PC Speaker Relay
                Section(
                    header: Text("PC Speaker Cast Relay (Optional)"),
                    footer: Text("Used only when casting to Windows/Mac speakers running server.js.")
                ) {
                    TextField("Relay Host / IP", text: $relayHost)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)

                    TextField("Relay Port (8080)", text: $relayPort)
                        .keyboardType(.numberPad)

                    HStack {
                        Text("Relay Connection")
                        Spacer()
                        Text(playerVM.castService.isConnected ? "Connected" : "Offline")
                            .foregroundColor(playerVM.castService.isConnected ? .cyan : .secondary)
                    }
                }

                // 9. Diagnostics & Debug Logs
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
            .navigationTitle("Settings")
            .onAppear {
                self.serverUrl = libraryVM.subsonicService.serverUrl
                self.username = libraryVM.subsonicService.username
                self.password = libraryVM.subsonicService.password
                self.relayHost = libraryVM.subsonicService.relayHost
                self.relayPort = String(libraryVM.subsonicService.relayPort)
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

    private func saveSettings() {
        libraryVM.subsonicService.saveCredentials(serverUrl: serverUrl, username: username, password: password)
        libraryVM.subsonicService.saveRelayConfig(host: relayHost, port: Int(relayPort) ?? 8080)
        libraryVM.loadInitialData()
        playerVM.reconnectServicesAfterSettingsChange()
        pingStatus = "✓ Settings saved! Syncing library & Jukebox..."
    }
}
