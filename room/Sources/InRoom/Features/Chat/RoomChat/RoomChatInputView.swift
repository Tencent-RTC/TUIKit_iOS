import UIKit
import SnapKit
import Combine
import AtomicXCore

final class RoomChatInputView: UIView {

    var onPickImage: (() -> Void)?
    var onLayoutChange: (() -> Void)?
    var onSendStateChange: ((Bool) -> Void)?

    private let roomID: String
    private let messageInputStore: MessageInputStore
    private let participantStore: RoomParticipantStore
    private let inputRow = UIView()
    private let textBackground = UIView()
    private let textView = UITextView()
    private let placeholderLabel = UILabel()
    private let emojiButton = UIButton(type: .custom)
    private let attachmentButton = UIButton(type: .custom)
    private let sendButton = UIButton(type: .custom)
    private let emojiView = RoomChatEmojiView()
    private var inputHeightConstraint: Constraint?
    private var emojiHeightConstraint: Constraint?
    private var cancellableSet = Set<AnyCancellable>()
    private var isEmojiPresented = false
    private var isLocallyMuted = false
    private var isAllMuted = false
    private var localRole: ParticipantRole?
    private(set) var isSending = false

    var isChatMuted: Bool {
        let isPrivileged = localRole == .owner || localRole == .admin
        return isLocallyMuted || (isAllMuted && !isPrivileged)
    }

