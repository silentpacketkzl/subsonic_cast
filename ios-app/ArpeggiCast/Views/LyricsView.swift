import SwiftUI

public struct LyricsView: View {
    @EnvironmentObject var playerVM: PlayerViewModel

    @State private var userScrolledAway: Bool = false
    @State private var resumeScrollTask: Task<Void, Never>?

    private var activeLineIndex: Int? {
        guard let lyrics = playerVM.currentLyrics, lyrics.isSynced, !lyrics.lines.isEmpty else {
            return nil
        }
        let now = playerVM.currentTime + 0.2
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

    public var body: some View {
        ZStack(alignment: .bottom) {
            if playerVM.isLoadingLyrics {
                VStack(spacing: 14) {
                    ProgressView()
                        .tint(.white)
                    Text("Fetching lyrics from Navidrome...")
                        .font(.subheadline)
                        .foregroundColor(.white.opacity(0.65))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let lyrics = playerVM.currentLyrics, !lyrics.isEmpty {
                if lyrics.isSynced {
                    syncedLyricsScroll(lyrics: lyrics)
                } else {
                    unsyncedLyricsScroll(lyrics: lyrics)
                }
            } else {
                VStack(spacing: 14) {
                    Image(systemName: "quote.bubble")
                        .font(.system(size: 44))
                        .foregroundColor(.white.opacity(0.35))
                    Text("No Lyrics Available")
                        .font(.headline)
                        .foregroundColor(.white.opacity(0.85))
                    Text("Add embedded USLT/SYLT tags or a sidecar .lrc file on your Navidrome server to display synced lyrics.")
                        .font(.subheadline)
                        .foregroundColor(.white.opacity(0.55))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 32)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func syncedLyricsScroll(lyrics: SongLyrics) -> some View {
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 22) {
                    Color.clear.frame(height: 24)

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
                Text("LYRICS")
                    .font(.caption.weight(.bold))
                    .foregroundColor(.white.opacity(0.5))
                    .padding(.top, 12)

                Text(lyrics.plainText)
                    .font(.system(size: 20, weight: .semibold, design: .rounded))
                    .foregroundColor(.white.opacity(0.9))
                    .lineSpacing(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 26)
            .padding(.bottom, 80)
        }
    }
}
