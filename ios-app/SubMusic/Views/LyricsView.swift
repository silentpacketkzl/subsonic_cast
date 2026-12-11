import SwiftUI

public struct LyricsView: View {
    @EnvironmentObject var playerVM: PlayerViewModel
    @EnvironmentObject var progress: PlaybackProgressModel

    @State private var userScrolledAway: Bool = false
    @State private var resumeScrollTask: Task<Void, Never>?

    private var activeLineIndex: Int? {
        guard let lyrics = playerVM.currentLyrics, lyrics.isSynced, !lyrics.lines.isEmpty else {
            return nil
        }
        let now = progress.currentTime + 0.2
        var match: Int? = nil
        for (idx, line) in lyrics.lines.enumerated() {
            if line.startTime <= now {
                match = idx
            } else {
                break
            }
        }
        return match
    }

    private func sourceLabel(_ source: String, synced: Bool) -> String {
        switch source {
        case "lrclib":
            return synced ? "LRCLIB • Synced" : "LRCLIB • Plain"
        case "structured":
            return synced ? "OpenSubsonic • Synced" : "OpenSubsonic"
        case "lrc":
            return "Navidrome LRC • Synced"
        default:
            return synced ? "Synced Lyrics" : "Plain Lyrics"
        }
    }

    public var body: some View {
        ZStack(alignment: .bottom) {
            if playerVM.isLoadingLyrics {
                VStack(spacing: 14) {
                    ProgressView()
                        .tint(.white)
                    Text("Fetching lyrics (Navidrome / LRCLIB)...")
                        .font(.subheadline)
                        .foregroundColor(.white.opacity(0.65))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let lyrics = playerVM.currentLyrics, !lyrics.isEmpty {
                VStack(spacing: 0) {
                    HStack {
                        Text(sourceLabel(lyrics.source, synced: lyrics.isSynced))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.white.opacity(0.65))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.white.opacity(0.1))
                            .clipShape(Capsule())

                        Spacer()

                        if let song = playerVM.displayedSong {
                            Button(action: {
                                playerVM.loadLyricsIfNeeded(for: song, forceRefresh: true)
                            }) {
                                Image(systemName: "arrow.clockwise")
                                    .font(.caption.weight(.semibold))
                                    .foregroundColor(.white.opacity(0.7))
                                    .padding(6)
                            }
                        }
                    }
                    .padding(.horizontal, 26)
                    .padding(.top, 4)

                    if lyrics.isSynced {
                        syncedLyricsScroll(lyrics: lyrics)
                    } else {
                        unsyncedLyricsScroll(lyrics: lyrics)
                    }
                }
            } else {
                VStack(spacing: 14) {
                    Image(systemName: "quote.bubble")
                        .font(.system(size: 44))
                        .foregroundColor(.white.opacity(0.35))
                    Text("No Lyrics Found")
                        .font(.headline)
                        .foregroundColor(.white.opacity(0.85))
                    Text("Checked Navidrome and LRCLIB. Enable LRCLIB in Settings or add an .lrc file on your server.")
                        .font(.subheadline)
                        .foregroundColor(.white.opacity(0.55))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)

                    if let song = playerVM.displayedSong {
                        Button(action: {
                            playerVM.loadLyricsIfNeeded(for: song, forceRefresh: true)
                        }) {
                            Label("Retry Lyrics Lookup", systemImage: "arrow.clockwise")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .background(Color.white.opacity(0.15))
                                .foregroundColor(.white)
                                .clipShape(Capsule())
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func syncedLyricsScroll(lyrics: SongLyrics) -> some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 22) {
                    Color.clear.frame(height: 16)

                    ForEach(Array(lyrics.lines.enumerated()), id: \.element.id) { index, line in
                        let isActive = (index == activeLineIndex)
                        let isPast = (activeLineIndex ?? -1) > index

                        Button(action: {
                            userScrolledAway = false
                            playerVM.seek(to: line.startTime)
                        }) {
                            Text(line.text)
                                .font(.system(size: isActive ? 27 : 23, weight: .bold, design: .rounded))
                                .foregroundColor(
                                    isActive
                                    ? .white
                                    : (isPast ? Color.white.opacity(0.32) : Color.white.opacity(0.52))
                                )
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .scaleEffect(isActive ? 1.02 : 1.0, anchor: .leading)
                                .animation(.spring(response: 0.35, dampingFraction: 0.8), value: activeLineIndex)
                        }
                        .buttonStyle(.plain)
                        .id(line.id)
                    }

                    Color.clear.frame(height: 120)
                }
                .padding(.horizontal, 26)
            }
            .simultaneousGesture(
                DragGesture().onChanged { _ in
                    userScrolledAway = true
                    resumeScrollTask?.cancel()
                    resumeScrollTask = Task {
                        try? await Task.sleep(nanoseconds: 5_000_000_000)
                        if !Task.isCancelled {
                            await MainActor.run {
                                userScrolledAway = false
                            }
                        }
                    }
                }
            )
            .onChange(of: activeLineIndex) { newIdx in
                guard !userScrolledAway, let newIdx = newIdx, lyrics.lines.indices.contains(newIdx) else { return }
                withAnimation(.easeInOut(duration: 0.45)) {
                    proxy.scrollTo(lyrics.lines[newIdx].id, anchor: .center)
                }
            }
            .overlay(alignment: .bottom) {
                if userScrolledAway, let idx = activeLineIndex, lyrics.lines.indices.contains(idx) {
                    Button(action: {
                        userScrolledAway = false
                        withAnimation(.easeInOut(duration: 0.35)) {
                            proxy.scrollTo(lyrics.lines[idx].id, anchor: .center)
                        }
                    }) {
                        Label("Sync Lyrics", systemImage: "arrow.up.and.down.text.horizontal")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.black)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Color.white.opacity(0.92))
                            .clipShape(Capsule())
                            .shadow(radius: 8)
                    }
                    .padding(.bottom, 14)
                }
            }
        }
    }

    private func unsyncedLyricsScroll(lyrics: SongLyrics) -> some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                Text(lyrics.plainText)
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .foregroundColor(.white.opacity(0.9))
                    .lineSpacing(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 12)
            }
            .padding(.horizontal, 26)
            .padding(.bottom, 80)
        }
    }
}
