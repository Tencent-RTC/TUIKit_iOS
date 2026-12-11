import UIKit
import SnapKit
import AtomicXCore

final class RoomChatMessageCell: UITableViewCell {

    var onRetry: (() -> Void)?
    var onPreviewImage: ((ImageMessagePayload) -> Void)?
    var onLongPress: ((UIView) -> Void)?

    private let rootStack = UIStackView()
    private let avatarView = RoomAvatar()
    private let contentStack = UIStackView()
    private let headerStack = UIStackView()
    private let nameLabel = UILabel()
    private let timeLabel = UILabel()
    private let bubbleView = UIView()
    private let messageTextLabel = UILabel()
    private let contentImageView = UIImageView()
    private let statusLabel = UILabel()
    private let failureButton = UIButton(type: .custom)
    private var imageWidthConstraint: Constraint?
    private var imageHeightConstraint: Constraint?
    private var textConstraints: [Constraint] = []
    private var imageConstraints: [Constraint] = []
    private var representedMessageID = ""
    private var imagePayload: ImageMessagePayload?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        setupViews()
        setupConstraints()
        setupStyles()
        setupBindings()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func prepareForReuse() {
        super.prepareForReuse()
        representedMessageID = ""
        imagePayload = nil
        onRetry = nil
        onPreviewImage = nil
        onLongPress = nil
        contentImageView.image = nil
    }

    func bind(message: MessageInfo, previousMessage: MessageInfo?, participant: RoomParticipant?) {
        representedMessageID = message.msgID
        let displayName = message.from.roomChatDisplayName(participant: participant)
        let stacked =
            previousMessage.map {
                $0.from.userID == message.from.userID && $0.isSentBySelf == message.isSentBySelf
                    && $0.status != .revoked
            } ?? false
        avatarView.alpha = stacked ? 0 : 1
        avatarView.text = displayName
        let participantAvatar = participant?.avatarURL ?? ""
        avatarView.url = participantAvatar.isEmpty ? message.from.avatarURL : participantAvatar
        nameLabel.text = displayName
        timeLabel.text = Self.timeFormatter.string(
            from: Date(timeIntervalSince1970: TimeInterval(message.timestamp ?? 0)))
        headerStack.isHidden = stacked
        statusLabel.isHidden = message.status != .sending
        failureButton.isHidden =
            !(message.isSentBySelf && (message.status == .sendFail || message.status == .violation))
        bubbleView.backgroundColor = message.isSentBySelf ? .roomKitBubbleSelfBg : .roomKitBubbleOtherBg
        messageTextLabel.textColor = message.isSentBySelf ? .roomKitBubbleSelfFg : .roomKitBubbleOtherFg
        configureStacks(isSelf: message.isSentBySelf, stacked: stacked)
        configurePayload(message)
    }

    private func setupViews() {
        contentView.addSubview(rootStack)
        headerStack.addArrangedSubview(nameLabel)
        headerStack.addArrangedSubview(timeLabel)
        contentStack.addArrangedSubview(headerStack)
        contentStack.addArrangedSubview(bubbleView)
        contentStack.addArrangedSubview(statusLabel)
        bubbleView.addSubview(messageTextLabel)
        bubbleView.addSubview(contentImageView)
    }

    private func setupConstraints() {
        rootStack.snp.makeConstraints {
            $0.edges.equalToSuperview().inset(UIEdgeInsets(top: 7, left: 12, bottom: 7, right: 12))
        }
        avatarView.snp.makeConstraints { $0.size.equalTo(28) }
        contentStack.snp.makeConstraints { $0.width.lessThanOrEqualTo(UIScreen.main.bounds.width * 0.72) }
        textConstraints = messageTextLabel.snp.prepareConstraints {
            $0.edges.equalToSuperview().inset(UIEdgeInsets(top: 6, left: 10, bottom: 6, right: 10))
        }
        imageConstraints = contentImageView.snp.prepareConstraints {
            $0.edges.equalToSuperview()
            imageWidthConstraint = $0.width.equalTo(190).constraint
            imageHeightConstraint = $0.height.equalTo(120).constraint
        }
        imageConstraints.forEach { $0.deactivate() }
        failureButton.snp.makeConstraints { $0.size.equalTo(16) }
    }

