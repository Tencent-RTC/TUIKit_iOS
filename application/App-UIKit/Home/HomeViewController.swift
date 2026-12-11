import AtomicXCore
import Combine
import TUICallKit_Swift
import TUIChatKit
import TUIRoomKit
import UIKit

// 五个功能分支共用底部导航，各分支保留独立导航栈。
final class HomeViewController: UIViewController, UINavigationControllerDelegate {
    private let liveController = LiveHomeViewController()
    private var branchNavigationControllers: [HomeTab: HomeTabNavigationController] = [:]
    private let conversationStore = ConversationListStore.create()
    private var subscriptions = Set<AnyCancellable>()
    private let tabBar = HomeTabBar()
    private let navigationBackground = UIView()
    private var contentBottomConstraint: NSLayoutConstraint?
    private var contentUsesFullHeight = true
    private static var roomInterfaceStyle: UIUserInterfaceStyle = .unspecified
    private var selectedTab: HomeTab = .live
    private var isSwitchingTab = false
    private var isRoomPresented = false
    private var liveInteractionEnabled = true

    private var selectedController: UIViewController { controller(for: selectedTab) }

    private func controller(for tab: HomeTab) -> UIViewController {
        if tab == .live { return liveController }
        if let navigation = branchNavigationControllers[tab] { return navigation }
        let root: UIViewController
        switch tab {
        case .meeting:
            let room = RoomHomeViewController()
            room.onLoggedOut = { (UIApplication.shared.delegate as? AppDelegate)?.showLoginViewController() }
            root = room
        case .call: root = CallEntryViewController()
        case .messages: root = HomeMessagesViewController()
        case .profile: root = MineViewController()
        case .live: return liveController
        }
        let navigation = HomeTabNavigationController(rootViewController: root)
        navigation.overrideUserInterfaceStyle = tab == .meeting ? .unspecified : .light
        navigation.setNavigationBarHidden(tab != .call, animated: false)
        navigation.delegate = self
        navigation.onTransition = { [weak self, weak navigation] page in
            guard let self, let navigation, self.selectedTab == .meeting,
                navigation === self.branchNavigationControllers[self.selectedTab] else { return }
            self.updateNavigationVisibility(page: page)
        }
        branchNavigationControllers[tab] = navigation
        return navigation
    }

