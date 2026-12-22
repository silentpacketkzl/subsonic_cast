import SwiftUI

public struct YouTubeView: View {
    @EnvironmentObject var playerVM: PlayerViewModel
    @ObservedObject private var ytService = OpenTubeXYouTubeService.shared

    @State private var query: String = ""
    @State private var results: [YouTubeMediaItem] = []
    @State private var searchError: String? = nil

    public init() {}

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Quality + Background status bar
                VStack(spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(YouTubeStreamQuality.allCases) { quality in
                                Button {
                                    HapticFeedback.tap(intensity: 0.45)
                                    ytService.preferredQuality = quality
                                } label: {
                                    Text(quality.shortLabel)
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(
                                            ytService.preferredQuality == quality
                                                ? Color.pink
                                                : Color.white.opacity(0.1)
                                        )
                                        .foregroundColor(.white)
                                        .clipShape(Capsule())
                                }
                            }
                        }
                        .padding(.horizontal)
                    }

                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.shield.fill")
                            .font(.caption2)
                            .foregroundColor(.green)
                        Text("OpenTubeX Engine • 4K/Hi-Res • Background Playback Active • No Login Required")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                    .padding(.horizontal)
                }
                .padding(.vertical, 8)

                if let err = searchError ?? playerVM.youtubePlaybackError {
                    Text(err)
                        .font(.footnote)
                        .foregroundColor(.red)
                        .padding(.horizontal)
                        .padding(.bottom, 6)
                }

                if ytService.isSearching || playerVM.isResolvingYouTubeStream {
                    HStack(spacing: 8) {
                        ProgressView()
                            .tint(.pink)
                        Text(playerVM.isResolvingYouTubeStream ? "Resolving 4K / Hi-Res stream..." : "Searching YouTube...")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .padding(.vertical, 12)
                }

                if results.isEmpty && !ytService.isSearching {
                    Spacer()
                    VStack(spacing: 12) {
                        Image(systemName: "play.tv.fill")
                            .font(.system(size: 46))
                            .foregroundColor(.pink.opacity(0.85))
                        Text("Stream YouTube in 4K & Hi-Res")
                            .font(.headline)
                        Text("Search any video or paste a YouTube / YouTube Music link.\nPlays in the background and when locked without a Premium account.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 28)
                    }
                    Spacer()
                } else {
                    List {
                        ForEach(results) { item in
                            YouTubeResultRow(
                                item: item,
                                onPlayVideo: {
                                    HapticFeedback.tap()
                                    playerVM.playYouTubeItem(item, quality: ytService.preferredQuality, forceAudioOnly: ytService.preferredQuality == .audioOnly)
                                },
                                onPlayAudioOnly: {
                                    HapticFeedback.tap()
                                    playerVM.playYouTubeItem(item, quality: .audioOnly, forceAudioOnly: true)
                                }
                            )
                            .listRowBackground(Color.clear)
                        }
                    }
                    .listStyle(.plain)
                    .safeAreaInset(edge: .bottom) {
                        Color.clear.frame(height: playerVM.displayedSong != nil ? 90 : 16)
                    }
                }
            }
            .navigationTitle("YouTube")
            .searchable(text: $query, prompt: "Search YouTube or paste video URL")
            .onSubmit(of: .search) {
                runSearch()
            }
        }
    }

    private func runSearch() {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        searchError = nil
        Task {
            do {
                let found = try await ytService.search(query: trimmed)
                results = found
            } catch {
                searchError = error.localizedDescription
            }
        }
    }
}

private struct YouTubeResultRow: View {
    let item: YouTubeMediaItem
    let onPlayVideo: () -> Void
    let onPlayAudioOnly: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onPlayVideo) {
                HStack(spacing: 12) {
                    ZStack(alignment: .bottomTrailing) {
                        ArtworkImage(urlString: item.thumbnailURL, cornerRadius: 8, fallbackIcon: "play.tv")
                            .frame(width: 96, height: 54)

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
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.pink)
                    .frame(width: 34, height: 34)
                    .background(Color.pink.opacity(0.14))
                    .clipShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Play Hi-Res Audio Only")
        }
        .padding(.vertical, 4)
    }
}
