import SwiftUI

/// Unified YouTube Music Hub (accessible from Home / Listen Now).
/// No fragmented quality tabs — stream quality is controlled inside the Now Playing popover menu.
public struct YouTubeView: View {
    @EnvironmentObject var playerVM: PlayerViewModel
    @ObservedObject private var ytService = OpenTubeXYouTubeService.shared
    @ObservedObject private var ytAccount = YouTubeAccountService.shared

    @State private var query: String = ""
    @State private var results: [YouTubeMediaItem] = []
    @State private var searchError: String? = nil
    @State private var isCreatePlaylistPresented: Bool = false
    @State private var newPlaylistTitle: String = ""
    @State private var newPlaylistDescription: String = ""
    @State private var newPlaylistPrivacy: String = "private"
    @State private var playlistToAddVideo: YouTubeMediaItem? = nil

    public init() {}

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Account & Playlists Banner
                accountBanner

                if let err = searchError ?? playerVM.youtubePlaybackError ?? ytAccount.lastError {
                    Text(err)
                        .font(.footnote)
                        .foregroundColor(.red)
                        .padding(.horizontal)
                }

                if ytService.isSearching || playerVM.isResolvingYouTubeStream {
                    HStack(spacing: 8) {
                        ProgressView().tint(.pink)
                        Text(playerVM.isResolvingYouTubeStream ? "Loading YouTube stream..." : "Searching YouTube Music...")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .padding(.horizontal)
                }

                // Search Results (unified view)
                if !results.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Results")
                            .font(.title3.bold())
                            .padding(.horizontal)

                        LazyVStack(spacing: 4) {
                            ForEach(results) { item in
                                YouTubeResultRow(
                                    item: item,
                                    canAddToPlaylist: ytAccount.isSignedIn,
                                    onPlayVideo: {
                                        HapticFeedback.tap()
                                        playerVM.playYouTubeItem(item, forceAudioOnly: false)
                                    },
                                    onPlayAudioOnly: {
                                        HapticFeedback.tap()
                                        playerVM.playYouTubeItem(item, forceAudioOnly: true)
                                    },
                                    onAddToPlaylist: {
                                        playlistToAddVideo = item
                                    }
                                )
                                .padding(.horizontal)
                            }
                        }
                    }
                }

                // User's YouTube Playlists Section
                if ytAccount.isSignedIn {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("Your YouTube Playlists")
                                .font(.title3.bold())
                            Spacer()
                            Button {
                                isCreatePlaylistPresented = true
                            } label: {
                                Label("New Playlist", systemImage: "plus.circle.fill")
                                    .font(.caption.weight(.bold))
                                    .foregroundColor(.pink)
                            }
                        }
                        .padding(.horizontal)

                        if ytAccount.isLoadingPlaylists {
                            ProgressView()
                                .tint(.pink)
                                .padding(.horizontal)
                        } else if ytAccount.playlists.isEmpty {
                            Text("No YouTube playlists found. Tap New Playlist to create one.")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                                .padding(.horizontal)
                        } else {
                            LazyVStack(spacing: 8) {
                                ForEach(ytAccount.playlists) { playlist in
                                    NavigationLink(destination: YouTubePlaylistDetailView(playlist: playlist)) {
                                        HStack(spacing: 12) {
                                            ArtworkImage(urlString: playlist.thumbnailURL, cornerRadius: 8, fallbackIcon: "music.note.list")
                                                .frame(width: 56, height: 56)
                                            VStack(alignment: .leading, spacing: 3) {
                                                Text(playlist.title)
                                                    .font(.subheadline.weight(.semibold))
                                                    .foregroundColor(.primary)
                                                    .lineLimit(1)
                                                Text("\(playlist.itemCount) tracks • \(playlist.privacyStatus.capitalized)")
                                                    .font(.caption)
                                                    .foregroundColor(.secondary)
                                            }
                                            Spacer()
                                            Image(systemName: "chevron.right")
                                                .font(.caption.weight(.bold))
                                                .foregroundColor(.secondary)
                                        }
                                        .padding(10)
                                        .background(Color.white.opacity(0.05))
                                        .cornerRadius(12)
                                        .padding(.horizontal)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                } else if results.isEmpty && !ytService.isSearching {
                    VStack(spacing: 12) {
                        Image(systemName: "play.tv.fill")
                            .font(.system(size: 44))
                            .foregroundColor(.pink.opacity(0.85))
                        Text("YouTube Music & Video")
                            .font(.headline)
                        Text("Search any song or video, or paste a YouTube link above.\nSwitch between Video, Audio-Only, and 4K quality directly in Now Playing.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 24)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 36)
                }
            }
            .padding(.vertical)
            .padding(.bottom, playerVM.displayedSong != nil ? 96 : 24)
        }
        .navigationTitle("YouTube Music")
        .searchable(text: $query, prompt: "Search YouTube or paste video URL")
        .onSubmit(of: .search) {
            runSearch()
        }
        .refreshable {
            if ytAccount.isSignedIn {
                await ytAccount.refreshProfileAndPlaylists()
            }
        }
        .sheet(isPresented: $isCreatePlaylistPresented) {
            createPlaylistSheet
        }
        .sheet(item: $playlistToAddVideo) { item in
            AddToYouTubePlaylistSheet(videoId: item.videoId, title: item.title)
        }
    }

    private var accountBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: ytAccount.isSignedIn ? "person.crop.circle.badge.checkmark" : "person.crop.circle")
                .font(.system(size: 24))
                .foregroundColor(ytAccount.isSignedIn ? .green : .pink)

            VStack(alignment: .leading, spacing: 2) {
                Text(ytAccount.isSignedIn ? (ytAccount.accountName ?? "YouTube Connected") : "Sign in to YouTube")
                    .font(.subheadline.weight(.bold))
                Text(ytAccount.isSignedIn ? "Synced playlists & library enabled" : "Access and manage your YouTube playlists (optional)")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            if ytAccount.isSignedIn {
                Button("Sign Out") {
                    ytAccount.signOut()
                }
                .font(.caption.weight(.semibold))
                .foregroundColor(.red)
            } else {
                Button("Sign In") {
                    Task {
                        try? await ytAccount.signIn()
                    }
                }
                .font(.caption.weight(.bold))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.pink)
                .foregroundColor(.white)
                .clipShape(Capsule())
            }
        }
        .padding(12)
        .background(Color.white.opacity(0.06))
        .cornerRadius(14)
        .padding(.horizontal)
    }

    private var createPlaylistSheet: some View {
        NavigationStack {
            Form {
                Section(header: Text("Playlist Details")) {
                    TextField("Playlist Title", text: $newPlaylistTitle)
                    TextField("Description (optional)", text: $newPlaylistDescription)
                    Picker("Privacy", selection: $newPlaylistPrivacy) {
                        Text("Private").tag("private")
                        Text("Unlisted").tag("unlisted")
                        Text("Public").tag("public")
                    }
                }
            }
            .navigationTitle("New YouTube Playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { isCreatePlaylistPresented = false }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") {
                        let title = newPlaylistTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !title.isEmpty else { return }
                        Task {
                            _ = try? await ytAccount.createPlaylist(
                                title: title,
                                description: newPlaylistDescription,
                                privacyStatus: newPlaylistPrivacy
                            )
                            newPlaylistTitle = ""
                            newPlaylistDescription = ""
                            isCreatePlaylistPresented = false
                        }
                    }
                    .disabled(newPlaylistTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func runSearch() {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        searchError = nil
        Task {
            do {
                results = try await ytService.search(query: trimmed)
            } catch {
                searchError = error.localizedDescription
            }
        }
    }
}

public struct YouTubePlaylistDetailView: View {
    @EnvironmentObject var playerVM: PlayerViewModel
    let playlist: YouTubePlaylist

    @State private var videos: [YouTubeMediaItem] = []
    @State private var isLoading: Bool = true
    @State private var loadError: String? = nil

    public var body: some View {
        List {
            if isLoading {
                HStack {
                    ProgressView().tint(.pink)
                    Text("Loading playlist tracks...")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                .listRowBackground(Color.clear)
            } else if let err = loadError {
                Text(err)
                    .foregroundColor(.red)
                    .listRowBackground(Color.clear)
            } else if videos.isEmpty {
                Text("This playlist has no tracks yet.")
                    .foregroundColor(.secondary)
                    .listRowBackground(Color.clear)
            } else {
                ForEach(videos) { item in
                    YouTubeResultRow(
                        item: item,
                        canAddToPlaylist: false,
                        onPlayVideo: {
                            HapticFeedback.tap()
                            playerVM.playYouTubeItem(item, forceAudioOnly: false)
                        },
                        onPlayAudioOnly: {
                            HapticFeedback.tap()
                            playerVM.playYouTubeItem(item, forceAudioOnly: true)
                        },
                        onAddToPlaylist: {}
                    )
                    .listRowBackground(Color.clear)
                }
            }
        }
        .listStyle(.plain)
        .navigationTitle(playlist.title)
        .safeAreaInset(edge: .bottom) {
            Color.clear.frame(height: playerVM.displayedSong != nil ? 90 : 16)
        }
        .task {
            isLoading = true
            do {
                videos = try await YouTubeAccountService.shared.fetchPlaylistVideos(playlistId: playlist.id)
            } catch {
                loadError = error.localizedDescription
            }
            isLoading = false
        }
    }
}

public struct AddToYouTubePlaylistSheet: View {
    @ObservedObject private var ytAccount = YouTubeAccountService.shared
    @Environment(\.dismiss) var dismiss

    let videoId: String
    let title: String

    @State private var newPlaylistTitle: String = ""
    @State private var statusMessage: String? = nil

    public var body: some View {
        NavigationStack {
            List {
                if !ytAccount.isSignedIn {
                    Section {
                        Text("Sign in with your Google account in Settings → YouTube Account to manage playlists.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                } else {
                    Section(header: Text("Create & Add")) {
                        HStack {
                            TextField("New playlist name", text: $newPlaylistTitle)
                            Button("Create") {
                                let name = newPlaylistTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !name.isEmpty else { return }
                                Task {
                                    if let created = try? await ytAccount.createPlaylist(title: name) {
                                        try? await ytAccount.addVideoToPlaylist(videoId: videoId, playlistId: created.id)
                                        statusMessage = "Added to \(created.title)"
                                        newPlaylistTitle = ""
                                    }
                                }
                            }
                            .foregroundColor(.pink)
                            .disabled(newPlaylistTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }

                    Section(header: Text("Existing Playlists")) {
                        ForEach(ytAccount.playlists) { playlist in
                            Button {
                                Task {
                                    do {
                                        try await ytAccount.addVideoToPlaylist(videoId: videoId, playlistId: playlist.id)
                                        statusMessage = "Added to \(playlist.title)"
                                    } catch {
                                        statusMessage = error.localizedDescription
                                    }
                                }
                            } label: {
                                HStack {
                                    Text(playlist.title)
                                        .foregroundColor(.primary)
                                    Spacer()
                                    Text("\(playlist.itemCount)")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                    }

                    if let msg = statusMessage {
                        Section {
                            Text(msg)
                                .font(.footnote)
                                .foregroundColor(.green)
                        }
                    }
                }
            }
            .navigationTitle("Add to YouTube Playlist")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

public struct YouTubeResultRow: View {
    let item: YouTubeMediaItem
    let canAddToPlaylist: Bool
    let onPlayVideo: () -> Void
    let onPlayAudioOnly: () -> Void
    let onAddToPlaylist: () -> Void

    public var body: some View {
        HStack(spacing: 12) {
            Button(action: onPlayVideo) {
                HStack(spacing: 12) {
                    ZStack(alignment: .bottomTrailing) {
                        ArtworkImage(urlString: item.thumbnailURL, cornerRadius: 8, fallbackIcon: "play.tv")
                            .frame(width: 92, height: 52)

                        Text(item.formattedDuration)
                            .font(.system(size: 10, weight: .bold).monospacedDigit())
                            .foregroundColor(.white)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(Color.black.opacity(0.75))
                            .cornerRadius(4)
                            .padding(4)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.primary)
                            .lineLimit(2)

                        HStack(spacing: 6) {
                            Text(item.author)
                            if let views = item.viewCountText, !views.isEmpty {
                                Text("•")
                                Text(views)
                            }
                        }
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                    }
                }
            }
            .buttonStyle(.plain)

            Spacer(minLength: 4)

            Button(action: onPlayAudioOnly) {
                Image(systemName: "headphones")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.pink)
                    .frame(width: 32, height: 32)
                    .background(Color.pink.opacity(0.14))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Play Audio Only")

            if canAddToPlaylist {
                Button(action: onAddToPlaylist) {
                    Image(systemName: "text.badge.plus")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.secondary)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Add to YouTube Playlist")
            }
        }
        .padding(.vertical, 4)
    }
}


public struct YouTubeCommentsDrawerView: View {
    @EnvironmentObject var playerVM: PlayerViewModel
    @Environment(\.dismiss) var dismiss

    public var body: some View {
        NavigationStack {
            Group {
                if playerVM.isLoadingYouTubeComments {
                    VStack(spacing: 12) {
                        ProgressView().tint(.pink)
                        Text("Loading comments...")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if playerVM.youtubeComments.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "text.bubble")
                            .font(.system(size: 36))
                            .foregroundColor(.secondary)
                        Text("No comments available")
                            .font(.headline)
                        Text("Sign in to your YouTube account in Settings for full comment threads.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 28)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List(playerVM.youtubeComments) { comment in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(comment.author)
                                    .font(.caption.weight(.bold))
                                    .foregroundColor(.primary)
                                Spacer()
                                if let pub = comment.publishedText {
                                    Text(pub)
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                }
                            }
                            Text(comment.text)
                                .font(.subheadline)
                                .foregroundColor(.primary.opacity(0.92))
                            if let likes = comment.likeCount, !likes.isEmpty {
                                HStack(spacing: 4) {
                                    Image(systemName: "hand.thumbsup")
                                        .font(.caption2)
                                    Text(likes)
                                        .font(.caption2)
                                }
                                .foregroundColor(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                        .listRowBackground(Color.clear)
                    }
                    .listStyle(.plain)
                }
            }
            .navigationTitle("Comments")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
