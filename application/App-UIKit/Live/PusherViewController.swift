import TUILiveKit
import UIKit

final class PusherViewController: UIViewController {
    var onExitAfterAccountInvalidation: (() -> Void)?
    private let liveID: String
    private let voiceLiveID: String
    private var pusherView: PusherView?
    private var voiceView: VoiceLoungeView?
    private var selectedType: BroadcastType = .video
    private var sharedTitle: String?
    private var mountedDefaultTitle: String?
    private var isSwitchingType = false
    private let popGestureLock = InteractivePopGestureLock()
    private lazy var typeBar: BroadcastTypeBarView = {
        let bar = BroadcastTypeBarView()
        bar.onSelect = { [weak self] type in self?.selectType(type) }
        return bar
    }()

    init(liveID: String, voiceLiveID: String) {
        self.liveID = liveID
        self.voiceLiveID = voiceLiveID
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func loadView() {
        view = UIView()
        view.backgroundColor = .black
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        mountSelectedType()
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        popGestureLock.lock(navigationController)
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        popGestureLock.unlock()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isMovingFromParent || isBeingDismissed, let onExitAfterAccountInvalidation {
            self.onExitAfterAccountInvalidation = nil
            DispatchQueue.main.async(execute: onExitAfterAccountInvalidation)
        }
    }

    private func selectType(_ type: BroadcastType) {
        guard view.window != nil, !isSwitchingType, onExitAfterAccountInvalidation == nil, transitionCoordinator == nil
        else { return }
        guard type != .game else {
            LiveToast.show("home.live.broadcast.game_unavailable".localized, in: view.window?.windowScene)
            return
        }
        guard type != selectedType else { return }
        isSwitchingType = true
        defer { isSwitchingType = false }

        view.endEditing(true)
        let currentTitle = pusherView?.prepareTitle ?? voiceView?.prepareTitle
        sharedTitle = currentTitle == mountedDefaultTitle ? nil : currentTitle
        // Unmount first: each component releases its own devices and shared pusher before the next one is created.
        pusherView?.onExit = nil
        voiceView?.onClose = nil
        pusherView?.prepareAccessoryView = nil
        voiceView?.prepareAccessoryView = nil
        pusherView?.removeFromSuperview()
        voiceView?.removeFromSuperview()
        pusherView = nil
        voiceView = nil

        selectedType = type
        UIView.performWithoutAnimation {
            mountSelectedType()
            view.layoutIfNeeded()
        }
    }

    private func mountSelectedType() {
        let content: UIView
        if selectedType == .voice {
            let host = VoiceLoungeView(mode: .create(liveID: voiceLiveID))
            mountedDefaultTitle = host.prepareTitle
            if let sharedTitle { host.prepareTitle = sharedTitle }
            host.prepareAccessoryView = typeBar
            host.onClose = { [weak self] in self?.goBack() }
            voiceView = host
            content = host
        } else {
            let host = PusherView(liveID: liveID)
            mountedDefaultTitle = host.prepareTitle
            if let sharedTitle { host.prepareTitle = sharedTitle }
            host.prepareAccessoryView = typeBar
            host.onExit = { [weak self] in self?.goBack() }
            pusherView = host
            content = host
        }
        typeBar.select(selectedType)
        // During a type switch the parent is already on screen. Give the new SDK canvas its final size
        // before addSubview triggers didMoveToWindow and starts camera preview.
        view.layoutIfNeeded()
        if !view.bounds.isEmpty {
            content.frame = view.bounds
            content.layoutIfNeeded()
        }
        content.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            content.topAnchor.constraint(equalTo: view.topAnchor),
            content.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    private func goBack() {
        if let onExitAfterAccountInvalidation {
            self.onExitAfterAccountInvalidation = nil
            onExitAfterAccountInvalidation()
            return
        }
        if let navigationController, navigationController.viewControllers.count > 1 {
            navigationController.popViewController(animated: true)
        } else {
            dismiss(animated: true)
        }
    }
}