    init(roomID: String) {
        self.roomID = roomID
        self.messageInputStore = MessageInputStore.create(conversationID: "group_\(roomID)")
        self.participantStore = RoomParticipantStore.create(roomID: roomID)
        super.init(frame: .zero)
        setupViews()
        setupConstraints()
        setupStyles()
        setupBindings()
        observeMuteState()
        updateMuteState()
        updateInputHeight()
        updateSendState()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func observeMuteState() {
        participantStore.state.subscribe(StatePublisherSelector(projector: { $0.localParticipant })).removeDuplicates()
            .receive(on: RunLoop.main).sink { [weak self] local in
                guard let self else { return }
                self.isLocallyMuted = local?.isMessageDisabled ?? false
                self.localRole = local?.role
                self.updateMuteState()
            }.store(in: &cancellableSet)
        RoomStore.shared.state.subscribe(
            StatePublisherSelector(projector: { [roomID] state in
                state.currentRoom?.roomID == roomID ? state.currentRoom?.isAllMessageDisabled ?? false : false
            })
        ).removeDuplicates().receive(on: RunLoop.main).sink { [weak self] muted in
            guard let self else { return }
            self.isAllMuted = muted
            self.updateMuteState()
        }.store(in: &cancellableSet)
    }

    private func updateMuteState() {
        let isPrivileged = localRole == .owner || localRole == .admin
        textView.isEditable = !isChatMuted
        placeholderLabel.text =
            isChatMuted
            ? RoomKitResources.localizedString(
                isAllMuted && !isPrivileged ? "roomkit.chat.muted_all_placeholder" : "roomkit.chat.muted_placeholder")
            : .chatInputPlaceholder
        alpha = isChatMuted ? 0.6 : 1
        if isChatMuted {
            hideEmoji()
            endEditing(true)
        }
        updateInteractionState()
        updateSendState()
    }

    func sendImage(path: String, width: Int, height: Int) {
        send(.image(ImageSendMessagePayload(imagePath: path, imageWidth: width, imageHeight: height)))
    }

    func resend(_ message: MessageInfo) {
        guard let payload = sendPayload(for: message), !isSending, !isChatMuted else { return }
        beginSending()
        MessageActionStore.create(message: message).delete { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .success: self.performSend(payload)
                case .failure(let error):
                    self.finishSending()
                    ErrorLocalized.showError(code: error.code, message: error.message)
                }
            }
        }
    }

    private func send(_ payload: SendMessagePayload) {
        guard !isSending, !isChatMuted else { return }
        beginSending()
        performSend(payload)
    }

    private func beginSending() {
        isSending = true
        updateInteractionState()
        updateSendState()
        onSendStateChange?(true)
    }

    private func performSend(_ payload: SendMessagePayload) {
        messageInputStore.sendMessage(payload: payload, option: nil) { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                self.finishSending()
                if case .failure(let error) = result {
                    ErrorLocalized.showError(code: error.code, message: error.message)
                }
            }
        }
    }

    private func finishSending() {
        isSending = false
        updateInteractionState()
        updateSendState()
        onSendStateChange?(false)
    }

    private func sendPayload(for message: MessageInfo) -> SendMessagePayload? {
        switch message.messagePayload {
        case .text(let payload): return .text(TextSendMessagePayload(text: payload.text))
        case .image(let payload):
            guard let path = payload.originalImagePath, FileManager.default.fileExists(atPath: path) else { return nil }
            return .image(
                ImageSendMessagePayload(
                    imagePath: path, imageWidth: payload.originalImageWidth, imageHeight: payload.originalImageHeight))
        default: return nil
        }
    }

    private func updateInteractionState() {
        attachmentButton.isEnabled = !isChatMuted && !isSending
        emojiButton.isEnabled = !isChatMuted && !isSending
    }

    func setDraft(_ text: String) {
        textView.text = text
        placeholderLabel.isHidden = !text.isEmpty
        updateInputHeight()
        updateSendState()
        textView.becomeFirstResponder()
        textView.selectedRange = NSRange(location: text.utf16.count, length: 0)
    }

    private func setupViews() {
        addSubview(inputRow)
        addSubview(emojiView)
        inputRow.addSubview(emojiButton)
        inputRow.addSubview(attachmentButton)
        inputRow.addSubview(textBackground)
        inputRow.addSubview(sendButton)
        textBackground.addSubview(textView)
        textBackground.addSubview(placeholderLabel)
    }

    private func setupConstraints() {
        inputRow.snp.makeConstraints { $0.top.leading.trailing.equalToSuperview() }
        emojiButton.snp.makeConstraints {
            $0.leading.equalToSuperview().offset(8)
            $0.centerY.equalTo(textBackground.snp.centerY)
            $0.size.equalTo(24)
        }
        attachmentButton.snp.makeConstraints {
            $0.leading.equalTo(emojiButton.snp.trailing).offset(6)
            $0.centerY.size.equalTo(emojiButton)
        }
        sendButton.snp.makeConstraints {
            $0.trailing.equalToSuperview().offset(-16)
            $0.centerY.equalTo(textBackground.snp.centerY)
            $0.size.equalTo(34)
        }
        textBackground.snp.makeConstraints {
            $0.top.equalToSuperview().offset(8)
            $0.leading.equalTo(attachmentButton.snp.trailing).offset(6)
            $0.trailing.equalTo(sendButton.snp.leading).offset(-8)
            $0.bottom.equalToSuperview().offset(-12)
            inputHeightConstraint = $0.height.equalTo(34).constraint
        }
        textView.snp.makeConstraints {
            $0.edges.equalToSuperview().inset(UIEdgeInsets(top: 0, left: 10, bottom: 0, right: 10))
        }
        placeholderLabel.snp.makeConstraints {
            $0.leading.equalToSuperview().offset(14)
            $0.trailing.lessThanOrEqualToSuperview().offset(-14)
            $0.centerY.equalToSuperview()
        }
        emojiView.snp.makeConstraints {
            $0.top.equalTo(inputRow.snp.bottom)
            $0.leading.trailing.bottom.equalToSuperview()
            emojiHeightConstraint = $0.height.equalTo(0).constraint
        }
    }

    private func setupStyles() {
        backgroundColor = .roomKitBgSurface
        textBackground.backgroundColor = .roomKitBgHover
        textBackground.layer.cornerRadius = 17
        textView.backgroundColor = .clear
        textView.font = UIFont.systemFont(ofSize: 13, weight: .regular)
        textView.textColor = .roomKitFgPrimary
        textView.textContainerInset = UIEdgeInsets(top: 8.5, left: 8, bottom: 8.5, right: 8)
        textView.textContainer.lineFragmentPadding = 0
        textView.showsVerticalScrollIndicator = false
        textView.returnKeyType = .send
        textView.delegate = self
        placeholderLabel.font = UIFont.systemFont(ofSize: 13, weight: .regular)
        placeholderLabel.textColor = .roomKitFgTertiary
        placeholderLabel.text = .chatInputPlaceholder
        placeholderLabel.isUserInteractionEnabled = false
        configure(emojiButton, icon: "roomkit_icon_emoji")
        configure(attachmentButton, icon: "roomkit_icon_paperclip")
        configure(sendButton, icon: "roomkit_icon_send")
        sendButton.backgroundColor = .roomKitAccent
        sendButton.tintColor = .roomKitFgOnAccent
        sendButton.layer.cornerRadius = 17
        emojiView.backgroundColor = .roomKitBgSurface
        emojiView.clipsToBounds = true
    }

    private func setupBindings() {
        RoomKitThemeController.bind(self) { [weak self] in self?.applyTheme() }
        sendButton.addTarget(self, action: #selector(handleSendTap), for: .touchUpInside)
        emojiButton.addTarget(self, action: #selector(handleEmojiButtonTap), for: .touchUpInside)
        attachmentButton.addTarget(self, action: #selector(handleAttachmentTap), for: .touchUpInside)
        emojiView.onSelect = { [weak self] emoji in self?.insertEmoji(emoji) }
    }

    @objc private func applyTheme() {
        configure(emojiButton, icon: "roomkit_icon_emoji")
        configure(attachmentButton, icon: "roomkit_icon_paperclip")
        sendButton.backgroundColor = .roomKitAccent
        sendButton.tintColor = .roomKitFgOnAccent
    }

    private func configure(_ button: UIButton, icon: String) {
        let image = RoomKitResources.image(named: icon)?.withRenderingMode(.alwaysTemplate)
        button.setImage(image, for: .normal)
        button.tintColor = .roomKitFgIcon
        button.imageView?.contentMode = .scaleAspectFit
    }

    private func updateInputHeight() {
        let fittingWidth = max(textView.bounds.width, 80)
        let textHeight = textView.sizeThatFits(CGSize(width: fittingWidth, height: .greatestFiniteMagnitude)).height
        let height = min(max(textHeight, 34), 96)
        inputHeightConstraint?.update(offset: height)
        textView.isScrollEnabled = textHeight > 96
        onLayoutChange?()
    }

    private func updateSendState() {
        let hasText = !textView.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        sendButton.isEnabled = hasText && !isChatMuted && !isSending
        sendButton.alpha = sendButton.isEnabled ? 1 : 0.38
        placeholderLabel.isHidden = !textView.text.isEmpty
    }

    private func sendCurrentText() {
        let text = textView.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isChatMuted, !isSending else { return }
        textView.text = ""
        hideEmoji()
        updateInputHeight()
        updateSendState()
        send(.text(TextSendMessagePayload(text: text)))
    }

    private func insertEmoji(_ emoji: String) {
        guard !isChatMuted, !isSending else { return }
        let selectedRange = textView.selectedRange
        if let textRange = textView.textRange(from: textView.beginningOfDocument, to: textView.endOfDocument) {
            let start = textView.position(from: textRange.start, offset: selectedRange.location)
            let end = start.flatMap { textView.position(from: $0, offset: selectedRange.length) }
            if let start, let end, let range = textView.textRange(from: start, to: end) {
                textView.replace(range, withText: emoji)
            }
        }
        updateInputHeight()
        updateSendState()
    }

    private func toggleEmoji() {
        isEmojiPresented.toggle()
        emojiHeightConstraint?.update(offset: isEmojiPresented ? 180 : 0)
        if isEmojiPresented { textView.resignFirstResponder() }
        onLayoutChange?()
    }

    private func hideEmoji() {
        isEmojiPresented = false
        emojiHeightConstraint?.update(offset: 0)
        onLayoutChange?()
    }
}

extension RoomChatInputView: UITextViewDelegate {
    func textViewDidBeginEditing(_ textView: UITextView) { hideEmoji() }

    func textViewDidChange(_ textView: UITextView) {
        updateInputHeight()
        updateSendState()
    }

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        guard text == "\n" else { return true }
        sendCurrentText()
        return false
    }
}

extension RoomChatInputView {
    @objc private func handleSendTap() { sendCurrentText() }

    @objc private func handleEmojiButtonTap() { toggleEmoji() }

    @objc private func handleAttachmentTap() {
        guard !isChatMuted, !isSending else { return }
        hideEmoji()
        onPickImage?()
    }
}

private extension String {
    static let chatInputPlaceholder = RoomKitResources.localizedString("roomkit.chat.input_placeholder")
}
