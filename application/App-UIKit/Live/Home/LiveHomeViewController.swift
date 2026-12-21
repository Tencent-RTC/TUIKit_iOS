import AtomicXCore
import TUILiveKit
import UIKit

final class LiveHomeViewController: UIViewController {
    var onRoomPresentationChanged: ((Bool) -> Void)?
    var onInteractionEnabledChanged: ((Bool) -> Void)?

    private let store = LiveHomeListStore()
    private let listView = LiveHomeListView()
    private let previewView = LiveHomePreviewView()
    private let headerView = LiveHomeHeaderView()
    private var mode = LiveHomeMode.grid
    private var isVisible = false
    private var isApplicationActive = true
    private var isPlaybackInterrupted = false
    private var isJoining = false
    private var isDirectJoinPending = false
    private var isRoomPresented = false
    private var isPlayerPagePresented = false
    private var unbindFloatingHost: (() -> Void)?
    private var unbindFloatingDismiss: (() -> Void)?

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    deinit {
        unbindFloatingHost?()
        unbindFloatingDismiss?()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(
            red: CGFloat(16) / 255, green: CGFloat(17) / 255, blue: CGFloat(22) / 255, alpha: 1)
        [listView, previewView, headerView].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview($0)
        }
        NSLayoutConstraint.activate([
            headerView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            headerView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            headerView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            headerView.heightAnchor.constraint(equalToConstant: 57),
            listView.topAnchor.constraint(equalTo: headerView.bottomAnchor),
            listView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            listView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            listView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -56),
            previewView.topAnchor.constraint(equalTo: view.topAnchor),
            previewView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            previewView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            previewView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        previewView.previewBottomInset = 56 + view.safeAreaInsets.bottom
        previewView.isHidden = true
        listView.setActive(false)
        headerView.onStartLive = { [weak self] in self?.startLive() }
        headerView.onModeChanged = { [weak self] mode in self?.setMode(mode) }
        listView.onSelectLive = { [weak self] liveInfo in self?.openLive(liveInfo) }
        listView.onRefresh = { [weak self] in self?.store.refresh() }
        listView.onLoadMore = { [weak self] in self?.store.loadMore() }
        previewView.onRefresh = { [weak self] in self?.store.refresh() }
        previewView.onLoadMore = { [weak self] in self?.store.loadMore() }
        previewView.onEnterPlayerPage = { [weak self] info in self?.openLive(info) }
        previewView.onRoomPresentationChanged = { [weak self] presented in
            guard let self else { return }
            self.isRoomPresented = presented
            self.headerView.isHidden = presented
            self.onRoomPresentationChanged?(presented)
            self.updateInteraction()
            if self.isPlaybackInterrupted, !presented {
                DispatchQueue.main.async { [weak self] in self?.updateActivity() }
            }
        }
        previewView.onJoiningChanged = { [weak self] joining in
            guard let self else { return }
            self.isJoining = joining
            self.updateInteraction()
        }
        bindFloatingHostIfNeeded()
        bindFloatingDismiss()
        // A single SDK result projection and cursor feed both presentations.
        store.onStateChanged = { [weak self] state in
            self?.listView.render(state)
            self?.previewView.render(state)
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(applicationDidEnterBackground),
            name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(applicationDidBecomeActive), name: UIApplication.didBecomeActiveNotification,
            object: nil)
    }

    private func bindFloatingHostIfNeeded() {
        guard unbindFloatingHost == nil, let navigationController else { return }
        unbindFloatingHost = FloatingPlayerManager.bindNavigation(
            navigationController, makePlayerViewController: { route in PlayerViewController(route: route) },
            isAvailable: { [weak self] in self?.isFloatingHostAvailable == true })
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        previewView.previewBottomInset = 56 + view.safeAreaInsets.bottom
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewView.previewBottomInset = 56 + view.safeAreaInsets.bottom
    }

