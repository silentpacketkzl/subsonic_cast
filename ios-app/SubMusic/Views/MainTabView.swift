import SwiftUI

public struct MainTabView: View {
    @EnvironmentObject var playerVM: PlayerViewModel

    public var body: some View {
        ZStack(alignment: .bottom) {
            TabView(selection: $playerVM.selectedTab) {
                ListenNowView()
                    .tabItem {
                        Label("Listen Now", systemImage: "house.fill")
                    }
                    .tag(0)

                LibraryView()
                    .tabItem {
                        Label("Library", systemImage: "music.note.list")
                    }
                    .tag(1)

                AutoPlaylistView()
                    .tabItem {
                        Label("Auto Mix", systemImage: "sparkles")
                    }
                    .tag(2)

                SearchView()
                    .tabItem {
                        Label("Search", systemImage: "magnifyingglass")
                    }
                    .tag(3)

                YouTubeView()
                    .tabItem {
                        Label("YouTube", systemImage: "play.tv.fill")
                    }
                    .tag(5)

                SettingsView()
                    .tabItem {
                        Label("Settings", systemImage: "gearshape.fill")
                    }
                    .tag(4)
            }
            .accentColor(.pink)

            // Floating Mini-Player right above tab bar
            MiniPlayerView()
                .padding(.bottom, 52)
        }
        .sheet(isPresented: $playerVM.isNowPlayingSheetPresented) {
            NowPlayingSheet()
        }
        .sheet(
            isPresented: Binding(
                get: { playerVM.isDevicePickerPresented && !playerVM.isNowPlayingSheetPresented },
                set: { playerVM.isDevicePickerPresented = $0 }
            )
        ) {
            DevicePickerSheet()
        }
        .sheet(
            item: Binding(
                get: { playerVM.isNowPlayingSheetPresented ? nil : playerVM.inspectedSong },
                set: { playerVM.inspectedSong = $0 }
            )
        ) { inspected in
            SongDetailSheet(song: inspected)
        }
    }
}