    private func setupStyles() {
        backgroundColor = .clear
        contentView.backgroundColor = .clear
        selectionStyle = .none
        rootStack.axis = .horizontal
        rootStack.alignment = .top
        rootStack.spacing = 8
        contentStack.axis = .vertical
        contentStack.spacing = 2
        headerStack.axis = .horizontal
        headerStack.spacing = 8
        headerStack.alignment = .center
        nameLabel.font = UIFont.systemFont(ofSize: 11, weight: .regular)
        nameLabel.textColor = .roomKitFgTertiary
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.snp.makeConstraints { $0.width.lessThanOrEqualTo(160) }
        timeLabel.font = UIFont.systemFont(ofSize: 11, weight: .regular)
        timeLabel.textColor = .roomKitFgTertiary
        timeLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        bubbleView.layer.cornerRadius = 12
        bubbleView.clipsToBounds = true
        messageTextLabel.font = UIFont.systemFont(ofSize: 13, weight: .regular)
        messageTextLabel.textColor = .roomKitFgPrimary
        messageTextLabel.numberOfLines = 0
        contentImageView.contentMode = .scaleAspectFill
        contentImageView.isUserInteractionEnabled = true
        contentImageView.clipsToBounds = true
        contentImageView.layer.cornerRadius = 8
        statusLabel.font = UIFont.systemFont(ofSize: 11, weight: .regular)
        statusLabel.textColor = .roomKitFgTertiary
        statusLabel.text = .chatSending
        failureButton.setTitle("!", for: .normal)
        failureButton.titleLabel?.font = .systemFont(ofSize: 12, weight: .bold)
        failureButton.setTitleColor(.roomKitFgOnDanger, for: .normal)
        failureButton.backgroundColor = .roomKitDanger
        failureButton.layer.cornerRadius = 8
        failureButton.accessibilityLabel = .chatRetry
    }