    private func bindFloatingDismiss() {
        guard unbindFloatingDismiss == nil else { return }
        unbindFloatingDismiss = FloatingPlayerManager.addFloatingDismissListener { [weak self] _ in
            self?.restorePreviewAfterPlayerPage()
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        isVisible = true
        isApplicationActive = UIApplication.shared.applicationState != .background
        bindFloatingHostIfNeeded()
        updateActivity()
        restorePreviewAfterPlayerPage()
    }

    func restorePreviewAfterPlayerPage() {
        guard isPlayerPagePresented, canRestorePreview else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isPlayerPagePresented, self.canRestorePreview else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isPlayerPagePresented, self.canRestorePreview else { return }
                self.isPlayerPagePresented = false
                self.isVisible = true
                self.updateActivity()
            }
        }
    }

    private var canRestorePreview: Bool {
        !FloatingPlayerManager.isFloating() && navigationController?.topViewController === parent && view.window != nil
            && isApplicationActive && !isPlaybackInterrupted
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        isVisible = false
        updateActivity()
    }

    private func setMode(_ mode: LiveHomeMode) {
        guard self.mode != mode, !isJoining, !isDirectJoinPending, !isRoomPresented else { return }
        if mode == .preview { previewView.selectInitialLive(listView.firstVisibleLiveID) }
        self.mode = mode
        headerView.setMode(mode)
        listView.isHidden = mode != .grid
        previewView.isHidden = mode != .preview
        updateActivity()
    }

    func setPlaybackInterrupted(_ interrupted: Bool) {
        guard isPlaybackInterrupted != interrupted else { return }
        isPlaybackInterrupted = interrupted
        updateActivity()
        updateInteraction()
        restorePreviewAfterPlayerPage()
    }

    private func updateActivity() {
        let previewInterrupted = isPlaybackInterrupted && !isRoomPresented
        let active = isVisible && isApplicationActive && !previewInterrupted
        store.setActive(active)
        listView.setActive(active && mode == .grid)
        previewView.setApplicationActive(isApplicationActive)
        previewView.setActive(!isPlayerPagePresented && isVisible && !previewInterrupted && mode == .preview)
        if active, !store.state.hasLoaded, !store.state.isLoading { store.refresh() }
    }

    @objc private func applicationDidEnterBackground() {
        isApplicationActive = false
        updateActivity()
    }

    @objc private func applicationDidBecomeActive() {
        isApplicationActive = true
        updateActivity()
        restorePreviewAfterPlayerPage()
    }

    private func updateInteraction() {
        let enabled = !isJoining && !isDirectJoinPending
        headerView.setControlsEnabled(enabled && !isPlaybackInterrupted)
        listView.isUserInteractionEnabled = enabled && !isPlaybackInterrupted
        previewView.isUserInteractionEnabled = !isPlaybackInterrupted || isRoomPresented
        onInteractionEnabledChanged?(enabled)
    }

    private var isFloatingHostAvailable: Bool {
        guard isApplicationActive else { return false }
        return !(LoginStore.shared.state.value.loginUserInfo?.userID ?? "").isEmpty
    }

    private var canNavigate: Bool {
        guard let navigationController, !isJoining, !isDirectJoinPending, !isRoomPresented, !isPlaybackInterrupted
        else { return false }
        return navigationController.topViewController === parent && navigationController.transitionCoordinator == nil
    }

    private func openLive(_ info: LiveInfo) {
        guard canNavigate, !info.liveID.isEmpty else { return }
        let userID = LoginStore.shared.state.value.loginUserInfo?.userID ?? ""
        if !userID.isEmpty, info.liveOwner.userID == userID {
            LiveToast.show("livekit_access.click_own_live_hint".localized)
            return
        }
        guard !info.isVoiceRoom else {
            navigationController?.pushViewController(
                LiveHomeVoiceRoomViewController(liveID: info.liveID), animated: true)
            return
        }
        isPlayerPagePresented = true
        previewView.setActive(false)
        FloatingPlayerManager.enterPlayerPage(info.liveID, autoEnterRoom: true)
        if navigationController?.topViewController === parent {
            isPlayerPagePresented = false
            updateActivity()
        }
    }

    private func startLive() {
        guard canNavigate else { return }
        let userID = LoginStore.shared.state.value.loginUserInfo?.userID ?? ""
        guard !userID.isEmpty else {
            LiveToast.show("livekit_access.login_user_missing".localized)
            return
        }
        navigationController?.pushViewController(
            PusherViewController(liveID: "live_\(userID)", voiceLiveID: "voice_\(userID)"), animated: true)
    }
}

