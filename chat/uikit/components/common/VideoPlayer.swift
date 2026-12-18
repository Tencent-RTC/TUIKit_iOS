import Foundation
import AVKit
import Combine
import UIKit

public extension Notification.Name {
    static let chatVideoPlaybackDidStart = Notification.Name("ChatVideoPlaybackDidStart")
}

struct VideoData {
    let uri: String
    let localPath: String?
    public let width: Int
    public let height: Int
    let duration: TimeInterval?
    let snapshotUrl: String?
    let snapshotLocalPath: String?
    init(
        uri: String,
        localPath: String? = nil,
        width: Int = 0,
        height: Int = 0,
        duration: TimeInterval? = nil,
        snapshotUrl: String? = nil,
        snapshotLocalPath: String? = nil
    ) {
        self.uri = uri
        self.localPath = localPath
        self.width = width
        self.height = height
        self.duration = duration
        self.snapshotUrl = snapshotUrl
        self.snapshotLocalPath = snapshotLocalPath
    }
}

class VideoPlayer: ObservableObject {
    public static let shared = VideoPlayer()

    @Published public var isPresented = false
    @Published public var currentVideoData: VideoData?
    @Published public var player: AVPlayer?

    func play(videoData: VideoData) {
        NotificationCenter.default.post(name: .chatVideoPlaybackDidStart, object: nil)
        currentVideoData = videoData
        setupPlayer(with: videoData)
        isPresented = true
    }

    func playWithUIKit(videoData: VideoData,
                       placeholderImage: UIImage? = nil,
                       onPresented: (() -> Void)? = nil,
                       onDismiss: (() -> Void)? = nil) {
        NotificationCenter.default.post(name: .chatVideoPlaybackDidStart, object: nil)
        currentVideoData = videoData

        let videoURL: URL
        if let localPath = videoData.localPath, !localPath.isEmpty {
            videoURL = URL(fileURLWithPath: localPath)
        } else {
            videoURL = URL(string: videoData.uri) ?? URL(fileURLWithPath: videoData.uri)
        }

        let player = AVPlayer(url: videoURL)
        Self.activatePlaybackAudioSession()
        let playerVC = AVPlayerViewController()
        playerVC.player = player

        let containerVC = VideoPlayerContainerViewController(playerViewController: playerVC, placeholderImage: placeholderImage)
        containerVC.onDismiss = {
            Self.deactivatePlaybackAudioSession()
            onDismiss?()
        }
        containerVC.modalPresentationStyle = .fullScreen
        containerVC.modalTransitionStyle = .crossDissolve

        if let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
           let rootVC = windowScene.windows.first?.rootViewController {
            var topVC = rootVC
            while let presented = topVC.presentedViewController {
                topVC = presented
            }
            topVC.present(containerVC, animated: placeholderImage == nil) {
                player.play()
                onPresented?()
            }
        }
    }

    public func dismiss() {
        player?.pause()
        player = nil
        currentVideoData = nil
        isPresented = false
        Self.deactivatePlaybackAudioSession()
    }

    private init() {}

    private static func activatePlaybackAudioSession() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .moviePlayback)
            try session.setActive(true)
        } catch {
            print("VideoPlayer: AVAudioSession setup failed: \(error.localizedDescription)")
        }
    }

    private static func deactivatePlaybackAudioSession() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func setupPlayer(with videoData: VideoData) {
        let videoURL: URL
        if let localPath = videoData.localPath, !localPath.isEmpty {
            videoURL = URL(fileURLWithPath: localPath)
        } else {
            videoURL = URL(string: videoData.uri) ?? URL(fileURLWithPath: videoData.uri)
        }

        let asset = AVURLAsset(url: videoURL)
        let playerItem = AVPlayerItem(asset: asset)
        let newPlayer = AVPlayer(playerItem: playerItem)

        newPlayer.automaticallyWaitsToMinimizeStalling = false
        Self.activatePlaybackAudioSession()

        NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: playerItem,
            queue: .main
        ) { [weak self] _ in
            self?.dismiss()
        }

        newPlayer.play()
        player = newPlayer
    }
}

class VideoPlayerContainerViewController: UIViewController {
    var onDismiss: (() -> Void)?

    override var prefersStatusBarHidden: Bool {
        return true
    }

    private let playerViewController: AVPlayerViewController

    private let placeholderImage: UIImage?

    private var placeholderView: UIImageView?

    private var readyForDisplayObservation: NSKeyValueObservation?

    private var isPlayerReadyForDisplay = false

    private var hasAppeared = false

    init(playerViewController: AVPlayerViewController, placeholderImage: UIImage? = nil) {
        self.playerViewController = playerViewController
        self.placeholderImage = placeholderImage
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        addChild(playerViewController)
        view.addSubview(playerViewController.view)
        playerViewController.view.frame = view.bounds
        playerViewController.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        playerViewController.didMove(toParent: self)
        installPlaceholderIfNeeded()
    }

    override func dismiss(animated flag: Bool, completion: (() -> Void)? = nil) {
        if presentedViewController == nil, let presenting = presentingViewController {
            presenting.dismiss(animated: flag, completion: completion)
            return
        }
        super.dismiss(animated: flag, completion: completion)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        if let placeholderView, let overlayView = placeholderView.superview {
            placeholderView.frame = overlayView.bounds
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        hasAppeared = true
        removePlaceholderIfReady()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard isBeingDismissed || presentingViewController == nil || presentingViewController?.isBeingDismissed == true else { return }
        playerViewController.player?.pause()
        readyForDisplayObservation = nil
        onDismiss?()
        onDismiss = nil
    }

    private func installPlaceholderIfNeeded() {
        guard let placeholderImage, let overlayView = playerViewController.contentOverlayView else { return }
        let imageView = UIImageView(image: placeholderImage)
        imageView.contentMode = .scaleAspectFit
        imageView.backgroundColor = .black
        imageView.frame = overlayView.bounds
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        overlayView.addSubview(imageView)
        placeholderView = imageView
        readyForDisplayObservation = playerViewController.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self] controller, _ in
            guard controller.isReadyForDisplay else { return }
            DispatchQueue.main.async {
                self?.isPlayerReadyForDisplay = true
                self?.removePlaceholderIfReady()
            }
        }
    }

    private func removePlaceholderIfReady() {
        guard placeholderView != nil, hasAppeared, isPlayerReadyForDisplay else { return }
        readyForDisplayObservation = nil
        placeholderView?.removeFromSuperview()
        placeholderView = nil
    }
}
