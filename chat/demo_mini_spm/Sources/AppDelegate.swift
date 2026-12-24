import AtomicXCore
import TUIChatKit
import TUICallKit_Swift
import UIKit
import TUIRoomKit

private var hasValidConfiguration: Bool {
    GenerateTestUserSig.sdkAppID > 0
        && !GenerateTestUserSig.secretKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
}

private func requireConfiguration(from host: UIViewController) -> Bool {
    guard !hasValidConfiguration else { return true }
    guard host.presentedViewController == nil
              && host.navigationController?.presentedViewController == nil else { return false }
    let alert = UIAlertController(
        title: LocalizedDemoString("ConfigurationRequired"),
        message: LocalizedDemoString("ConfigurationGuide"),
        preferredStyle: .alert
    )
    alert.addAction(UIAlertAction(title: LocalizedDemoString("OK"), style: .default))
    host.present(alert, animated: true)
    return false
}

@main
class AppDelegate: UIResponder, UIApplicationDelegate {
    private static let userID = "test1"

    private static var userSig: String {
        GenerateTestUserSig.genTestUserSig(identifier: userID)
    }

    private var hasStartedLogin = false

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        CustomLinkMessageRegistrar.register()
        registerChatRoomKit()
        return true
    }

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }

    @MainActor
    private func registerChatRoomKit() {
        ChatRoomEventPublisher.registerMeetingController { roomID, title, behavior in
            var options = CreateRoomOptions()
            options.roomName = title
            return MeetingViewController(
                roomID: roomID,
                behavior: behavior == .createAndJoin ? .createAndJoinRoom(options: options) : .join,
                config: RoomConnectConfig(autoEnableMicrophone: true, autoEnableCamera: false, autoEnableSpeaker: true)
            )
        }
    }

    fileprivate func loginIfNeeded() {
        guard hasValidConfiguration else { return }
        guard !hasStartedLogin else { return }
        hasStartedLogin = true
        LoginStore.shared.login(sdkAppID: GenerateTestUserSig.sdkAppID, userID: Self.userID, userSig: Self.userSig) { [weak self] result in
            DispatchQueue.main.async {
                switch result {
                case .success:
                    self?.initCallEngine()
                case .failure(let error):
                    print("login failed: \(error.code) \(error.message)")
                }
            }
        }
    }

    private func initCallEngine() {
        TUICallKit.createInstance().enableIncomingBanner(enable: true)
        CallStore.shared.callExperimentalAPI(jsonStr: #"{"api":"enableMultiDeviceAbility","params":{"enabled":true}}"#) { code, _, _ in
            if code != 0 { print("enableMultiDeviceAbility failed: \(code)") }
        }
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    private static let c2cChatUserID = "test2"
    private static let chatGroupID = "testGroup"
    private let navigationController = HiddenBarNavigationController()

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        self.window = window
        showHome()
        window.makeKeyAndVisible()
        (UIApplication.shared.delegate as? AppDelegate)?.loginIfNeeded()
    }

    private func showHome() {
        let homePage = HomeViewController(entries: [
            ("ShowConversationList", { [weak self] in self?.showConversationList() }),
            ("ShowC2CChat", { [weak self] in self?.showC2CChat() }),
            ("ShowGroupChat", { [weak self] in self?.showGroupChat() }),
            ("ShowContacts", { [weak self] in self?.showContacts() }),
            ("StartVideoCall", { [weak self] in self?.startVideoCall() }),
        ])
        navigationController.viewControllers = [homePage]
        window?.rootViewController = navigationController
    }

    private func showConversationList() {
        let conversationsPage = ConversationsPage(onConversationClick: { [weak self] info in
            self?.showChat(info.conversation)
        })
        navigationController.pushViewController(conversationsPage, animated: true)
    }

    private func showC2CChat() {
        showChat(Self.makeC2CConversation(userID: Self.c2cChatUserID, title: "与 \(Self.c2cChatUserID) 聊天"))
    }

    private func showGroupChat() {
        showChat(Self.makeGroupConversation(groupID: Self.chatGroupID, title: "测试群：\(Self.chatGroupID)"))
    }

    private func showContacts() {
        let contactsPage = ContactsPage(
            onContactClick: { [weak self] item in
                self?.showChat(Self.makeC2CConversation(userID: item.userID,
                                                        title: item.friendRemark ?? item.nickname ?? item.userID,
                                                        avatarURL: item.avatarURL))
            },
            onGroupClick: { [weak self] item in
                self?.showChat(Self.makeGroupConversation(groupID: item.groupID,
                                                          title: item.groupName ?? item.groupID,
                                                          avatarURL: item.avatarURL))
            }
        )
        navigationController.pushViewController(contactsPage, animated: true)
    }

    private static func makeC2CConversation(userID: String, title: String, avatarURL: String? = nil) -> ConversationInfo {
        var conversation = ConversationInfo(conversationID: ChatUtil.getC2CConversationID(userID))
        conversation.type = .c2c
        conversation.title = title
        conversation.avatarURL = avatarURL
        return conversation
    }

    private static func makeGroupConversation(groupID: String, title: String, avatarURL: String? = nil) -> ConversationInfo {
        var conversation = ConversationInfo(conversationID: ChatUtil.getGroupConversationID(groupID))
        conversation.type = .group
        conversation.title = title
        conversation.avatarURL = avatarURL
        return conversation
    }

    private func showChat(_ info: ConversationInfo) {
        let inputConfig = ChatMessageInputConfig(
            isShowVideoCall: true,
            isShowAudioCall: true,
            actionCustomizer: { editor in
                editor.add(Self.makeCustomLinkInputAction(conversationID: info.conversationID))
            }
        )
        let chatPage = ChatPage(conversation: info, messageInputConfig: inputConfig, onBack: { [weak self] in
            self?.navigationController.popViewController(animated: true)
        })
        navigationController.pushViewController(chatPage, animated: true)
    }

    private static func makeCustomLinkInputAction(conversationID: String) -> MessageInputMenuAction {
        MessageInputMenuAction(
            ID: "chatDemoMini.customLink",
            title: LocalizedDemoString("DemoChatCustomMessageMenuTitle"),
            iconName: "more_custom_message",
            onClick: {
                sendCustomLinkMessage(conversationID: conversationID)
            }
        )
    }

    private func startVideoCall() {
        TUICallKit.createInstance().calls(userIdList: [Self.c2cChatUserID], mediaType: .video, params: nil, completion: nil)
    }
}

private final class HomeViewController: UIViewController {
    private let entries: [(key: String, handler: () -> Void)]

    init(entries: [(key: String, handler: () -> Void)]) {
        self.entries = entries
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        let buttons = entries.map { entry in
            let button = UIButton(type: .system, primaryAction: UIAction(title: LocalizedDemoString(entry.key)) { [weak self] _ in
                guard let self, requireConfiguration(from: self) else { return }
                entry.handler()
            })
            button.accessibilityIdentifier = entry.key
            return button
        }
        let stackView = UIStackView(arrangedSubviews: buttons)
        stackView.axis = .vertical
        stackView.spacing = 16
        view.addSubview(stackView)
        stackView.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stackView.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            stackView.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
    }
}

private final class HiddenBarNavigationController: UINavigationController, UIGestureRecognizerDelegate {
    override func viewDidLoad() {
        super.viewDidLoad()
        setNavigationBarHidden(true, animated: false)
        interactivePopGestureRecognizer?.delegate = self
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        viewControllers.count > 1
    }
}