/// The grid opens the App's room feed at the selected live room.
final class LiveHomePlayerViewController: UIViewController {
    var onJoinPendingChanged: ((Bool) -> Void)? { didSet { feedView.onJoiningChanged = onJoinPendingChanged } }

    private let listStore: LiveHomeListStore
    private let feedView: LiveHomePreviewView
    private let backButton = UIButton(type: .custom)
    private var isVisible = false
    private var isApplicationActive = true
    private var shouldExit = false
    private var popGestureStates: [(gesture: UIGestureRecognizer, isEnabled: Bool)] = []
    private var entryTransitionSource: LiveHomeCardTransitionSource?

    init(liveID: String, listStore: LiveHomeListStore, entryTransitionSource: LiveHomeCardTransitionSource? = nil) {
        self.listStore = listStore
        self.entryTransitionSource = entryTransitionSource
        feedView = LiveHomePreviewView(
            initialLiveID: liveID, automaticallyEntersRooms: true, initialCoverImage: entryTransitionSource?.coverImage)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    func takeEntryTransitionSource() -> LiveHomeCardTransitionSource? {
        defer { entryTransitionSource = nil }
        return entryTransitionSource
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 0.06, green: 0.07, blue: 0.09, alpha: 1)
        feedView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(feedView)
        backButton.setImage(UIImage(named: "home_live_close"), for: .normal)
        backButton.imageView?.contentMode = .center
        backButton.accessibilityLabel = "home.live.direct.exit".localized
        backButton.accessibilityIdentifier = "home.live.direct.back"
        backButton.addTarget(self, action: #selector(closeRoom), for: .touchUpInside)
        backButton.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(backButton)
        let closeBackground = UIView()
        closeBackground.backgroundColor = UIColor(red: 0.039, green: 0.047, blue: 0.071, alpha: 0.18)
        closeBackground.layer.cornerRadius = 13
        closeBackground.layer.borderWidth = 1
        closeBackground.layer.borderColor = UIColor.white.withAlphaComponent(0.08).cgColor
        closeBackground.isUserInteractionEnabled = false
        closeBackground.translatesAutoresizingMaskIntoConstraints = false
        backButton.insertSubview(closeBackground, at: 0)
        NSLayoutConstraint.activate([
            feedView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            feedView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            feedView.topAnchor.constraint(equalTo: view.topAnchor),
            feedView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            backButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -3),
            backButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 6),
            backButton.widthAnchor.constraint(equalToConstant: 44),
            backButton.heightAnchor.constraint(equalToConstant: 44),
            closeBackground.centerXAnchor.constraint(equalTo: backButton.centerXAnchor),
            closeBackground.centerYAnchor.constraint(equalTo: backButton.centerYAnchor),
            closeBackground.widthAnchor.constraint(equalToConstant: 26),
            closeBackground.heightAnchor.constraint(equalToConstant: 26),
        ])
        feedView.onRefresh = { [weak self] in self?.listStore.refresh() }
        feedView.onLoadMore = { [weak self] in self?.listStore.loadMore() }
        feedView.onRoomPresentationChanged = { [weak self] presented in self?.backButton.isHidden = presented }
        feedView.onCloseRequested = { [weak self] in self?.closeRoom() }
        // Pass the homepage callback through directly so late joins can unlock it after this host is released.
        feedView.onJoiningChanged = onJoinPendingChanged
        listStore.onStateChanged = { [weak self] state in self?.feedView.render(state) }
        NotificationCenter.default.addObserver(
            self, selector: #selector(applicationDidEnterBackground),
            name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(applicationDidBecomeActive), name: UIApplication.didBecomeActiveNotification,
            object: nil)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        disablePopGestures()
    }

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        // Start joining once attached and sized, in parallel with card expansion rather than after it.
        view.layoutIfNeeded()
        isVisible = true
        isApplicationActive = UIApplication.shared.applicationState != .background
        if !shouldExit { updateActivity() }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        disablePopGestures()
        entryTransitionSource = nil
        isVisible = true
        isApplicationActive = UIApplication.shared.applicationState != .background
        if shouldExit { returnToGrid() } else { updateActivity() }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        for state in popGestureStates { state.gesture.isEnabled = state.isEnabled }
        popGestureStates.removeAll()
        isVisible = false
        updateActivity()
    }

    private func disablePopGestures() {
        guard let navigationController else { return }
        var gestures = [navigationController.interactivePopGestureRecognizer]
        if #available(iOS 26.0, *) { gestures.append(navigationController.interactiveContentPopGestureRecognizer) }
        for gesture in gestures.compactMap({ $0 }) {
            if !popGestureStates.contains(where: { $0.gesture === gesture }) {
                popGestureStates.append((gesture, gesture.isEnabled))
            }
            gesture.isEnabled = false
        }
    }

    private func updateActivity() {
        let visible = isVisible && !shouldExit
        let active = visible && isApplicationActive
        // Stop the feed before store notifications can otherwise start another automatic entry during dismissal.
        if !visible { feedView.setActive(false) }
        listStore.setActive(active)
        feedView.setApplicationActive(isApplicationActive)
        if visible { feedView.setActive(true) }
        if active, !listStore.state.hasLoaded, !listStore.state.isLoading { listStore.refresh() }
    }

    @objc private func closeRoom() {
        shouldExit = true
        updateActivity()
        returnToGrid()
    }

    private func returnToGrid() {
        guard let navigationController, navigationController.topViewController === self else { return }
        if let coordinator = navigationController.transitionCoordinator {
            coordinator.animate(alongsideTransition: nil) { [weak self] _ in
                DispatchQueue.main.async { self?.returnToGrid() }
            }
            return
        }
        navigationController.popViewController(animated: true)
    }

    @objc private func applicationDidEnterBackground() {
        isApplicationActive = false
        updateActivity()
    }

    @objc private func applicationDidBecomeActive() {
        isApplicationActive = true
        updateActivity()
    }
}

