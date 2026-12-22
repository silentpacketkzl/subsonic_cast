import UIKit

@MainActor
public final class OrientationManager: ObservableObject {
    public static let shared = OrientationManager()

    @Published public private(set) var isLandscapeFullscreen: Bool = false
    public var orientationLock: UIInterfaceOrientationMask = .portrait

    private init() {}

    public func enterLandscapeFullscreen() {
        orientationLock = [.landscapeLeft, .landscapeRight, .portrait]
        isLandscapeFullscreen = true
        requestOrientation(.landscapeRight)
    }

    public func toggleFullscreenOrientation() {
        if isLandscapeFullscreen {
            restorePortrait()
        } else {
            enterLandscapeFullscreen()
        }
    }

    public func restorePortrait() {
        orientationLock = .portrait
        isLandscapeFullscreen = false
        requestOrientation(.portrait)
    }

    private func requestOrientation(_ mask: UIInterfaceOrientationMask) {
        guard let windowScene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first else { return }

        windowScene.windows.first?.rootViewController?.setNeedsUpdateOfSupportedInterfaceOrientations()
        let preferences = UIWindowScene.GeometryPreferences.iOS(interfaceOrientations: mask)
        windowScene.requestGeometryUpdate(preferences) { error in
            DiagnosticLogger.log(.warning, "Orientation update note: \(error.localizedDescription)")
        }
    }
}

public final class SubMusicAppDelegate: NSObject, UIApplicationDelegate {
    public func application(
        _ application: UIApplication,
        supportedInterfaceOrientationsFor window: UIWindow?
    ) -> UIInterfaceOrientationMask {
        if UIDevice.current.userInterfaceIdiom == .pad {
            return .all
        }
        return MainActor.assumeIsolated {
            OrientationManager.shared.orientationLock
        }
    }
}
