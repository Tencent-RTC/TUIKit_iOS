import UIKit
import SnapKit
import Combine
import AtomicXCore
import PhotosUI

final class RoomChatPopup: UIView {

    weak var routerContext: RouterContext?
    var onDismiss: (() -> Void)?

    private let roomID: String
    private let conversationID: String
    private let messageListStore: MessageListStore
    private let participantStore: RoomParticipantStore
    private var messages: [MessageInfo] = []
    private var participants: [String: RoomParticipant] = [:]
    private var cancellableSet = Set<AnyCancellable>()
    private var isInitialLoading = true
    private var isLoadingOlder = false
    private var isPinnedToBottom = true
    private var olderContentHeight: CGFloat = 0
    private var olderContentOffset: CGFloat = 0
    private var olderAnchorMessageID: String?
    private var olderAnchorViewportOffset: CGFloat = 0
    private var keyboardToken: RoomKeyboardGuide.Token?
    private weak var popup: RoomPopup?
    private var activeActionPopover: RoomChatActionPopoverView?

    private let titleLabel = UILabel()
    private let separatorView = UIView()
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let emptyView = UIView()
    private let emptyIconView = UIImageView()
    private let emptyLabel = UILabel()
    private let jumpLatestButton = UIButton(type: .custom)
    private let chatInputView: RoomChatInputView
    private var inputBottomConstraint: Constraint?

    init(roomID: String) {
        self.roomID = roomID
        self.conversationID = "group_\(roomID)"
        self.messageListStore = MessageListStore.create(conversationID: "group_\(roomID)")
        self.participantStore = RoomParticipantStore.create(roomID: roomID)
        self.chatInputView = RoomChatInputView(roomID: roomID)
        super.init(frame: .zero)
        setupViews()
        setupConstraints()
        setupStyles()
        setupBindings()
        observeStores()
        observeKeyboard()
        loadInitialMessages()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit { if let keyboardToken { RoomKeyboardGuide.shared.remove(keyboardToken) } }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { applyTheme() }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        guard previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle else { return }
        applyTheme()
    }

    func show(in host: UIView) {
        let popup = RoomPopup()
        popup.contentView.addSubview(self)
        let screenHeight = host.window?.bounds.height ?? UIScreen.main.bounds.height
        snp.makeConstraints {
            $0.edges.equalToSuperview()
            $0.height.equalTo(screenHeight * 0.84)
        }
        popup.onDismiss = { [weak self] _ in
            self?.activeActionPopover?.close(animated: false)
            self?.onDismiss?()
        }
        self.popup = popup
        popup.show(in: host)
    }

    func dismiss() {
        guard let popup else { return }
        activeActionPopover?.close(animated: false)
        popup.dismiss { [weak self] in self?.onDismiss?() }
    }

    private func setupViews() {
        addSubview(titleLabel)
        addSubview(separatorView)
        addSubview(tableView)
        addSubview(emptyView)
        addSubview(chatInputView)
        addSubview(jumpLatestButton)
        emptyView.addSubview(emptyIconView)
        emptyView.addSubview(emptyLabel)
        tableView.register(RoomChatMessageCell.self, forCellReuseIdentifier: "RoomChatMessageCell")
        tableView.register(RoomChatRevokedCell.self, forCellReuseIdentifier: "RoomChatRevokedCell")
        tableView.dataSource = self
        tableView.delegate = self
    }

    private func setupConstraints() {
        titleLabel.snp.makeConstraints {
            $0.top.equalToSuperview().offset(4)
            $0.leading.trailing.equalToSuperview().inset(16)
            $0.height.equalTo(44)
        }
        tableView.snp.makeConstraints {
            $0.top.equalTo(titleLabel.snp.bottom)
            $0.leading.trailing.equalToSuperview()
            $0.bottom.equalTo(chatInputView.snp.top)
        }
        separatorView.snp.makeConstraints {
            $0.leading.trailing.equalToSuperview()
            $0.bottom.equalTo(chatInputView.snp.top)
            $0.height.equalTo(1)
        }
        emptyView.snp.makeConstraints { $0.edges.equalTo(tableView) }
        emptyIconView.snp.makeConstraints {
            $0.centerX.equalToSuperview()
            $0.centerY.equalToSuperview().offset(-15)
            $0.size.equalTo(CGSize(width: 120, height: 96))
        }
        emptyLabel.snp.makeConstraints {
            $0.top.equalTo(emptyIconView.snp.bottom).offset(10)
            $0.leading.trailing.equalToSuperview().inset(16)
        }
        chatInputView.snp.makeConstraints {
            $0.leading.trailing.equalToSuperview()
            inputBottomConstraint = $0.bottom.equalToSuperview().constraint
        }
        jumpLatestButton.snp.makeConstraints {
            $0.trailing.equalToSuperview().offset(-16)
            $0.bottom.equalTo(chatInputView.snp.top).offset(-12)
            $0.size.equalTo(34)
        }
    }

