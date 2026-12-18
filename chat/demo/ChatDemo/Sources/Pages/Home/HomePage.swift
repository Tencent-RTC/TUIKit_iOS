import AtomicXCore
import TUIChatKit
import Combine
import UIKit

/// 主页容器。底部 tab 栏使用自定义视图 `HomeTabBarView`（对齐 Android 的均分 + 分割线样式），
/// 不使用系统 UITabBar —— iOS 26 起系统 tab bar 是悬浮胶囊，与其他端不一致。
internal final class HomeTabBarController: UIViewController {
    internal static let tabIconSize: CGFloat = 28
    /// Bottom gap under the tab items when the device has no system bottom inset (no Home indicator).
    private static let minimumTabBarBottomGap: CGFloat = 5



    #if !BUILDAPPSTORE
    private static let showCallsTabKey = "show_calls_tab"

    internal static let isCallsTabAvailable: Bool = makeRecentCallsPage() != nil
    #endif

    internal static var isCallsTabVisible: Bool {
        #if BUILDAPPSTORE
        return false
        #else
        guard isCallsTabAvailable else { return false }
        guard UserDefaults.standard.object(forKey: showCallsTabKey) != nil else { return true }
        return UserDefaults.standard.bool(forKey: showCallsTabKey)
        #endif
    }


    internal static var chatsTabIndex: Int {
        return 0
    }

    internal static var contactsTabIndex: Int {
        return isCallsTabVisible ? 2 : 1
    }

    internal let conversationListStore = ConversationListStore.create()
    internal var cancellables = Set<AnyCancellable>()
    internal var chatsCoordinator: ChatFlowCoordinator?
    internal var contactsCoordinator: ChatFlowCoordinator?
    internal weak var chatsNavigationController: UINavigationController?
    internal weak var contactsNavigationController: UINavigationController?
    internal var friendApplicationUnreadCount = 0
    internal var groupApplicationUnreadCount = 0
    internal let messageUnreadBadge = TabUnreadBadgeView()
    internal let contactsUnreadBadge = TabUnreadBadgeView()
    internal var isDraggingMessageBadge = false
    internal var isClearingMessageBadge = false
    internal var displayedMessageUnreadCount: Int
    internal private(set) var hasRebuiltTabsAfterFirstAppearance = false
    internal var pushNavigationRequest: Date?
    /// 自定义底部 tab 栏（替代系统 UITabBar）。
    internal let customTabBar = HomeTabBarView()
    internal private(set) var tabViewControllers: [UIViewController] = []
    /// nil 表示首次进入（如登录后），默认选中「消息」tab；重建（切语言/主色）时传入原选中项。
    private let initialSelectedIndex: Int?
    private var isContainerVisible = false
    private weak var appearedChild: UIViewController?
    private var isChildAppearancePending = false

    internal var selectedIndex: Int = 0 {
        didSet {
            guard oldValue != selectedIndex else { return }
            applySelection()
        }
    }

    internal var selectedViewController: UIViewController? {
        tabViewControllers.indices.contains(selectedIndex) ? tabViewControllers[selectedIndex] : nil
    }

    internal var viewControllers: [UIViewController] {
        get { tabViewControllers }
        set {
            transitionAppearance(to: nil)
            detachAllTabViewControllers()
            tabViewControllers = newValue
            applySelection()
        }
    }

    internal init(initialSelectedIndex: Int? = nil, initialMessageUnreadCount: Int = 0) {
        self.initialSelectedIndex = initialSelectedIndex
        self.displayedMessageUnreadCount = initialMessageUnreadCount
        super.init(nibName: nil, bundle: nil)
    }

    internal required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    internal override func loadView() {
        let root = UIView()
        root.backgroundColor = TUIChatKitTheme.colors.bgColorDefault
        view = root

        customTabBar.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(customTabBar)
        NSLayoutConstraint.activate([
            customTabBar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            customTabBar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            customTabBar.bottomAnchor.constraint(equalTo: root.bottomAnchor)
        ])
        customTabBar.onSelectItem = { [weak self] index in
            guard let self, self.tabViewControllers.indices.contains(index), index != self.selectedIndex else { return }
            self.selectedIndex = index
        }
    }

    internal override func viewDidLoad() {
        super.viewDidLoad()
        // 必须先定下选中项再重建：重建时只会挂载并加载「选中」的那一页，
        // 否则默认下标 0（AI 助手）会被提前加载，趁登录未就绪时去请求助手目录。
        selectedIndex = max(initialSelectedIndex ?? Self.chatsTabIndex, 0)
        rebuildTabs()
        let maxIndex = max(tabViewControllers.count - 1, 0)
        if selectedIndex > maxIndex {
            selectedIndex = maxIndex
        }
        applySelection()
        updateTabBarAppearance()
        configureUnreadBadges()
        observeMessageUnreadCount()
        observeContactApplicationUnreadCounts()
        observeThemeChanges()
        conversationListStore.loadConversations(option: nil, completion: nil)
    }

    /// 与 UITabBarController 一致：只向选中的 tab 页转发 viewWillAppear/viewDidAppear，
    /// 否则未选中的 tab（尤其是 AI 助手页）会在登录刚完成时就提前加载并请求数据。
    internal override var shouldAutomaticallyForwardAppearanceMethods: Bool { false }

