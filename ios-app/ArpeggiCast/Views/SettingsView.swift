import SwiftUI

public struct SettingsView: View {
    @EnvironmentObject var libraryVM: LibraryViewModel
    @EnvironmentObject var playerVM: PlayerViewModel

    @State private var serverUrl: String = ""
    @State private var username: String = ""
    @State private var password: String = ""
    @State private var relayHost: String = ""
    @State private var relayPort: String = "8080"
    @State private var pingStatus: String = ""
    @State private var isTesting: Bool = false

    public var body: some View {
        NavigationStack {
            Form {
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
                if success {
                    playerVM.jukeboxService.refreshFullState()
                }
            } catch {
                isTesting = false
                pingStatus = "✕ Connection failed: \(error.localizedDescription)"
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
