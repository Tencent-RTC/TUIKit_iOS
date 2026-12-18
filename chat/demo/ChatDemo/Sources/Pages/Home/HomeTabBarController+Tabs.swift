import AtomicXCore
import TUIChatKit
#if !BUILDAPPSTORE && DEMO_LEGACY_TUICALLKIT
import TUICore
#endif
import UIKit

extension HomeTabBarController {
    internal static var tabIconBaseNames: [String] {
        var names: [String] = []
        names.append("tab_chat")
        if isCallsTabVisible {
            names.append("tab_calls")
        }
        names.append(contentsOf: ["tab_contact", "tab_setting"])
        return names
    }

    internal func rebuildTabs() {
        var tabs: [UIViewController] = []
        tabs.append(makeConversationsTab())
        #if !BUILDAPPSTORE
        if Self.isCallsTabVisible, let callsTab = makeCallsTab() {
            tabs.append(callsTab)
        }
        #endif
        tabs.append(contentsOf: [makeContactsTab(), makeSettingsTab()])
        viewControllers = tabs
    }


    #if !BUILDAPPSTORE
    internal static func makeRecentCallsPage() -> UIViewController? {
        #if DEMO_LEGACY_TUICALLKIT
        let param: [AnyHashable: Any] = [
            TUICore_TUICallingObjectFactory_RecordCallsVC_UIStyle: TUICore_TUICallingObjectFactory_RecordCallsVC_UIStyle_Minimalist
        ]
        return TUICore.createObject(
            TUICore_TUICallingObjectFactory,
            key: TUICore_TUICallingObjectFactory_RecordCallsVC,
            param: param
        ) as? UIViewController
        #else
        return nil
        #endif
    }

    private func makeCallsTab() -> UIViewController? {
        guard let page = Self.makeRecentCallsPage() else { return nil }
        page.tabBarItem = UITabBarItem(
            title: LocalizedDemoString("TabCalls"),
            image: UIImage(named: "tab_calls"),
            tag: 1
        )
        return page
    }
    #endif

    private func makeConversationsTab() -> UIViewController {
        let coordinator = ChatFlowCoordinator()
        weak var chatNavigationController: HiddenBarNavigationController?
        let page = ConversationsPage(
            config: DemoPageConfigs.makeConversationsConfig(),
            onConversationClick: { [weak coordinator] info in
                if info.conversation.conversationID == CustomerServiceManager.customerServiceConversationID,
                   let source = chatNavigationController?.topViewController {
                    CustomerServiceManager.openCustomerServiceChat(from: source)
                    return
                }
                coordinator?.pushChat(info.conversation, locateMessage: info.locateMessage)
            }
        )
        let navigationController = makeTabNavigationController(root: page)
        chatNavigationController = navigationController
        coordinator.navigationController = navigationController
        navigationController.tabBarItem = UITabBarItem(
            title: LocalizedDemoString("TabChats"),
            image: UIImage(named: "tab_chat"),
            tag: 0
        )
        chatsCoordinator = coordinator
        chatsNavigationController = navigationController
        return navigationController
    }

    private func makeContactsTab() -> UIViewController {
        let coordinator = ChatFlowCoordinator()
        let page = ContactsPage(
            config: DemoPageConfigs.makeContactsConfig(),
            onContactClick: { [weak coordinator] contact in
                coordinator?.pushChat(Self.makeContactConversation(from: contact))
            },
            onGroupClick: { [weak coordinator] group in
                coordinator?.pushChat(Self.makeGroupConversation(from: group))
            }
        )
        let navigationController = makeTabNavigationController(root: page)
        coordinator.navigationController = navigationController
        navigationController.tabBarItem = UITabBarItem(
            title: LocalizedDemoString("TabContacts"),
            image: UIImage(named: "tab_contact"),
            tag: 1
        )
        contactsCoordinator = coordinator
        contactsNavigationController = navigationController
        return navigationController
    }