    private func setupStyles() {
        backgroundColor = .roomKitBgSurface
        titleLabel.text = .chatTitle
        titleLabel.font = UIFont.systemFont(ofSize: 15, weight: .semibold)
        titleLabel.textColor = .roomKitFgPrimary
        titleLabel.textAlignment = .center
        separatorView.backgroundColor = .roomKitBorder
        tableView.backgroundColor = .clear
        tableView.separatorStyle = .none
        tableView.showsVerticalScrollIndicator = false
        tableView.keyboardDismissMode = .onDrag
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 64
        tableView.contentInset = UIEdgeInsets(top: 10, left: 0, bottom: 10, right: 0)
        emptyView.backgroundColor = .clear
        emptyView.isHidden = true
        emptyIconView.image = RoomKitResources.image(named: "roomkit_image_chat_empty")
        emptyIconView.contentMode = .scaleAspectFit
        emptyLabel.text = .chatEmpty
        emptyLabel.font = UIFont.systemFont(ofSize: 14, weight: .regular)
        emptyLabel.textColor = .roomKitFgSecondary
        emptyLabel.textAlignment = .center
        jumpLatestButton.backgroundColor = .roomKitBgSurface
        jumpLatestButton.layer.cornerRadius = 17
        jumpLatestButton.layer.borderWidth = 1
        jumpLatestButton.setImage(
            RoomKitResources.image(named: "roomkit_icon_collapse")?.withRenderingMode(.alwaysTemplate), for: .normal)
        jumpLatestButton.tintColor = .roomKitFgIcon
        jumpLatestButton.accessibilityLabel = .chatJumpLatest
        jumpLatestButton.isHidden = true
        applyTheme()
    }

    @objc private func applyTheme() {
        RoomKitThemeController.performUpdate(in: self) {
            jumpLatestButton.layer.borderColor = UIColor.roomKitBorderStrong.resolvedColor(with: traitCollection).cgColor
        }
    }

    private func setupBindings() {
        RoomKitThemeController.bind(self) { [weak self] in self?.applyTheme() }
        jumpLatestButton.addTarget(self, action: #selector(handleJumpLatestTap), for: .touchUpInside)
        chatInputView.onSendStateChange = { [weak self] sending in
            guard let self else { return }
            self.isPinnedToBottom = true
            if !sending { self.scrollToBottom(false) }
        }
        chatInputView.onPickImage = { [weak self] in self?.presentImagePicker() }
        chatInputView.onLayoutChange = { [weak self] in
            guard let self else { return }
            self.layoutIfNeeded()
            if self.isPinnedToBottom { self.scrollToBottom(false) }
        }
    }

    private func observeStores() {
        messageListStore.state.subscribe(StatePublisherSelector(keyPath: \MessageListState.messageList)).receive(
            on: RunLoop.main
        ).sink { [weak self] in self?.updateMessages($0) }.store(in: &cancellableSet)
        participantStore.state.subscribe(StatePublisherSelector(keyPath: \RoomParticipantState.participantList))
            .receive(on: RunLoop.main).sink { [weak self] participants in
                guard let self else { return }
                self.participants = Dictionary(uniqueKeysWithValues: participants.map { ($0.userID, $0) })
                self.tableView.reloadData()
            }.store(in: &cancellableSet)
    }

    private func observeKeyboard() {
        keyboardToken = RoomKeyboardGuide.shared.onChange { [weak self] frame, duration in
            guard let self, let window = self.window else { return }
            let overlap = max(window.bounds.maxY - frame.minY - window.safeAreaInsets.bottom, 0)
            self.inputBottomConstraint?.update(offset: -overlap)
            UIView.animate(withDuration: duration) { self.layoutIfNeeded() }
            if self.isPinnedToBottom { self.scrollToBottom(false) }
        }
    }

    private func loadInitialMessages() {
        messageListStore.loadMessages { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isInitialLoading = false
                self.emptyView.isHidden = !self.messages.isEmpty
                if case .failure(let error) = result {
                    ErrorLocalized.showError(code: error.code, message: error.message)
                }
                self.scrollToBottom(false)
                self.ensureHistoryFillsViewport()
            }
        }
    }