extension LiveInfo { var isVoiceRoom: Bool { liveID.hasPrefix("voice_") } }

final class LiveHomeVoiceRoomViewController: UIViewController {
    private let voiceView: VoiceLoungeView

    init(liveID: String) {
        voiceView = VoiceLoungeView(mode: .join(liveID: liveID))
        super.init(nibName: nil, bundle: nil)
        voiceView.onClose = { [weak self] in self?.goBack() }
        voiceView.onSwitchLive = { [weak self] info in self?.switchTo(info) }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func loadView() { view = voiceView }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        navigationController?.interactivePopGestureRecognizer?.isEnabled = true
        navigationController?.interactivePopGestureRecognizer?.delegate = self
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if parent == nil || isMovingFromParent || isBeingDismissed || navigationController?.isBeingDismissed == true {
            voiceView.release()
        }
    }

    private func switchTo(_ info: LiveInfo) {
        guard let navigationController else { return }
        voiceView.release()
        let next: UIViewController =
            info.isVoiceRoom
            ? LiveHomeVoiceRoomViewController(liveID: info.liveID)
            : PlayerViewController(route: PlayerPageRoute(liveID: info.liveID, autoEnterRoom: true))
        var stack = navigationController.viewControllers
        if let index = stack.firstIndex(of: self) { stack[index] = next } else { stack.append(next) }
        navigationController.setViewControllers(stack, animated: true)
    }

    private func goBack() {
        if let navigationController, navigationController.viewControllers.count > 1 {
            navigationController.popViewController(animated: true)
        } else {
            dismiss(animated: true)
        }
    }
}

extension LiveHomeVoiceRoomViewController: UIGestureRecognizerDelegate {
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        (navigationController?.viewControllers.count ?? 0) > 1
    }
}

