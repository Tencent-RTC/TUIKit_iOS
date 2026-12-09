import AtomicXCore
import TUIChatKit
import UIKit

/// Embeds the existing Chat Kit pages in the application's messages navigation branch.
final class HomeMessagesViewController: UIViewController {
    private lazy var conversationsPage = ConversationsPage { [weak self] info in self?.openChat(info) }

    override func viewDidLoad() {
        super.viewDidLoad()
        TUIChatKit.LanguageHelper.saveLanguage(Locale.preferredLanguages.first ?? "en")
        let theme = TUIChatKit.ThemeState.shared
        theme.currentTheme = ThemeConfig(mode: .light, primaryColor: theme.currentPrimaryColor)
        view.backgroundColor = TUIChatKitTheme.colors.bgColorOperate
        addChild(conversationsPage)
        view.addSubview(conversationsPage.view)
        conversationsPage.view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            conversationsPage.view.topAnchor.constraint(equalTo: view.topAnchor),
            conversationsPage.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            conversationsPage.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            conversationsPage.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        conversationsPage.didMove(toParent: self)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(true, animated: animated)
    }

    private func openChat(_ info: NavigationInfo) {
        let page = ChatPage(
            conversation: info.conversation, locateMessage: info.locateMessage,
            onBack: { [weak self] in self?.navigationController?.popViewController(animated: true) },
            onUserClick: { [weak self] userID in
                self?.openUser(userID, parentConversationID: info.conversation.conversationID)
            }, onMoreClick: { [weak self] in self?.openSettings(info.conversation) })
        push(page)
    }

    private func openSettings(_ conversation: ConversationInfo) {
        if conversation.type == .c2c, let userID = ChatUtil.getUserID(conversation.conversationID) {
            openUser(userID, parentConversationID: conversation.conversationID)
        } else if conversation.type == .group, let groupID = ChatUtil.getGroupID(conversation.conversationID) {
            let page = GroupChatSettingViewController(
                groupID: groupID,
                onSendMessageClick: { [weak self] in self?.navigationController?.popViewController(animated: true) },
                onGroupDelete: { [weak self] in self?.navigationController?.popToRootViewController(animated: true) },
                onGroupMemberClick: { [weak self] userID in
                    self?.openUser(userID, parentConversationID: conversation.conversationID)
                })
            push(page)
        }
    }

    private func openUser(_ userID: String, parentConversationID: String) {
        let page = C2CChatSettingViewController(
            userID: userID,
            onSendMessageClick: { [weak self] in
                guard let self else { return }
                let conversationID = ChatUtil.getC2CConversationID(userID)
                if conversationID == parentConversationID {
                    navigationController?.popViewController(animated: true)
                    return
                }
                navigationController?.popViewController(animated: false)
                var conversation = ConversationInfo(conversationID: conversationID)
                conversation.type = .c2c
                conversation.title = userID
                openChat(NavigationInfo(conversation: conversation))
            }, onContactDelete: { [weak self] in self?.navigationController?.popToRootViewController(animated: true) })
        push(page)
    }

    private func push(_ page: UIViewController) {
        page.hidesBottomBarWhenPushed = true
        navigationController?.pushViewController(page, animated: true)
    }
}