    private func updateMessages(_ source: [MessageInfo]) {
        let filtered = source.filter { message in
            guard message.status != .deleted else { return false }
            if message.status == .revoked { return true }
            switch message.messagePayload {
            case .text, .image: return true
            default: return false
            }
        }
        let wasPinned = isPinnedToBottom
        let appendedBySelf = filtered.count > messages.count && filtered.last?.isSentBySelf == true
        messages = filtered
        tableView.reloadData()
        emptyView.isHidden = !messages.isEmpty || isInitialLoading
        if isLoadingOlder {
            tableView.layoutIfNeeded()
            if let anchorID = olderAnchorMessageID, let row = messages.firstIndex(where: { $0.msgID == anchorID }) {
                let rect = tableView.rectForRow(at: IndexPath(row: row, section: 0))
                tableView.contentOffset = CGPoint(x: 0, y: rect.minY - olderAnchorViewportOffset)
            } else {
                let delta = tableView.contentSize.height - olderContentHeight
                tableView.contentOffset = CGPoint(x: 0, y: olderContentOffset + delta)
            }
        } else if wasPinned || appendedBySelf {
            if appendedBySelf { isPinnedToBottom = true }
            scrollToBottom(false)
        }
        updateJumpButton()
    }

    private func loadOlderMessages() {
        guard !isInitialLoading, !isLoadingOlder, messageListStore.state.value.hasOlderMessages else { return }
        if let indexPath = tableView.indexPathsForVisibleRows?.sorted().first, messages.indices.contains(indexPath.row)
        {
            olderAnchorMessageID = messages[indexPath.row].msgID
            olderAnchorViewportOffset = tableView.rectForRow(at: indexPath).minY - tableView.contentOffset.y
        } else {
            olderAnchorMessageID = nil
        }
        isLoadingOlder = true
        olderContentHeight = tableView.contentSize.height
        olderContentOffset = tableView.contentOffset.y
        messageListStore.loadOlderMessages { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isLoadingOlder = false
                self.olderAnchorMessageID = nil
                switch result {
                case .success: self.ensureHistoryFillsViewport()
                case .failure(let error): ErrorLocalized.showError(code: error.code, message: error.message)
                }
            }
        }
    }

    private func ensureHistoryFillsViewport() {
        guard !isInitialLoading, !isLoadingOlder, !messages.isEmpty, messageListStore.state.value.hasOlderMessages
        else { return }
        tableView.layoutIfNeeded()
        if tableView.contentSize.height < tableView.bounds.height { loadOlderMessages() }
    }

    private func presentImagePreview(_ payload: ImageMessagePayload) {
        guard let presenter = routerContext as? UIViewController else { return }
        endEditing(true)
        let previewView = RoomChatImagePreviewView(payload: payload)
        let screenHeight = window?.bounds.height ?? UIScreen.main.bounds.height
        previewView.snp.makeConstraints { $0.height.equalTo(min(screenHeight * 0.7, 560)) }
        RoomDialog.Builder(in: presenter)
            .title(.chatImagePreview)
            .contentView(previewView)
            .closable(true)
            .show()
    }

    private func presentImagePicker() {
        guard !chatInputView.isSending, !chatInputView.isChatMuted else { return }
        endEditing(true)
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        configuration.selectionLimit = 1
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = self
        routerContext?.present(picker, animated: true, completion: nil)
    }

    private func scrollToBottom(_ animated: Bool) {
        guard !messages.isEmpty else { return }
        tableView.layoutIfNeeded()
        let offset = max(
            tableView.contentSize.height - tableView.bounds.height + tableView.contentInset.bottom,
            -tableView.contentInset.top)
        tableView.setContentOffset(CGPoint(x: 0, y: offset), animated: animated)
        isPinnedToBottom = true
        updateJumpButton()
    }

    private func updateJumpButton() { jumpLatestButton.isHidden = isPinnedToBottom || messages.isEmpty }

    private func resend(_ message: MessageInfo) {
        chatInputView.resend(message)
    }

    private func confirmResend(_ message: MessageInfo) {
        guard let presenter = routerContext as? UIViewController else { return }
        RoomDialog.Builder(in: presenter).message(.chatResendConfirm).primaryAction(.chatRetry) { [weak self] in
            self?.resend(message)
        }.secondaryAction(RoomKitResources.localizedString("roomkit.common.cancel")).show()
    }

    private func presentActionPopover(for message: MessageInfo, anchor: UIView) {
        guard let popup, message.status != .revoked, message.status != .sending else { return }
        var actions: [RoomChatPopoverAction] = []
        if case .text = message.messagePayload {
            actions.append(
                RoomChatPopoverAction(title: .chatCopy, icon: "roomkit_icon_copy", isDestructive: false) {
                    [weak self] in self?.performAction(.copy, on: message)
                })
        }
        if message.isSentBySelf && (message.status == .sendFail || message.status == .violation) {
            actions.append(
                RoomChatPopoverAction(title: .chatRetry, icon: "roomkit_icon_retry", isDestructive: false) {
                    [weak self] in self?.performAction(.retry, on: message)
                })
        }
        if message.isSentBySelf && message.status == .sendSuccess {
            actions.append(
                RoomChatPopoverAction(title: .chatRecall, icon: "roomkit_icon_recall", isDestructive: false) {
                    [weak self] in self?.performAction(.revoke, on: message)
                })
        }
        actions.append(
            RoomChatPopoverAction(title: .chatDelete, icon: "roomkit_icon_delete", isDestructive: true) {
                [weak self] in self?.performAction(.delete, on: message)
            })
        activeActionPopover?.close(animated: false)
        let actionPopover = RoomChatActionPopoverView(anchor: anchor, actions: actions)
        actionPopover.onDismiss = { [weak self] in self?.activeActionPopover = nil }
        activeActionPopover = actionPopover
        actionPopover.show(in: popup)
    }

    private func performAction(_ action: RoomChatMessageAction, on message: MessageInfo) {
        switch action {
        case .copy:
            if case .text(let payload) = message.messagePayload {
                UIPasteboard.general.string = payload.text
                RoomToast.show(.chatCopied)
            }
        case .retry: confirmResend(message)
        case .revoke:
            MessageActionStore.create(message: message).revoke { result in
                if case .failure(let error) = result {
                    DispatchQueue.main.async { ErrorLocalized.showError(code: error.code, message: error.message) }
                }
            }
        case .delete:
            MessageActionStore.create(message: message).delete { result in
                if case .failure(let error) = result {
                    DispatchQueue.main.async { ErrorLocalized.showError(code: error.code, message: error.message) }
                }
            }
        }
    }
}