    override var childForStatusBarStyle: UIViewController? { selectedController }
    override var childForStatusBarHidden: UIViewController? { selectedController }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }
    override var shouldAutorotate: Bool { false }

    override func viewDidLoad() {
        super.viewDidLoad()
        NotificationCenter.default.publisher(for: Notification.Name("RoomKitThemeDidChange"))
            .compactMap { notification -> UIUserInterfaceStyle? in
                guard let rawValue = notification.userInfo?["interfaceStyle"] as? Int else { return nil }
                return UIUserInterfaceStyle(rawValue: rawValue)
            }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] style in
                guard let self else { return }
                Self.roomInterfaceStyle = style
                self.updateTheme()
                self.setNeedsStatusBarAppearanceUpdate()
            }
            .store(in: &subscriptions)
        updateTheme()

        addChild(liveController)
        liveController.view.translatesAutoresizingMaskIntoConstraints = false
        tabBar.translatesAutoresizingMaskIntoConstraints = false
        navigationBackground.translatesAutoresizingMaskIntoConstraints = false
        navigationBackground.backgroundColor = view.backgroundColor
        navigationBackground.accessibilityIdentifier = "home.tab.background"
        view.addSubview(liveController.view)
        // The bottom navigation covers the full-size video, including the Home Indicator area.
        view.addSubview(navigationBackground)
        view.addSubview(tabBar)
        NSLayoutConstraint.activate([
            navigationBackground.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            navigationBackground.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            navigationBackground.topAnchor.constraint(equalTo: tabBar.topAnchor),
            navigationBackground.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            tabBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tabBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tabBar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            tabBar.heightAnchor.constraint(equalToConstant: 56),
        ])
        constrainContent(liveController, tab: .live)
        liveController.didMove(toParent: self)
        liveController.onRoomPresentationChanged = { [weak self] presented in
            guard let self else { return }
            self.isRoomPresented = presented
            self.updateNavigationVisibility()
        }
        liveController.onInteractionEnabledChanged = { [weak self] enabled in
            guard let self else { return }
            self.liveInteractionEnabled = enabled
            self.tabBar.isUserInteractionEnabled = self.selectedTab != .live || enabled
        }
        tabBar.onSelectTab = { [weak self] tab in self?.selectTab(tab) }
        bindSharedState()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
        setNeedsStatusBarAppearanceUpdate()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        restoreLivePreviewAfterPlayerPage()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        guard previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle else { return }
        updateTheme()
        setNeedsStatusBarAppearanceUpdate()
    }

    func restoreLivePreviewAfterPlayerPage() {
        if selectedTab == .live { liveController.restorePreviewAfterPlayerPage() }
    }

    private func selectTab(_ tab: HomeTab) {
        guard tab != selectedTab, !isSwitchingTab, !isRoomPresented, selectedTab != .live || liveInteractionEnabled,
            navigationController?.topViewController === self, navigationController?.transitionCoordinator == nil,
            selectedController.transitionCoordinator == nil, selectedController.presentedViewController == nil,
            !tabBar.isHidden,
            (branchNavigationControllers[selectedTab]?.topViewController as? CallEntryViewController)?
                .isCallRequestPending != true
        else { return }
        isSwitchingTab = true
        let previous = selectedController
        let next = controller(for: tab)
        UIView.performWithoutAnimation {
            previous.view.endEditing(true)
            view.layoutIfNeeded()
            previous.willMove(toParent: nil)
            previous.beginAppearanceTransition(false, animated: false)
            addChild(next)
            next.beginAppearanceTransition(true, animated: false)
            // Lay out the incoming page behind the current page before exposing it.
            view.insertSubview(next.view, belowSubview: previous.view)
            constrainContent(next, tab: tab)
            selectedTab = tab
            updateTheme()
            view.layoutIfNeeded()
            next.view.layoutIfNeeded()
            previous.view.removeFromSuperview()
            previous.endAppearanceTransition()
            previous.removeFromParent()
            next.didMove(toParent: self)
            next.endAppearanceTransition()
            setNeedsStatusBarAppearanceUpdate()
        }
        isSwitchingTab = false
    }

    private func constrainContent(_ controller: UIViewController, tab: HomeTab) {
        controller.view.translatesAutoresizingMaskIntoConstraints = false
        contentBottomConstraint?.isActive = false
        contentUsesFullHeight = tab == .live || hidesTabBar(for: tab)
        let bottom = controller.view.bottomAnchor.constraint(
            equalTo: contentUsesFullHeight ? view.bottomAnchor : tabBar.topAnchor)
        contentBottomConstraint = bottom
        NSLayoutConstraint.activate([
            controller.view.topAnchor.constraint(equalTo: view.topAnchor),
            controller.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            controller.view.trailingAnchor.constraint(equalTo: view.trailingAnchor), bottom,
        ])
    }

    private var isDarkAppearance: Bool {
        if overrideUserInterfaceStyle != .unspecified {
            return overrideUserInterfaceStyle == .dark
        }
        let systemStyle = viewIfLoaded?.window?.traitCollection.userInterfaceStyle ?? traitCollection.userInterfaceStyle
        return systemStyle == .dark
    }

    private func updateTheme(page: UIViewController? = nil) {
        switch selectedTab {
        case .live: overrideUserInterfaceStyle = .dark
        case .meeting: overrideUserInterfaceStyle = Self.roomInterfaceStyle
        case .call, .messages, .profile: overrideUserInterfaceStyle = .light
        }
        let pageBackground: UIColor? =
            selectedTab != .live
            ? (page ?? branchNavigationControllers[selectedTab]?.topViewController)?.view.backgroundColor : nil
        tabBar.setSelectedTab(selectedTab, backgroundColor: pageBackground,
            isDarkAppearance: isDarkAppearance)
        view.backgroundColor = tabBar.backgroundColor
        navigationBackground.backgroundColor = tabBar.backgroundColor
        tabBar.isUserInteractionEnabled = selectedTab != .live || liveInteractionEnabled
        updateNavigationVisibility(page: page)
    }

    func navigationController(
        _ navigationController: UINavigationController, willShow viewController: UIViewController, animated: Bool
    ) {
        guard navigationController === branchNavigationControllers[selectedTab] else { return }
        if selectedTab == .messages {
            navigationController.setNavigationBarHidden(
                !(viewController is SystemNavigationBarPage), animated: animated)
        }
        updateTheme(page: viewController)
    }

    func navigationController(
        _ navigationController: UINavigationController, didShow viewController: UIViewController, animated: Bool
    ) {
        // Also restore the actual page color after an interactive back gesture is cancelled.
        guard navigationController === branchNavigationControllers[selectedTab] else { return }
        if selectedTab == .messages {
            navigationController.setNavigationBarHidden(!(viewController is SystemNavigationBarPage), animated: false)
        }
        updateTheme(page: viewController)
        setNeedsStatusBarAppearanceUpdate()
    }

    private func hidesTabBar(for tab: HomeTab, page: UIViewController? = nil) -> Bool {
        if tab == .live { return isRoomPresented }
        guard let navigation = branchNavigationControllers[tab], let top = page ?? navigation.topViewController else {
            return false
        }
        if tab == .messages { return top !== navigation.viewControllers.first }
        if tab == .meeting, let first = navigation.viewControllers.first {
            if top is MeetingViewController { return true }
            if top === first { return false }
            if top.hidesBottomBarWhenPushed { return true }
            return top is RoomScheduleViewController || top is RoomScheduleDetailViewController
        }
        return false
    }

    private func updateNavigationVisibility(page: UIViewController? = nil) {
        let hidden = hidesTabBar(for: selectedTab, page: page)
        tabBar.isHidden = hidden
        navigationBackground.isHidden = hidden
        let fullHeight = selectedTab == .live || hidden
        if contentBottomConstraint != nil, fullHeight != contentUsesFullHeight {
            contentBottomConstraint?.isActive = false
            contentUsesFullHeight = fullHeight
            contentBottomConstraint = selectedController.view.bottomAnchor.constraint(
                equalTo: fullHeight ? view.bottomAnchor : tabBar.topAnchor)
            contentBottomConstraint?.isActive = true
            view.layoutIfNeeded()
        }
    }

    private func bindSharedState() {
        // Initialize the existing incoming-call UI even before the call tab is first opened.
        applyCallFacadeSettings()
        enableCallMultiDeviceAbility()
        CallStore.shared.state.subscribe(StatePublisherSelector { !$0.activeCall.callId.isEmpty }).removeDuplicates()
            .receive(on: DispatchQueue.main).sink { [weak self] active in
                self?.liveController.setPlaybackInterrupted(active)
            }.store(in: &subscriptions)
        conversationStore.state.subscribe(StatePublisherSelector(keyPath: \ConversationListState.totalUnreadCount))
            .receive(on: DispatchQueue.main).sink { [weak self] count in self?.tabBar.setUnreadCount(Int(count)) }
            .store(in: &subscriptions)
        conversationStore.loadConversations(option: nil, completion: nil)
    }

    private func applyCallFacadeSettings() {
        let state = CallEntryState.shared
        let facade = TUICallKit.createInstance()
        facade.enableMuteMode(enable: state.muteModeEnabled)
        facade.enableIncomingBanner(enable: state.bannerOn)
        facade.enableFloatWindow(enable: state.showFloatButton)
        facade.enableVirtualBackground(enable: state.blurBackgroundOn)
        facade.enableAITranscriber(enable: state.captionOn)
    }

    private func enableCallMultiDeviceAbility() {
        let request: [String: Any] = ["api": "enableMultiDeviceAbility", "params": ["enabled": true]]
        guard let data = try? JSONSerialization.data(withJSONObject: request),
              let jsonStr = String(data: data, encoding: .utf8) else { return }
        CallStore.shared.callExperimentalAPI(jsonStr: jsonStr)
    }
}

