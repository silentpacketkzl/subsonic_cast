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

/// Native `AVPlayerViewController` sheet for fullscreen 4K playback + Picture-in-Picture + AirPlay.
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
        return controller
    }

    public func updateUIViewController(_ uiViewController: AVPlayerViewController, context: Context) {
        if uiViewController.player !== player {
            uiViewController.player = player
        }
    }
}