extension RoomChatPopup: UITableViewDataSource, UITableViewDelegate {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { messages.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let message = messages[indexPath.row]
        let participant = participants[message.from.userID]
        if message.status == .revoked {
            let cell =
                tableView.dequeueReusableCell(withIdentifier: "RoomChatRevokedCell", for: indexPath)
                as! RoomChatRevokedCell
            cell.bind(message: message, participant: participant)
            cell.onReedit = { [weak self] text in self?.chatInputView.setDraft(text) }
            return cell
        }
        let cell =
            tableView.dequeueReusableCell(withIdentifier: "RoomChatMessageCell", for: indexPath) as! RoomChatMessageCell
        cell.bind(
            message: message, previousMessage: indexPath.row > 0 ? messages[indexPath.row - 1] : nil,
            participant: participant)
        cell.onRetry = { [weak self] in self?.confirmResend(message) }
        cell.onPreviewImage = { [weak self] payload in self?.presentImagePreview(payload) }
        cell.onLongPress = { [weak self] anchor in self?.presentActionPopover(for: message, anchor: anchor) }
        return cell
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        activeActionPopover?.close(animated: false)
        guard !isInitialLoading else { return }
        let distance = scrollView.contentSize.height - scrollView.contentOffset.y - scrollView.bounds.height
        isPinnedToBottom = distance <= 32
        updateJumpButton()
        if scrollView.contentOffset.y < 48 { loadOlderMessages() }
    }
}

extension RoomChatPopup { @objc private func handleJumpLatestTap() { scrollToBottom(true) } }

extension RoomChatPopup: PHPickerViewControllerDelegate {
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        routerContext?.dismiss(animated: true, completion: nil)
        guard let provider = results.first?.itemProvider, provider.canLoadObject(ofClass: UIImage.self) else { return }
        provider.loadObject(ofClass: UIImage.self) { [weak self] object, _ in
            guard let image = object as? UIImage, let data = image.jpegData(compressionQuality: 0.9) else { return }
            let path = (NSTemporaryDirectory() as NSString).appendingPathComponent("room-chat-\(UUID().uuidString).jpg")
            guard FileManager.default.createFile(atPath: path, contents: data) else { return }
            DispatchQueue.main.async {
                self?.chatInputView.sendImage(
                    path: path,
                    width: Int(image.size.width * image.scale),
                    height: Int(image.size.height * image.scale))
            }
        }
    }
}

private enum RoomChatMessageAction {
    case copy
    case retry
    case revoke
    case delete
}

private extension String {
    static let chatTitle = RoomKitResources.localizedString("roomkit.chat.title")
    static let chatEmpty = RoomKitResources.localizedString("roomkit.chat.empty")
    static let chatImagePreview = RoomKitResources.localizedString("roomkit.chat.image_preview")
    static let chatJumpLatest = RoomKitResources.localizedString("roomkit.chat.jump_latest")
    static let chatCopy = RoomKitResources.localizedString("roomkit.chat.copy")
    static let chatCopied = RoomKitResources.localizedString("roomkit.common.copied")
    static let chatRecall = RoomKitResources.localizedString("roomkit.chat.recall")
    static let chatDelete = RoomKitResources.localizedString("roomkit.chat.delete")
    static let chatRetry = RoomKitResources.localizedString("roomkit.chat.retry")
    static let chatResendConfirm = RoomKitResources.localizedString("roomkit.chat.resend_confirm")
}