    internal override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        isContainerVisible = true
        if let selected = selectedViewController {
            appearedChild = selected
            selected.beginAppearanceTransition(true, animated: animated)
            isChildAppearancePending = true
        }
        updateTabBarAppearance()
        view.layoutIfNeeded()
        updateUnreadBadgePositions()
    }

    internal override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if let child = appearedChild {
            if isChildAppearancePending {
                child.endAppearanceTransition()
                isChildAppearancePending = false
            }
            child.beginAppearanceTransition(false, animated: animated)
            isChildAppearancePending = true
        }
    }

    internal override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isChildAppearancePending {
            appearedChild?.endAppearanceTransition()
            isChildAppearancePending = false
        }
        appearedChild = nil
        isContainerVisible = false
    }

    internal override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if isChildAppearancePending {
            appearedChild?.endAppearanceTransition()
            isChildAppearancePending = false
        }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.preparePushNavigation()
            self.updateTabBarAppearance()
            self.customTabBar.setNeedsLayout()
        }
    }

    internal override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        updateUnreadBadgePositions()
    }

    /// 子页面内容需要避开的底部高度：tab 栏内容区 + 底部安全区（与 bar 的实际高度一致）。
    internal var tabBarOccupiedHeight: CGFloat {
        HomeTabBarView.contentHeight + additionalSafeAreaInsets.bottom
    }

    internal override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        // With a system inset (Home indicator) the tab bar already sits above it; without one,
        // reserve a minimum gap so the titles do not touch the screen edge.
        let systemBottomInset = view.safeAreaInsets.bottom - additionalSafeAreaInsets.bottom
        let extraBottom = systemBottomInset > 0 ? 0 : Self.minimumTabBarBottomGap
        if additionalSafeAreaInsets.bottom != extraBottom {
            additionalSafeAreaInsets.bottom = extraBottom
        }
        customTabBar.bottomInset = systemBottomInset + extraBottom
        refreshTabBarVisibility()
    }

    #if !BUILDAPPSTORE
    internal func setCallsTabVisible(_ visible: Bool) {
        let previous = Self.isCallsTabVisible
        UserDefaults.standard.set(visible, forKey: Self.showCallsTabKey)
        guard Self.isCallsTabVisible != previous else { return }
        let selectedWasSettings = selectedIndex == tabViewControllers.count - 1
        rebuildTabs()
        messageUnreadBadge.hasAnchoredPosition = false
        contactsUnreadBadge.hasAnchoredPosition = false
        if selectedWasSettings {
            selectedIndex = tabViewControllers.count - 1
        } else {
            selectedIndex = min(selectedIndex, tabViewControllers.count - 1)
        }
        applySelection()
        updateTabBarAppearance()
    }
    #endif

    internal func preparePushNavigation() {
        if !hasRebuiltTabsAfterFirstAppearance {
            hasRebuiltTabsAfterFirstAppearance = true
            let previousSelectedIndex = selectedIndex
            rebuildTabs()
            let maxIndex = max(tabViewControllers.count - 1, 0)
            selectedIndex = min(max(previousSelectedIndex, 0), maxIndex)
            applySelection()
            updateTabBarAppearance()
        }
    }

    // MARK: - Child controllers

    /// 懒挂载：第一次被选中时才 addChild / 加载 view（与 UITabBarController 一致），之后切换只切显隐。
    private func attachTabViewController(_ child: UIViewController) {
        guard child.parent !== self else { return }
        addChild(child)
        child.view.translatesAutoresizingMaskIntoConstraints = false
        view.insertSubview(child.view, belowSubview: customTabBar)
        NSLayoutConstraint.activate([
            child.view.topAnchor.constraint(equalTo: view.topAnchor),
            child.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            child.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            child.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        child.didMove(toParent: self)
    }

    private func detachAllTabViewControllers() {
        for child in tabViewControllers where child.parent === self {
            child.willMove(toParent: nil)
            child.view.removeFromSuperview()
            child.removeFromParent()
        }
    }

    /// 把「当前可见」的外观回调从旧页切到新页（容器不可见时不处理，等容器出现时再补）。
    private func transitionAppearance(to newChild: UIViewController?) {
        guard isContainerVisible, appearedChild !== newChild else { return }
        if isChildAppearancePending {
            appearedChild?.endAppearanceTransition()
            isChildAppearancePending = false
        }
        if let old = appearedChild {
            old.beginAppearanceTransition(false, animated: false)
            old.endAppearanceTransition()
        }
        appearedChild = newChild
        if let new = newChild {
            new.beginAppearanceTransition(true, animated: false)
            new.endAppearanceTransition()
        }
    }

    private func applySelection() {
        guard tabViewControllers.indices.contains(selectedIndex) else { return }
        let selected = tabViewControllers[selectedIndex]
        attachTabViewController(selected)
        for child in tabViewControllers where child.parent === self {
            child.view.isHidden = child !== selected
        }
        view.bringSubviewToFront(customTabBar)
        customTabBar.setSelectedIndex(selectedIndex)
        // 先同步 tab 栏显隐与底部 inset，再让新页出现，保证页面首次布局就拿到正确的 safe area。
        refreshTabBarVisibility()
        transitionAppearance(to: selected)
        refreshUnreadBadgesAfterTabLayout()
    }
}
