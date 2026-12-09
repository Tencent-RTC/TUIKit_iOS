import AtomicXCore
import UIKit

@MainActor public final class PlayerViewController: UIViewController, LandscapeOrientationHosting {
    public var onLoginRequired: (() -> Void)?

    private let route: PlayerPageRoute
    private let liveListView: LiveListView
    private let liveListStore = LiveListStore.shared
    private let pageSize = 6
    private var isLoading = false
    private var loadMorePending = false
    private var hasFirstDataLoaded = false
    private var previousIdleTimerDisabled: Bool?
    private var floatingLiveID: String?

    public init(route: PlayerPageRoute) {
        self.route = route
        self.liveListView = LiveListView(liveID: route.liveID, autoEnterRoom: route.autoEnterRoom)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override public func loadView() { view = liveListView }

    override public func viewDidLoad() {
        super.viewDidLoad()
        liveListView.onClose = { [weak self] in self?.closePage() }
        liveListView.onLoadMore = { [weak self] in self?.fetchData() }
        liveListView.setData(liveListStore.state.value.liveList)
        guard ensureLoggedIn() else { return }
        guard !(route.autoEnterRoom && route.liveID.isEmpty) else {
            closePage()
            return
        }
        fetchData(isRefresh: true)
    }

    override public var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    var playerInterfaceOrientationMask: UIInterfaceOrientationMask = .portrait

    override public var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        playerInterfaceOrientationMask
    }

    override public var shouldAutorotate: Bool { true }

    override public func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        navigationController?.interactivePopGestureRecognizer?.isEnabled = true
        navigationController?.interactivePopGestureRecognizer?.delegate = self
        if previousIdleTimerDisabled == nil {
            previousIdleTimerDisabled = UIApplication.shared.isIdleTimerDisabled
            UIApplication.shared.isIdleTimerDisabled = true
        }
    }

    override public func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if let previousIdleTimerDisabled {
            UIApplication.shared.isIdleTimerDisabled = previousIdleTimerDisabled
            self.previousIdleTimerDisabled = nil
        }
    }

    func prepareForFloating(liveID: String) {
        floatingLiveID = liveID
        loadMorePending = false
    }

    override public func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard ensureLoggedIn() else { return }
        FloatingPlayerManager.releaseUnclaimed(restoreID: route.restoreID)
    }

    override public func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isMovingFromParent || navigationController == nil {
            FloatingPlayerManager.releaseUnclaimed(restoreID: route.restoreID)
        }
    }

    deinit {
        let restoreID = route.restoreID
        Task { @MainActor in
            FloatingPlayerManager.releaseUnclaimed(restoreID: restoreID)
            LiveKitLog.info("[PiP] PlayerViewController released restoreID=\(restoreID)")
        }
    }

    private func ensureLoggedIn() -> Bool {
        let userID = LoginStore.shared.state.value.loginUserInfo?.userID ?? ""
        guard !userID.isEmpty else {
            onLoginRequired?()
            closePage()
            return false
        }
        return true
    }

    private func fetchData(isRefresh: Bool = false) {
        guard floatingLiveID == nil, ensureLoggedIn() else { return }
        guard !isLoading else {
            if !isRefresh { loadMorePending = true }
            return
        }
        let refresh = isRefresh || !hasFirstDataLoaded
        let cursor = refresh ? "" : liveListStore.state.value.liveListCursor
        guard refresh || !cursor.isEmpty else { return }
        isLoading = true
        liveListStore.fetchLiveList(cursor: cursor, count: pageSize) { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isLoading = false
                guard self.floatingLiveID == nil else {
                    self.loadMorePending = false
                    return
                }
                switch result {
                case .success:
                    self.hasFirstDataLoaded = true
                    self.liveListView.setData(self.liveListStore.state.value.liveList)
                    let shouldLoadMore = self.loadMorePending && !self.liveListStore.state.value.liveListCursor.isEmpty
                    self.loadMorePending = false
                    if shouldLoadMore { self.fetchData() }
                case .failure:
                    self.loadMorePending = false
                    LiveToast.show(LiveKitResources.localizedString("tuilivekit.player.operation_failed"))
                }
            }
        }
    }

    private func closePage() {
        if let navigationController, navigationController.viewControllers.count > 1 {
            navigationController.popViewController(animated: true)
        } else {
            dismiss(animated: true)
        }
    }
}

@MainActor extension PlayerViewController: UIGestureRecognizerDelegate {
    public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        (navigationController?.viewControllers.count ?? 0) > 1
    }
}