private final class HomeTabNavigationController: AppNavigationController {
    var onTransition: ((UIViewController) -> Void)?
    override var childForStatusBarStyle: UIViewController? { topViewController }
    override var childForStatusBarHidden: UIViewController? { topViewController }

    override func pushViewController(_ viewController: UIViewController, animated: Bool) {
        onTransition?(viewController)
        super.pushViewController(viewController, animated: animated)
    }

    override func popViewController(animated: Bool) -> UIViewController? {
        if viewControllers.count >= 2 { onTransition?(viewControllers[viewControllers.count - 2]) }
        return super.popViewController(animated: animated)
    }
}

// 首页导航将状态栏样式交给当前页面；登录导航继续使用 AppNavigationController。
final class HomeNavigationController: AppNavigationController, UINavigationControllerDelegate {
    override var childForStatusBarStyle: UIViewController? { topViewController }
    override var childForStatusBarHidden: UIViewController? { topViewController }

    override func viewDidLoad() {
        super.viewDidLoad()
        delegate = self
    }

    func navigationController(
        _ navigationController: UINavigationController,
        animationControllerFor operation: UINavigationController.Operation, from fromVC: UIViewController,
        to toVC: UIViewController
    ) -> UIViewControllerAnimatedTransitioning? {
        if operation == .push, let player = toVC as? LiveHomePlayerViewController {
            return LiveHomeRoomTransition(isPresenting: true, source: player.takeEntryTransitionSource())
        }
        if operation == .pop, fromVC is LiveHomePlayerViewController {
            return LiveHomeRoomTransition(isPresenting: false)
        }
        return nil
    }

    func navigationController(
        _ navigationController: UINavigationController, didShow viewController: UIViewController, animated: Bool
    ) { (viewController as? HomeViewController)?.restoreLivePreviewAfterPlayerPage() }
}
