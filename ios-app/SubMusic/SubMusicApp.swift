import SwiftUI

@MainActor
@main
struct SubMusicApp: App {
    @UIApplicationDelegateAdaptor(SubMusicAppDelegate.self) private var appDelegate
    @StateObject private var libraryVM: LibraryViewModel
    @StateObject private var playerVM: PlayerViewModel

    init() {
        let sharedSubsonic = SubsonicService()
        let sharedLibrary = LibraryViewModel(subsonicService: sharedSubsonic)
        _libraryVM = StateObject(wrappedValue: sharedLibrary)
        _playerVM = StateObject(wrappedValue: PlayerViewModel(subsonicService: sharedSubsonic, libraryVM: sharedLibrary))
    }

    var body: some Scene {
        WindowGroup {
            MainTabView()
                .environmentObject(playerVM)
                .environmentObject(playerVM.progressModel)
                .environmentObject(libraryVM)
                .environmentObject(OfflineCacheService.shared)
                .environmentObject(NetworkMonitorService.shared)
                .environmentObject(ExternalIntegrationsService.shared)
                .environmentObject(DiagnosticLogger.shared)
                .preferredColorScheme(.dark)
        }
    }
}
