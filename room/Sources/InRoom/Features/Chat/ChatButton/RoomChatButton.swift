import UIKit
import SnapKit
import Combine
import AtomicXCore

final class RoomChatButton: UIControl {

    weak var routerContext: RouterContext?

    private let roomID: String
    private let conversationID: String
    private let messageListStore: MessageListStore
    private let conversationStore = ConversationListStore.create()
    private let iconView = UIImageView()
    private let unreadDot = UIView()
    private var chatView: RoomChatPopup?
    private var cancellableSet = Set<AnyCancellable>()
    private var unreadRequestID = 0
    private var conversationInfoHandler: RoomChatConversationInfoHandler?
    private var unreadCount = 0 {
        didSet {
            guard oldValue != unreadCount else { return }
            unreadDot.isHidden = unreadCount == 0
        }
    }

    override var isHighlighted: Bool {
        didSet {
            guard oldValue != isHighlighted else { return }
            transform = isHighlighted ? CGAffineTransform(scaleX: 0.96, y: 0.96) : .identity
        }
    }

    init(roomID: String) {
        self.roomID = roomID
        conversationID = "group_\(roomID)"
        messageListStore = MessageListStore.create(conversationID: "group_\(roomID)")
        super.init(frame: .zero)
        setupViews()
        setupConstraints()
        setupStyles()
        setupBindings()
        observeMessages()
        refreshUnreadCount()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func setupViews() {
        addSubview(iconView)
        addSubview(unreadDot)
    }

    private func setupConstraints() {
        iconView.snp.makeConstraints {
            $0.center.equalToSuperview()
            $0.size.equalTo(20)
        }
        unreadDot.snp.makeConstraints {
            $0.top.equalToSuperview().offset(2)
            $0.trailing.equalToSuperview().offset(-2)
            $0.size.equalTo(8)
        }
    }

    private func setupStyles() {
        backgroundColor = .roomKitBgHover
        layer.cornerRadius = 22
        iconView.image = RoomKitResources.image(named: "roomkit_icon_chat")?.withRenderingMode(.alwaysTemplate)
        iconView.tintColor = .roomKitFgPrimary
        iconView.contentMode = .scaleAspectFit
        iconView.isUserInteractionEnabled = false
        unreadDot.backgroundColor = .roomKitDanger
        unreadDot.layer.cornerRadius = 4
        unreadDot.isHidden = true
        unreadDot.isUserInteractionEnabled = false
        accessibilityLabel = .chatAccessibility
    }

    private func setupBindings() { addTarget(self, action: #selector(handleTap), for: .touchUpInside) }

    private func observeMessages() {
        messageListStore.messageEventPublisher.receive(on: RunLoop.main).sink { [weak self] event in
            guard let self else { return }
            if case .onReceiveNewMessage = event {
                if self.chatView == nil { self.refreshUnreadCount() } else { self.clearUnreadCount() }
            }
        }.store(in: &cancellableSet)
    }

    private func refreshUnreadCount() {
        unreadRequestID += 1
        let requestID = unreadRequestID
        let handler = RoomChatConversationInfoHandler(
            onSuccess: { [weak self] info in
                guard let self, self.unreadRequestID == requestID else { return }
                self.conversationInfoHandler = nil
                self.unreadCount = self.chatView == nil ? info.unreadCount : 0
            },
            onFailure: { [weak self] in
                guard let self, self.unreadRequestID == requestID else { return }
                self.conversationInfoHandler = nil
            })
        conversationInfoHandler = handler
        conversationStore.getConversationInfo(conversationID: conversationID, completion: handler)
    }

    private func clearUnreadCount() {
        unreadRequestID += 1
        let requestID = unreadRequestID
        conversationInfoHandler = nil
        conversationStore.clearConversationUnreadCount(conversationID: conversationID) { [weak self] result in
            DispatchQueue.main.async {
                guard let self, self.unreadRequestID == requestID else { return }
                switch result {
                case .success: self.unreadCount = 0
                case .failure: self.refreshUnreadCount()
                }
            }
        }
    }

    private func applyActiveState() {
        let active = chatView != nil
        backgroundColor = active ? .roomKitAccentSoft : .roomKitBgHover
        iconView.tintColor = active ? .roomKitAccent : .roomKitFgPrimary
    }
}

private final class RoomChatConversationInfoHandler: NSObject, GetConversationInfoCompletionHandler {
    private let success: (ConversationInfo) -> Void
    private let failure: () -> Void

    init(onSuccess: @escaping (ConversationInfo) -> Void, onFailure: @escaping () -> Void) {
        success = onSuccess
        failure = onFailure
    }

    func onSuccess(conversationInfo: ConversationInfo) { DispatchQueue.main.async { self.success(conversationInfo) } }

    func onFailure(code: Int, desc: String) { DispatchQueue.main.async { self.failure() } }
}

extension RoomChatButton {
    @objc private func handleTap() {
        if let chatView {
            chatView.dismiss()
            return
        }
        let view = RoomChatPopup(roomID: roomID)
        view.routerContext = routerContext
        view.onDismiss = { [weak self] in
            guard let self else { return }
            self.chatView = nil
            self.applyActiveState()
            self.refreshUnreadCount()
        }
        chatView = view
        clearUnreadCount()
        applyActiveState()
        view.show(in: self)
    }
}

private extension String { static let chatAccessibility = RoomKitResources.localizedString("roomkit.chat.title") }