    private func setupBindings() {
        failureButton.addTarget(self, action: #selector(handleRetryTap), for: .touchUpInside)
        let previewTap = UITapGestureRecognizer(target: self, action: #selector(handleImageTap))
        contentImageView.addGestureRecognizer(previewTap)
        let longPress = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        contentView.addGestureRecognizer(longPress)
    }

    private func configureStacks(isSelf: Bool, stacked: Bool) {
        rootStack.arrangedSubviews.forEach {
            rootStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        let spacer = UIView()
        contentStack.alignment = isSelf ? .trailing : .leading
        headerStack.semanticContentAttribute = isSelf ? .forceRightToLeft : .forceLeftToRight
        rootStack.spacing = stacked ? 8 : 8
        if isSelf {
            rootStack.addArrangedSubview(spacer)
            if !failureButton.isHidden { rootStack.addArrangedSubview(failureButton) }
            rootStack.addArrangedSubview(contentStack)
            rootStack.addArrangedSubview(avatarView)
        } else {
            rootStack.addArrangedSubview(avatarView)
            rootStack.addArrangedSubview(contentStack)
            rootStack.addArrangedSubview(spacer)
        }
    }

    private func configurePayload(_ message: MessageInfo) {
        imagePayload = nil
        messageTextLabel.isHidden = true
        contentImageView.isHidden = true
        contentImageView.image = nil
        textConstraints.forEach { $0.deactivate() }
        imageConstraints.forEach { $0.deactivate() }
        switch message.messagePayload {
        case .text(let payload):
            textConstraints.forEach { $0.activate() }
            messageTextLabel.text = payload.text
            messageTextLabel.isHidden = false
        case .image(let payload):
            imagePayload = payload
            imageConstraints.forEach { $0.activate() }
            contentImageView.isHidden = false
            configureImage(payload, messageID: message.msgID)
        default:
            textConstraints.forEach { $0.activate() }
            messageTextLabel.text = ""
            messageTextLabel.isHidden = false
        }
    }

    private func configureImage(_ payload: ImageMessagePayload, messageID: String) {
        let width = max(payload.originalImageWidth, 1)
        let height = max(payload.originalImageHeight, 1)
        let displayWidth: CGFloat
        let displayHeight: CGFloat
        if width * 16 < height * 9 {
            displayWidth = 84.375
            displayHeight = 150
        } else {
            let scale = min(190 / CGFloat(width), 150 / CGFloat(height))
            displayWidth = max(CGFloat(width) * scale, 1)
            displayHeight = max(CGFloat(height) * scale, 1)
        }
        imageWidthConstraint?.update(offset: displayWidth)
        imageHeightConstraint?.update(offset: max(displayHeight, 60))
        let localPath = [payload.thumbImagePath, payload.largeImagePath, payload.originalImagePath].compactMap { $0 }
            .first { FileManager.default.fileExists(atPath: $0) }
        if let localPath, let image = UIImage(contentsOfFile: localPath) {
            contentImageView.image = image
            return
        }
        let url = payload.thumbImageURL ?? payload.largeImageURL ?? payload.originalImageURL
        RoomImageLoader.load(url: url) { [weak self] image in
            guard let self, self.representedMessageID == messageID else { return }
            self.contentImageView.image = image
        }
    }
}

extension RoomChatMessageCell {
    @objc private func handleRetryTap() { onRetry?() }

    @objc private func handleImageTap() {
        guard let imagePayload else { return }
        onPreviewImage?(imagePayload)
    }

    @objc private func handleLongPress(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        onLongPress?(bubbleView)
    }
}

final class RoomChatRevokedCell: UITableViewCell {

    var onReedit: ((String) -> Void)?

    private let contentStack = UIStackView()
    private let messageLabel = UILabel()
    private let reeditButton = UIButton(type: .custom)
    private var originalText = ""

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        setupViews()
        setupConstraints()
        setupStyles()
        setupBindings()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func bind(message: MessageInfo, participant: RoomParticipant?) {
        let displayName = message.from.roomChatDisplayName(participant: participant)
        messageLabel.text =
            message.isSentBySelf
            ? .chatYouRecalled : RoomKitResources.localizedFormat("roomkit.chat.recalled", displayName)
        if case .text(let payload) = message.messagePayload { originalText = payload.text } else { originalText = "" }
        reeditButton.isHidden = !message.isSentBySelf || originalText.isEmpty
    }

    private func setupViews() {
        contentView.addSubview(contentStack)
        contentStack.addArrangedSubview(messageLabel)
        contentStack.addArrangedSubview(reeditButton)
    }

    private func setupConstraints() {
        contentStack.snp.makeConstraints {
            $0.edges.equalToSuperview().inset(UIEdgeInsets(top: 10, left: 16, bottom: 10, right: 16))
        }
    }

    private func setupStyles() {
        backgroundColor = .clear
        contentView.backgroundColor = .clear
        selectionStyle = .none
        contentStack.axis = .vertical
        contentStack.alignment = .center
        contentStack.spacing = 2
        messageLabel.font = UIFont.systemFont(ofSize: 11, weight: .regular)
        messageLabel.textColor = .roomKitFgTertiary
        messageLabel.textAlignment = .center
        messageLabel.numberOfLines = 0
        reeditButton.setTitle(.chatReedit, for: .normal)
        reeditButton.setTitleColor(.roomKitAccent, for: .normal)
        reeditButton.titleLabel?.font = UIFont.systemFont(ofSize: 11, weight: .medium)
    }

    private func setupBindings() {
        reeditButton.addTarget(self, action: #selector(handleReeditTap), for: .touchUpInside)
    }
}

extension RoomChatRevokedCell {
    @objc private func handleReeditTap() {
        guard !originalText.isEmpty else { return }
        onReedit?(originalText)
    }
}

extension MessageSenderInfo {
    func roomChatDisplayName(participant: RoomParticipant?) -> String {
        let values = [participant?.nameCard, participant?.userName, nameCard, nickname, friendRemark, userID]
        return values.compactMap { $0 }.first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? ""
    }
}

private extension String {
    static let chatSending = RoomKitResources.localizedString("roomkit.chat.sending")
    static let chatRetry = RoomKitResources.localizedString("roomkit.chat.retry")
    static let chatYouRecalled = RoomKitResources.localizedString("roomkit.chat.you_recalled")
    static let chatReedit = RoomKitResources.localizedString("roomkit.chat.reedit")
}

private let chatTimeFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.dateFormat = "HH:mm"
    return formatter
}()

private extension RoomChatMessageCell { static var timeFormatter: DateFormatter { chatTimeFormatter } }