    private func makeSettingsTab() -> UIViewController {
        let page = SettingsViewController()
        let navigationController = makeTabNavigationController(root: page)
        navigationController.tabBarItem = UITabBarItem(
            title: LocalizedDemoString("TabSettings"),
            image: UIImage(named: "tab_setting"),
            tag: 2
        )
        return navigationController
    }

    private static func makeGroupConversation(from group: GroupInfo) -> ConversationInfo {
        var conversation = ConversationInfo(conversationID: ChatUtil.getGroupConversationID(group.groupID))
        conversation.type = .group
        conversation.title = group.groupName ?? group.groupID
        conversation.avatarURL = group.avatarURL
        return conversation
    }

    private static func makeContactConversation(from contact: ContactInfo) -> ConversationInfo {
        var conversation = ConversationInfo(conversationID: ChatUtil.getC2CConversationID(contact.userID))
        conversation.type = .c2c
        conversation.title = contact.friendRemark ?? contact.nickname ?? contact.userID
        conversation.avatarURL = contact.avatarURL
        return conversation
    }
}

// MARK: - 自定义 tab 栏的显隐（替代系统 tabBar 的 hidesBottomBarWhenPushed）

extension HomeTabBarController {
    /// 创建带「进入二级页即隐藏 tab 栏」回调的导航控制器。
    /// 与 Android 对齐：二级页面是独立 Activity、天然盖住底部栏，所以这里按栈深度（> 1）判断，
    /// 不依赖各页面自己设置 `hidesBottomBarWhenPushed`（很多页面并没有设置）。
    internal func makeTabNavigationController(root: UIViewController) -> HiddenBarNavigationController {
        let navigation = HiddenBarNavigationController(rootViewController: root)
        navigation.onWillShowPage = { [weak self, weak navigation] isRoot, animated in
            guard let self, let navigation, self.selectedViewController === navigation else { return }
            self.refreshTabBarVisibility(stackIsRoot: isRoot, animated: animated)
        }
        navigation.onDidShowPage = { [weak self, weak navigation] isRoot in
            guard let self, let navigation, self.selectedViewController === navigation else { return }
            self.refreshTabBarVisibility(stackIsRoot: isRoot, animated: false)
        }
        return navigation
    }

    /// 当前选中 tab 的导航栈是否停在二级及以上页面。
    private var isSelectedTabInSecondaryPage: Bool {
        guard let navigation = selectedViewController as? UINavigationController else { return false }
        return navigation.viewControllers.count > 1
    }

    /// - Parameter stackIsRoot: 导航代理传入的「即将显示的是否为根页」；为 nil 时按当前栈深度判断。
    internal func refreshTabBarVisibility(stackIsRoot: Bool? = nil, animated: Bool = false) {
        guard isViewLoaded else { return }
        let hidden = stackIsRoot.map { !$0 } ?? isSelectedTabInSecondaryPage
        let inset = hidden ? 0 : tabBarOccupiedHeight
        for child in tabViewControllers where child.additionalSafeAreaInsets.bottom != inset {
            child.additionalSafeAreaInsets.bottom = inset
        }
        if hidden {
            customTabBar.layer.removeAllAnimations()
            customTabBar.alpha = 1
            customTabBar.isHidden = true
        } else if customTabBar.isHidden {
            // 返回到根页：随转场淡入，避免底栏突兀跳出
            customTabBar.alpha = animated ? 0 : 1
            customTabBar.isHidden = false
            if animated {
                UIView.animate(withDuration: 0.25, animations: { self.customTabBar.alpha = 1 }, completion: { _ in
                    // 动画被转场打断时 completion 也会回调，兜底保证最终是可见的
                    if !self.customTabBar.isHidden { self.customTabBar.alpha = 1 }
                })
            }
        }
        if !hidden {
            updateUnreadBadgePositions()
        }
    }
}
