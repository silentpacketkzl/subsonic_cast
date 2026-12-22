import SwiftUI
import AVFoundation
import AVKit

/// Renders a live `AVPlayer` inside SwiftUI while detaching its `AVPlayerLayer`
/// when the app enters the background so iOS continues audio/video playback
/// without requiring a YouTube Premium account.
public struct YouTubeVideoLayerView: UIViewRepresentable {
    public let player: AVPlayer?

    public init(player: AVPlayer?) {
        self.player = player
    }

    public func makeUIView(context: Context) -> PlayerContainerView {
        let view = PlayerContainerView()
        view.attach(player: player)
        return view
    }

    public func updateUIView(_ uiView: PlayerContainerView, context: Context) {
        uiView.attach(player: player)
    }

    public final class PlayerContainerView: UIView {
        private var currentPlayer: AVPlayer?
        private var backgroundObserver: NSObjectProtocol?
        private var foregroundObserver: NSObjectProtocol?

        public override class var layerClass: AnyClass {
            AVPlayerLayer.self
        }

        private var playerLayer: AVPlayerLayer {
            layer as! AVPlayerLayer
        }

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .black
            playerLayer.videoGravity = .resizeAspect
            registerLifecycleObservers()
        }

        required init?(coder: NSCoder) {
            super.init(coder: coder)
            backgroundColor = .black
            playerLayer.videoGravity = .resizeAspect
            registerLifecycleObservers()
        }

        deinit {
            if let backgroundObserver {
                NotificationCenter.default.removeObserver(backgroundObserver)
            }
            if let foregroundObserver {
                NotificationCenter.default.removeObserver(foregroundObserver)
            }
        }

        func attach(player: AVPlayer?) {
            currentPlayer = player
            if UIApplication.shared.applicationState != .background {
                playerLayer.player = player
            }
        }

        private func registerLifecycleObservers() {
            backgroundObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.didEnterBackgroundNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                guard let self else { return }
                if OpenTubeXYouTubeService.shared.backgroundPlaybackEnabled {
                    self.playerLayer.player = nil
                }
            }

            foregroundObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.willEnterForegroundNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                guard let self else { return }
                self.playerLayer.player = self.currentPlayer
            }
        }
    }
}

/// Native `AVPlayerViewController` fullscreen container that automatically rotates
/// to landscape on enter and restores portrait on exit without clipping player controls.
public struct YouTubeFullscreenPlayerContainer: View {
    public let player: AVPlayer?
    public let onDismiss: () -> Void

    public init(player: AVPlayer?, onDismiss: @escaping () -> Void) {
        self.player = player
        self.onDismiss = onDismiss
    }

    public var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()

            YouTubeFullscreenPlayerView(player: player)
                .ignoresSafeArea()

            // Safe-area-respecting close + rotate pill so AVPlayerViewController bottom/side controls are never clipped
            HStack(spacing: 12) {
                Button(action: {
                    OrientationManager.shared.restorePortrait()
                    onDismiss()
                }) {
                    Image(systemName: "xmark")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 36, height: 36)
                        .background(Color.black.opacity(0.6))
                        .clipShape(Circle())
                }

                Button(action: {
                    OrientationManager.shared.toggleFullscreenOrientation()
                }) {
                    Image(systemName: "rotate.right")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 36, height: 36)
                        .background(Color.black.opacity(0.6))
                        .clipShape(Circle())
                }
            }
            .padding(.top, 12)
            .padding(.leading, 16)
        }
        .statusBarHidden(true)
        .onAppear {
            OrientationManager.shared.enterLandscapeFullscreen()
        }
        .onDisappear {
            OrientationManager.shared.restorePortrait()
        }
    }
}

public struct YouTubeFullscreenPlayerView: UIViewControllerRepresentable {
    public let player: AVPlayer?

    public init(player: AVPlayer?) {
        self.player = player
    }

    public func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.allowsPictureInPicturePlayback = true
        controller.canStartPictureInPictureAutomaticallyFromInline = true
        controller.entersFullScreenWhenPlaybackBegins = false
        controller.showsPlaybackControls = true
        return controller
    }

    public func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {
        if uiViewController.player !== player {
            uiViewController.player = player
        }
    }
}