/// The App owns card expansion and exit fading; PlayerView receives no navigation or transition responsibilities.
final class LiveHomeRoomTransition: NSObject, UIViewControllerAnimatedTransitioning {
    private let isPresenting: Bool
    private let source: LiveHomeCardTransitionSource?

    init(isPresenting: Bool, source: LiveHomeCardTransitionSource? = nil) {
        self.isPresenting = isPresenting
        self.source = source
    }

    private var expandsCard: Bool { isPresenting && source != nil && !UIAccessibility.isReduceMotionEnabled }

    func transitionDuration(using transitionContext: UIViewControllerContextTransitioning?) -> TimeInterval {
        expandsCard ? 0.22 : 0.16
    }

    func animateTransition(using context: UIViewControllerContextTransitioning) {
        guard let fromView = context.view(forKey: .from), let toView = context.view(forKey: .to),
            let destination = context.viewController(forKey: .to)
        else {
            context.completeTransition(false)
            return
        }
        let container = context.containerView
        toView.frame = context.finalFrame(for: destination)
        if isPresenting {
            container.addSubview(toView)
        } else {
            container.insertSubview(toView, belowSubview: fromView)
        }
        toView.layoutIfNeeded()

        guard expandsCard, let source else {
            toView.alpha = isPresenting ? 0 : 1
            UIView.animate(
                withDuration: transitionDuration(using: context), delay: 0, options: [.curveEaseInOut],
                animations: { if self.isPresenting { toView.alpha = 1 } else { fromView.alpha = 0 } },
                completion: { _ in
                    toView.alpha = 1
                    fromView.alpha = 1
                    if context.transitionWasCancelled, self.isPresenting { toView.removeFromSuperview() }
                    context.completeTransition(!context.transitionWasCancelled)
                })
            return
        }

        // The viewport crops a partially visible card without exposing content under the header or bottom bar.
        let sourceFrame = container.convert(source.frameInWindow, from: container.window)
        let visibleFrame = container.convert(source.visibleFrameInWindow, from: container.window)
        let viewport = UIView(frame: visibleFrame)
        viewport.accessibilityIdentifier = "home.live.transition.card"
        viewport.isUserInteractionEnabled = false
        viewport.clipsToBounds = true
        let cover = UIImageView(image: source.coverImage)
        cover.frame = sourceFrame.offsetBy(dx: -visibleFrame.minX, dy: -visibleFrame.minY)
        cover.contentMode = .scaleAspectFill
        cover.backgroundColor = source.backgroundColor
        cover.layer.cornerRadius = source.cornerRadius
        cover.clipsToBounds = true
        viewport.addSubview(cover)
        let snapshot = source.snapshot
        snapshot?.frame = cover.bounds
        if let snapshot { cover.addSubview(snapshot) }
        container.addSubview(viewport)
        toView.alpha = 0

        UIView.animateKeyframes(
            withDuration: transitionDuration(using: context), delay: 0, options: [.calculationModeCubic],
            animations: {
                UIView.addKeyframe(withRelativeStartTime: 0, relativeDuration: 1) {
                    viewport.frame = toView.frame
                    cover.frame = CGRect(origin: .zero, size: toView.bounds.size)
                    cover.layer.cornerRadius = 0
                }
                // Keep card text at its original size as it fades; room controls appear at their final size.
                UIView.addKeyframe(withRelativeStartTime: 0, relativeDuration: 0.30) { snapshot?.alpha = 0 }
                UIView.addKeyframe(withRelativeStartTime: 0.75, relativeDuration: 0.25) { toView.alpha = 1 }
                UIView.addKeyframe(withRelativeStartTime: 0.85, relativeDuration: 0.15) { viewport.alpha = 0 }
            },
            completion: { _ in
                viewport.removeFromSuperview()
                toView.alpha = 1
                if context.transitionWasCancelled { toView.removeFromSuperview() }
                context.completeTransition(!context.transitionWasCancelled)
            })
    }
}
