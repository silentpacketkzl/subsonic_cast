import SwiftUI

@main
struct ArpeggiCastApp: App {
    @StateObject private var playerVM: PlayerViewModel
    @StateObject private var libraryVM: LibraryViewModel

    init() {
        let sharedSubsonic = SubsonicService()
        _playerVM = StateObject(wrappedValue: PlayerViewModel(subsonicService: sharedSubsonic))
        _libraryVM = StateObject(wrappedValue: LibraryViewModel(subsonicService: sharedSubsonic))
    }

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environmentObject(playerVM)
                .environmentObject(libraryVM)
                .preferredColorScheme(.dark)
        }
    }
}
