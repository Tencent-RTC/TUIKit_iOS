import AtomicXCore
import UIKit

public final class ChatPage: UIViewController {
    private let implementation: ChatPageImpl

    public init(
        conversation: ConversationInfo,
        locateMessage: MessageInfo? = nil,
        messageListConfig: ChatMessageListConfig? = nil,
        messageInputConfig: ChatMessageInputConfig? = nil,
        isShowMoreButton: Bool = true,
        showsNavigationBar: Bool = true,
        onBack: (() -> Void)? = nil,
        onUserClick: ((String) -> Void)? = nil,
        onMoreClick: (() -> Void)? = nil
    ) {
        implementation = ChatPageImpl(
            conversation: conversation, locateMessage: locateMessage,
            messageListConfig: messageListConfig ?? ChatMessageListConfig(isShowRightAvatar: true),
            messageInputConfig: messageInputConfig ?? ChatMessageInputConfig(),
            isShowMoreButton: isShowMoreButton, showsNavigationBar: showsNavigationBar,
            onBack: onBack, onUserClick: onUserClick, onMoreClick: onMoreClick
        )
        super.init(nibName: nil, bundle: nil)
        implementation.owner = self
    }
    
    public var messageListFooterOverlay: UIView? {
        get { implementation.messageListFooterOverlay }
        set { implementation.messageListFooterOverlay = newValue }
    }

    /// 输入框正上方的宿主视图（如 AI 助手的快捷回复）。占位参与布局，消息列表在它上方。
    public var inputTopAccessoryView: UIView? {
        get { implementation.inputTopAccessoryView }
        set { implementation.inputTopAccessoryView = newValue }
    }

    public var topBannerView: UIView? {
        get { implementation.topBannerView }
        set { implementation.topBannerView = newValue }
    }

    public func dismissInputPanels() {
        implementation.dismissInputPanels()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        ChatRoomModule.ensureRegistered()
        implementation.viewDidLoad()
    }

    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        implementation.viewDidLayoutSubviews()
    }

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        implementation.viewWillAppear(animated)
    }

    public override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        ChatRoomModule.chatPageDidAppear(self)
    }

    public override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        ChatRoomModule.chatPageWillDisappear(self)
        implementation.viewWillDisappear(animated)
    }
}
