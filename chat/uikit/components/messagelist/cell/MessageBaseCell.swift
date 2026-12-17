import Foundation
import UIKit
import SnapKit
import AtomicXCore

enum AuxiliaryTextDisplayState {
    case hidden
    case loading
    case text(content: String, footer: String?)
}

final class MessageBaseCell: UITableViewCell {
    var onAvatarTap: ((MessageInfo) -> Void)?

    var onAvatarLongPress: ((MessageInfo) -> Void)?

    var onResendRequested: ((MessageInfo) -> Void)?

    var onQuotePreviewTap: ((MessageInfo) -> Void)?

    var onBubbleLongPress: ((MessageInfo, CGRect) -> Void)?

    var onReactionEmojiTap: ((MessageInfo, MessageReaction) -> Void)?

    var onAuxiliaryTextLongPress: ((MessageInfo, String, CGRect) -> Void)?

    var onReadReceiptTap: ((MessageInfo) -> Void)?

    internal let reactionBar = MessageReactionBarView()

    private static let avatarSize: CGFloat = 40

    private static let checkboxSize: CGFloat = 22

    private static let checkboxMarginEnd = CGFloat(SpacingScheme.iconIconSpacing)

    private static let statusIconSize: CGFloat = 20

    private static let sendingIndicatorScale: CGFloat = 0.6

    private static let statusSlotGap = CGFloat(SpacingScheme.smallSpacing)

    private static let timeVerticalMargin = CGFloat(SpacingScheme.iconIconSpacing)

    private static let nicknameBottomMargin = CGFloat(SpacingScheme.iconTextSpacing)

    private static let bubbleMinHeight: CGFloat = 40

    private static let reactionBarTopInset = CGFloat(SpacingScheme.iconTextSpacing)

    private static let readReceiptCompressionPriority = UILayoutPriority(900)

    private static let bubbleStatusReservePriority = ConstraintPriority(950)

    private static let auxiliaryTextTopInset = CGFloat(SpacingScheme.iconTextSpacing)

    private static let auxiliaryAudioTopInset = CGFloat(SpacingScheme.iconTextSpacing)

    private static let violationTopInset: CGFloat = 2

    private static let quoteTopSpacing = CGFloat(SpacingScheme.iconTextSpacing)

    private var bubbleMaxWidth: CGFloat {
        let ratio = lastContext?.config._bubbleMaxWidthRatio ?? ChatMessageListConfig.defaultBubbleMaxWidthRatio
        return UIScreen.main.bounds.width * ratio
    }


    private static let nicknameDetailTimeSpacing = CGFloat(SpacingScheme.iconTextSpacing)

    private var message: MessageInfo?

    private var contentKind: MessageContentKind?

    private var contentView0: MessageContentView?

    private var lastContext: MessageContentContext?

    private var isMultiSelectModeActive = false

    private var reactionUsersProvider: ((MessageInfo, MessageReaction) -> [UserProfile])?

    private var normalBubbleColor: UIColor?

    private var activeBubbleAppearance: MessageBubbleAppearance?

    private var bubbleMinWidthConstraint: NSLayoutConstraint?

    private var bubbleMinHeightConstraint: NSLayoutConstraint?

    private var highlightGeneration = 0

    private let timeLabel = UILabel()

    private let bodyContainer = UIView()

    private let checkboxView = UIImageView()

    private let avatarView = ChatAvatarView()

    private let nicknameLabel = UILabel()

    private let detailTimeLabel = UILabel()

    private let statusImageView = UIImageView()

    private let sendingIndicator = UIActivityIndicatorView(style: .medium)

    private let bubbleColumn = UIView()

    private let quoteView = MessageQuoteBubbleView()

    private let contentContainer = MessageBubbleContainerView()

    private let bubbleTailView = MessageBubbleTailView()

    private let statusMarkLabel = UILabel()

    private let highlightOverlayView = UIView()

    private let readReceiptLabel = UILabel()

    private lazy var readReceiptTapGesture = UITapGestureRecognizer(target: self, action: #selector(handleReadReceiptTap))

    private let auxiliaryTextBubbleView = MessageAuxiliaryTextBubbleView()

    private let violationLabel = UILabel()

    private var isFilePayload: Bool {
        guard let payload = message?.messagePayload, case .file = payload else { return false }
        return true
    }

    private var isMediaPayload: Bool {
        guard let payload = message?.messagePayload else { return false }
        switch payload {
        case .image, .video:
            return true
        default:
            return false
        }
    }

    private var isMergedPayload: Bool {
        guard let payload = message?.messagePayload else { return false }
        if case .merged = payload { return true }
        return false
    }

    // MARK: - Init

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        LanguageHelper.applyLayoutDirection(to: self)
        constructViewHierarchy()
        setupViewStyle()
        bindInteraction()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Configure

    func configure(message: MessageInfo,
                   contentKind: MessageContentKind,
                   timeString: String?,
                   context: MessageContentContext,
                   isMultiSelectMode: Bool,
                   isSelected: Bool,
                   auxiliaryTextState: AuxiliaryTextDisplayState = .hidden,
                   reactionUsersProvider: ((MessageInfo, MessageReaction) -> [UserProfile])? = nil,
                   onReactionEmojiTap: ((MessageInfo, MessageReaction) -> Void)? = nil) {
        self.message = message
        self.lastContext = context
        self.isMultiSelectModeActive = isMultiSelectMode
        self.reactionUsersProvider = reactionUsersProvider
        self.onReactionEmojiTap = onReactionEmojiTap
        auxiliaryTextBubbleView.bubbleMaxWidthRatio = context.config._bubbleMaxWidthRatio
        installContentViewIfNeeded(kind: contentKind)
        contentView0?.bind(message: message, context: context)
        applyReadReceipt(message: message, context: context)
        applyQuote(message: message, isSupportQuote: context.config._isSupportQuote, isLeft: context.isLeft)

        applyTime(timeString, show: context.config._isShowTimeMessage)
        applyDetailTime(context.detailTimeText)
        applyAvatar(message: message, isLeft: context.isLeft, show: shouldShowAvatar(context: context))
        applyNickname(message: message, context: context)
        applyStatus(message: message)
        applyCheckbox(isMultiSelectMode: isMultiSelectMode, isSelected: isSelected)
        applyAuxiliaryText(message: message, state: auxiliaryTextState, isSelf: context.isSelf)
        applyReaction(message: message, context: context)
        applyViolation(message: message)

        rebuildLayout(context: context,
                      showAvatar: shouldShowAvatar(context: context),
                      showNickname: !nicknameLabel.isHidden,
                      showStatus: !statusImageView.isHidden || sendingIndicator.isAnimating || !readReceiptLabel.isHidden,
                      multiSelect: isMultiSelectMode)
    }

    var isMultiSelectCheckboxVisible: Bool {
        return !checkboxView.isHidden
    }

    func updateMultiSelectState(isMultiSelectMode: Bool, isSelected: Bool) {
        guard let context = lastContext else { return }
        isMultiSelectModeActive = isMultiSelectMode
        applyCheckbox(isMultiSelectMode: isMultiSelectMode, isSelected: isSelected)
        if let message = message {
            applyReaction(message: message, context: context)
        }
        rebuildLayout(context: context,
                      showAvatar: shouldShowAvatar(context: context),
                      showNickname: !nicknameLabel.isHidden,
                      showStatus: !statusImageView.isHidden || sendingIndicator.isAnimating || !readReceiptLabel.isHidden,
                      multiSelect: isMultiSelectMode)
    }

    func updateAuxiliaryTextState(state: AuxiliaryTextDisplayState) {
        guard let message = message, let context = lastContext else { return }
        applyAuxiliaryText(message: message, state: state, isSelf: context.isSelf)
        rebuildLayout(context: context,
                      showAvatar: shouldShowAvatar(context: context),
                      showNickname: !nicknameLabel.isHidden,
                      showStatus: !statusImageView.isHidden || sendingIndicator.isAnimating || !readReceiptLabel.isHidden,
                      multiSelect: !checkboxView.isHidden)
    }

    func updateReaction(message: MessageInfo) {
        guard let context = lastContext else { return }
        self.message = message
        applyReaction(message: message, context: context)
        rebuildLayout(context: context,
                      showAvatar: shouldShowAvatar(context: context),
                      showNickname: !nicknameLabel.isHidden,
                      showStatus: !statusImageView.isHidden || sendingIndicator.isAnimating || !readReceiptLabel.isHidden,
                      multiSelect: !checkboxView.isHidden)
    }

    // MARK: - Element Binding

    func updateMediaProgressIfNeeded(_ message: MessageInfo) {
        (contentView0 as? MessageFileContentView)?.updateProgress(message: message)
    }

    internal func playHighlightAnimation() {
        highlightGeneration += 1
        let generation = highlightGeneration
        let bubbleColor = normalBubbleColor ?? contentContainer.backgroundColor ?? .clear
        let spec = MessageBubbleStyler.highlightSpec(bubbleColor: bubbleColor, traitCollection: traitCollection)
        highlightOverlayView.layer.removeAllAnimations()
        highlightOverlayView.backgroundColor = spec.color
        highlightOverlayView.alpha = 0
        let segmentCount = MessageBubbleStyler.highlightFlashCount * 2
        let total = MessageBubbleStyler.highlightFlashDuration * TimeInterval(segmentCount)
        UIView.animateKeyframes(withDuration: total, delay: 0, options: []) {
            for index in 0..<segmentCount {
                let start = Double(index) / Double(segmentCount)
                UIView.addKeyframe(withRelativeStartTime: start, relativeDuration: 1 / Double(segmentCount)) {
                    self.highlightOverlayView.alpha = index % 2 == 0 ? spec.maxAlpha : 0
                }
            }
        } completion: { _ in
            guard self.highlightGeneration == generation else { return }
            self.highlightOverlayView.alpha = 0
        }
    }

    // MARK: - Reuse

    override func prepareForReuse() {
        super.prepareForReuse()
        contentView0?.unbind()
        timeLabel.text = nil
        nicknameLabel.text = nil
        detailTimeLabel.text = nil
        detailTimeLabel.isHidden = true
        statusImageView.image = nil
        sendingIndicator.stopAnimating()
        readReceiptLabel.isHidden = true
        readReceiptLabel.text = nil
        quoteView.isHidden = true
        auxiliaryTextBubbleView.isHidden = true
        auxiliaryTextBubbleView.reset()
        reactionBar.isHidden = true
        isMultiSelectModeActive = false
        reactionUsersProvider = nil
        onAvatarTap = nil
        onAvatarLongPress = nil
        onResendRequested = nil
        onQuotePreviewTap = nil
        onBubbleLongPress = nil
        onReactionEmojiTap = nil
        onAuxiliaryTextLongPress = nil
        onReadReceiptTap = nil
        highlightGeneration += 1
        highlightOverlayView.layer.removeAllAnimations()
        highlightOverlayView.alpha = 0
    }

    private func constructViewHierarchy() {
        selectionStyle = .none
        contentView.addSubview(timeLabel)
        contentView.addSubview(bodyContainer)
        bodyContainer.addSubview(checkboxView)
        bodyContainer.addSubview(avatarView)
        bodyContainer.addSubview(nicknameLabel)
        bodyContainer.addSubview(detailTimeLabel)
        bodyContainer.addSubview(statusImageView)
        bodyContainer.addSubview(sendingIndicator)
        bodyContainer.addSubview(bubbleColumn)
        bodyContainer.addSubview(readReceiptLabel)
        bodyContainer.addSubview(auxiliaryTextBubbleView)
        bubbleColumn.addSubview(quoteView)
        bubbleColumn.addSubview(contentContainer)
        bubbleColumn.addSubview(bubbleTailView)
        statusImageView.addSubview(statusMarkLabel)
        statusMarkLabel.snp.makeConstraints { make in
            make.center.equalToSuperview()
        }
        bodyContainer.addSubview(violationLabel)

        bodyContainer.addSubview(reactionBar)
        highlightOverlayView.isUserInteractionEnabled = false
        contentContainer.addSubview(highlightOverlayView)
        highlightOverlayView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
    }

    private func setupViewStyle() {
        backgroundColor = .clear
        contentView.backgroundColor = .clear
        timeLabel.textAlignment = .center
        timeLabel.font = FontScheme.fontTip
        timeLabel.textColor = TUIChatKitTheme.colors.textColorSummary
        nicknameLabel.font = FontScheme.fontCaption
        nicknameLabel.textColor = TUIChatKitTheme.colors.textColorSecondary
        detailTimeLabel.font = FontScheme.caption3Regular
        detailTimeLabel.textColor = TUIChatKitTheme.colors.textColorSecondary
        detailTimeLabel.isHidden = true
        detailTimeLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        detailTimeLabel.setContentHuggingPriority(.required, for: .horizontal)
        statusImageView.contentMode = .scaleAspectFit
        statusImageView.backgroundColor = TUIChatKitTheme.colors.buttonColorHangupDefault
        statusImageView.layer.cornerRadius = Self.statusIconSize / 2
        statusImageView.clipsToBounds = true
        statusMarkLabel.text = "!"
        statusMarkLabel.font = FontScheme.caption2Bold
        statusMarkLabel.textColor = TUIChatKitTheme.colors.textColorButton
        sendingIndicator.hidesWhenStopped = true
        sendingIndicator.transform = CGAffineTransform(scaleX: Self.sendingIndicatorScale, y: Self.sendingIndicatorScale)
        checkboxView.contentMode = .scaleAspectFit
        readReceiptLabel.font = FontScheme.fontCaption
        readReceiptLabel.textColor = TUIChatKitTheme.colors.textColorTertiary
        readReceiptLabel.numberOfLines = 1
        readReceiptLabel.lineBreakMode = .byTruncatingTail
        readReceiptLabel.setContentHuggingPriority(.required, for: .horizontal)
        readReceiptLabel.setContentCompressionResistancePriority(Self.readReceiptCompressionPriority, for: .horizontal)
        readReceiptLabel.isHidden = true
        violationLabel.font = FontScheme.caption3Regular
        violationLabel.textColor = TUIChatKitTheme.colors.textColorError
        violationLabel.isHidden = true
    }

    private func bindInteraction() {
        avatarView.isUserInteractionEnabled = true
        avatarView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleAvatarTap)))
        avatarView.addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(handleAvatarLongPress)))
        statusImageView.isUserInteractionEnabled = true
        statusImageView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleStatusTap)))
        quoteView.onTap = { [weak self] in
            guard let self = self, let message = self.message else { return }
            self.onQuotePreviewTap?(message)
        }
        contentContainer.isUserInteractionEnabled = true
        contentContainer.addGestureRecognizer(
            UILongPressGestureRecognizer(target: self, action: #selector(handleBubbleLongPress))
        )
        readReceiptLabel.isUserInteractionEnabled = true
        readReceiptLabel.addGestureRecognizer(readReceiptTapGesture)
    }

    @objc private func handleBubbleLongPress(_ gesture: UILongPressGestureRecognizer) {
        NSLog("[LongPressDebug] cell gesture state=\(gesture.state.rawValue)")
        guard gesture.state == .began, let message = self.message else { return }
        guard let window = self.window else { return }
        let frameInWindow = contentContainer.convert(contentContainer.bounds, to: window)
        NSLog("[LongPressDebug] cell callback fire, onBubbleLongPress=\(onBubbleLongPress == nil ? "nil" : "set")")
        onBubbleLongPress?(message, frameInWindow)
    }

    private func applyReaction(message: MessageInfo, context: MessageContentContext) {
        let supportReaction = context.config._isSupportReaction
        let displayableReactions = MessageReactionBarView.displayableReactions(from: message.reactionList)
        let isSendSuccess = message.status == .sendSuccess
        if supportReaction, isSendSuccess, !displayableReactions.isEmpty {
            reactionBar.isHidden = false
            let hp = context.config._horizontalPadding
            let avatarReserve = shouldShowAvatar(context: context) ? (Self.avatarSize + context.config._avatarSpacing) : 0
            let checkboxReserve = isMultiSelectModeActive ? (Self.checkboxSize + Self.checkboxMarginEnd) : 0
            let availableRowWidth = max(0, UIScreen.main.bounds.width - 2 * hp - avatarReserve - checkboxReserve)
            let maxRowWidth = min(bubbleMaxWidth, availableRowWidth)
            let onEmojiClick: ((MessageReaction) -> Void)? = (!isMultiSelectModeActive && onReactionEmojiTap != nil)
                ? { [weak self] reaction in
                    guard let self = self, let currentMessage = self.message else { return }
                    self.onReactionEmojiTap?(currentMessage, reaction)
                }
                : nil
            reactionBar.bind(
                message: message,
                maxWidth: maxRowWidth,
                isLeft: context.isLeft,
                onEmojiClick: onEmojiClick,
                reactionUsersProvider: reactionUsersProvider
            )
        } else {
            reactionBar.isHidden = true
        }
    }

    private func applyViolation(message: MessageInfo) {
        if message.status == .violation {
            violationLabel.text = LocalizedChatString("MessageTypeSecurityStrikeInfo")
            violationLabel.isHidden = false
        } else {
            violationLabel.isHidden = true
        }
    }

    private func applyAuxiliaryText(message: MessageInfo, state: AuxiliaryTextDisplayState, isSelf: Bool) {
        switch state {
        case .hidden:
            auxiliaryTextBubbleView.isHidden = true
            auxiliaryTextBubbleView.reset()
        case .loading:
            auxiliaryTextBubbleView.isHidden = false
            auxiliaryTextBubbleView.bind(isSelf: isSelf, isLoading: true, contentText: nil, footerText: nil)
            auxiliaryTextBubbleView.onLongPress = nil
        case .text(let content, let footer):
            auxiliaryTextBubbleView.isHidden = false
            auxiliaryTextBubbleView.bind(isSelf: isSelf, isLoading: false, contentText: content, footerText: footer)
            auxiliaryTextBubbleView.onLongPress = { [weak self] in
                guard let self = self, let msg = self.message, let window = self.window else { return }
                let anchorFrame = self.auxiliaryTextBubbleView.convert(self.auxiliaryTextBubbleView.bounds, to: window)
                self.onAuxiliaryTextLongPress?(msg, content, anchorFrame)
            }
        }
    }

    private func applyReadReceipt(message: MessageInfo, context: MessageContentContext) {
        guard context.showsReadReceipt, MessageReadReceiptHelper.shouldShowReadReceipt(message) else {
            readReceiptLabel.isHidden = true
            readReceiptLabel.text = nil
            return
        }
        readReceiptLabel.text = MessageReadReceiptHelper.receiptText(message)
        let isUnread = MessageReadReceiptHelper.displayState(message) == .unread
        readReceiptLabel.textColor = isUnread ? TUIChatKitTheme.colors.textColorLink : TUIChatKitTheme.colors.textColorTertiary
        readReceiptLabel.isHidden = false
        readReceiptTapGesture.isEnabled = !context.isMultiSelectMode
    }

    @objc private func handleReadReceiptTap() {
        guard let message = message, message.conversationType == .group else { return }
        onReadReceiptTap?(message)
    }

    private func installContentViewIfNeeded(kind: MessageContentKind) {
        guard contentKind != kind || contentView0 == nil else { return }
        contentView0?.unbind()
        contentView0?.removeFromSuperview()
        let view = MessageContentViewFactory.makeContentView(for: kind)
        contentContainer.insertSubview(view, belowSubview: highlightOverlayView)
        view.snp.makeConstraints { make in
            make.top.leading.trailing.equalToSuperview()
            make.height.greaterThanOrEqualTo(Self.bubbleMinHeight)
        }
        contentView0 = view
        contentKind = kind
    }

    private func applyBubbleMinimumSize(_ size: MessageBubbleSize?) {
        bubbleMinWidthConstraint?.isActive = false
        bubbleMinHeightConstraint?.isActive = false
        bubbleMinWidthConstraint = nil
        bubbleMinHeightConstraint = nil
        if let width = size?.width {
            let constraint = contentContainer.widthAnchor.constraint(greaterThanOrEqualToConstant: width)
            constraint.isActive = true
            bubbleMinWidthConstraint = constraint
        }
        if let height = size?.height {
            let constraint = contentContainer.heightAnchor.constraint(greaterThanOrEqualToConstant: height)
            constraint.isActive = true
            bubbleMinHeightConstraint = constraint
        }
    }

    private func shouldShowAvatar(context: MessageContentContext) -> Bool {
        return context.isLeft ? context.config._isShowLeftAvatar : context.config._isShowRightAvatar
    }

    private func applyTime(_ timeString: String?, show: Bool) {
        if let timeString = timeString, show, !timeString.isEmpty {
            timeLabel.text = timeString
            timeLabel.isHidden = false
        } else {
            timeLabel.text = nil
            timeLabel.isHidden = true
        }
    }

    private func applyAvatar(message: MessageInfo, isLeft: Bool, show: Bool) {
        avatarView.isHidden = !show
        guard show else { return }
        let displayName = Self.senderDisplayName(of: message.from)
        avatarView.configure(avatarURL: message.from.avatarURL, fallbackName: displayName)
    }

    private static func senderDisplayName(of sender: MessageSenderInfo) -> String {
        if let nameCard = sender.nameCard, !nameCard.isEmpty { return nameCard }
        if let friendRemark = sender.friendRemark, !friendRemark.isEmpty { return friendRemark }
        if let nickname = sender.nickname, !nickname.isEmpty { return nickname }
        return sender.userID
    }

    private func applyNickname(message: MessageInfo, context: MessageContentContext) {
        let policyShowsNickname = context.isSelf
            ? context.config._alignment != .twoSided
            : context.isGroupChat
        let configShowsNickname = context.isLeft ? context.config._isShowLeftNickname : context.config._isShowRightNickname
        if policyShowsNickname && configShowsNickname {
            nicknameLabel.text = Self.senderDisplayName(of: message.from)
            nicknameLabel.isHidden = false
        } else {
            nicknameLabel.text = nil
            nicknameLabel.isHidden = true
        }
    }

    private func applyDetailTime(_ text: String?) {
        detailTimeLabel.text = text
        detailTimeLabel.isHidden = text == nil
    }

    private func applyStatus(message: MessageInfo) {
        sendingIndicator.stopAnimating()
        statusImageView.isHidden = true
        switch message.status {
        case .sendFail, .violation:
            statusImageView.isHidden = false
        case .sending:
            sendingIndicator.startAnimating()
        default:
            break
        }
    }

    private func applyQuote(message: MessageInfo, isSupportQuote: Bool, isLeft: Bool) {
        if isSupportQuote, let quoteInfo = message.quoteInfo, !quoteInfo.msgID.isEmpty {
            quoteView.isHidden = false
            quoteView.bind(quoteInfo: quoteInfo)
        } else {
            quoteView.isHidden = true
        }
    }

    private func layoutBubbleColumnContent(showQuote: Bool, isLeft: Bool, maxWidth: CGFloat) {
        if showQuote {
            contentContainer.snp.remakeConstraints { make in
                make.top.equalToSuperview()
                make.width.equalTo(0).priority(.low)
                if isLeft {
                    make.leading.equalToSuperview()
                    make.trailing.lessThanOrEqualToSuperview()
                } else {
                    make.trailing.equalToSuperview()
                    make.leading.greaterThanOrEqualToSuperview()
                }
            }
            quoteView.snp.remakeConstraints { make in
                make.top.equalTo(contentContainer.snp.bottom).offset(Self.quoteTopSpacing)
                make.bottom.equalToSuperview()
                make.width.lessThanOrEqualTo(maxWidth)
                make.width.equalTo(0).priority(.low)
                if isLeft {
                    make.leading.equalToSuperview()
                    make.trailing.lessThanOrEqualToSuperview()
                } else {
                    make.trailing.equalToSuperview()
                    make.leading.greaterThanOrEqualToSuperview()
                }
            }
        } else {
            quoteView.snp.removeConstraints()
            contentContainer.snp.remakeConstraints { make in
                make.edges.equalToSuperview()
            }
        }
    }

    private func applyCheckbox(isMultiSelectMode: Bool, isSelected: Bool) {
        checkboxView.isHidden = !isMultiSelectMode
        readReceiptTapGesture.isEnabled = !isMultiSelectMode
        guard isMultiSelectMode else { return }
        let colors = TUIChatKitTheme.colors
        if isSelected {
            checkboxView.image = AtomicXChatResources.image(named: "message_select_on")?.tintedKeepingWhite(colors.checkboxColorSelected)
        } else {
            checkboxView.image = AtomicXChatResources.image(named: "message_select_off")?.withRenderingMode(.alwaysTemplate)
            checkboxView.tintColor = colors.textColorDisable
        }
    }

    private func applyBubbleBackground(context: MessageContentContext) {
        let colors = TUIChatKitTheme.colors

        (contentView0 as? MessageMergedContentView)?.setCardChromeHidden(true)
        // File and merged-record messages render as a white card on both sides (as in WeChat), not the own green bubble.
        let usesOwnBubbleColor = context.isSelf && !isFilePayload && !isMergedPayload
        normalBubbleColor = usesOwnBubbleColor ? colors.bgColorBubbleOwn : colors.bgColorBubbleReciprocal

        if isMediaPayload || contentView0?.drawsOwnBackground == true {
            activeBubbleAppearance = nil
            normalBubbleColor = .clear
            contentContainer.applyAppearance(background: nil, stroke: nil)
            contentContainer.customCornerRadii = nil
            contentContainer.backgroundColor = .clear
            contentContainer.layer.mask = nil
            contentContainer.layer.cornerRadius = 0
            contentContainer.layer.borderWidth = 0
            contentContainer.layer.borderColor = nil
            contentContainer.clipsToBounds = true
            contentContainer.isCustomMaskEnabled = false
            highlightOverlayView.layer.cornerRadius = MessageBubbleStyler.cornerRadius
            applyBubbleTail(visible: false, context: context)
            return
        }

        if let appearance = context.config.resolvedBubbleAppearance(isSelf: context.isSelf, isLeft: context.isLeft) {
            applyCustomBubbleAppearance(appearance, context: context)
            applyBubbleTail(visible: false, context: context)
            return
        }

        activeBubbleAppearance = nil
        contentContainer.applyAppearance(background: nil, stroke: nil)
        contentContainer.customCornerRadii = nil
        contentContainer.layer.cornerRadius = 0
        contentContainer.layer.borderWidth = 0
        contentContainer.layer.borderColor = nil

        contentContainer.isLeftBubble = context.isLeft
        contentContainer.isCustomMaskEnabled = true
        highlightOverlayView.layer.cornerRadius = 0
        MessageBubbleStyler.apply(to: contentContainer,
                                  isSelf: usesOwnBubbleColor,
                                  isLeft: context.isLeft)
        applyBubbleTail(visible: true, context: context)
    }

    private func applyBubbleTail(visible: Bool, context: MessageContentContext) {
        bubbleTailView.isHidden = !visible
        guard visible else {
            bubbleTailView.snp.removeConstraints()
            return
        }
        let isRTL = effectiveUserInterfaceLayoutDirection == .rightToLeft
        bubbleTailView.pointsLeft = context.isLeft != isRTL
        bubbleTailView.fillColor = normalBubbleColor ?? .clear
        let size = MessageBubbleStyler.tailSize
        bubbleTailView.snp.remakeConstraints { make in
            make.top.equalTo(contentContainer).offset(MessageBubbleStyler.tailTopOffset)
            make.width.equalTo(size.width)
            make.height.equalTo(size.height)
            if context.isLeft {
                make.trailing.equalTo(contentContainer.snp.leading).offset(MessageBubbleStyler.tailOverlap)
            } else {
                make.leading.equalTo(contentContainer.snp.trailing).offset(-MessageBubbleStyler.tailOverlap)
            }
        }
    }

    private func applyCustomBubbleAppearance(_ appearance: MessageBubbleAppearance, context: MessageContentContext) {
        activeBubbleAppearance = appearance
        contentContainer.applyAppearance(background: appearance.background, stroke: appearance.stroke)
        if case .color(let color) = appearance.background {
            normalBubbleColor = color
        }
        if let cornerRadius = appearance.cornerRadius {
            contentContainer.isCustomMaskEnabled = false
            contentContainer.layer.mask = nil
            contentContainer.customCornerRadii = (
                topLeft: cornerRadius.topLeft ?? MessageBubbleStyler.cornerRadius,
                topRight: cornerRadius.topRight ?? MessageBubbleStyler.cornerRadius,
                bottomLeft: cornerRadius.bottomLeft ?? MessageBubbleStyler.cornerRadius,
                bottomRight: cornerRadius.bottomRight ?? MessageBubbleStyler.cornerRadius
            )
        } else {
            contentContainer.customCornerRadii = nil
            contentContainer.isLeftBubble = context.isLeft
            contentContainer.isCustomMaskEnabled = true
        }
        contentContainer.clipsToBounds = true
        contentContainer.setNeedsLayout()
    }

    @objc private func handleAvatarTap() {
        guard let message = message, !message.isSentBySelf else { return }
        onAvatarTap?(message)
    }

    @objc private func handleAvatarLongPress(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began, let message = message, !message.isSentBySelf else { return }
        onAvatarLongPress?(message)
    }

    @objc private func handleStatusTap() {
        guard let message = message, message.status == .sendFail else { return }
        onResendRequested?(message)
    }

    private func rebuildLayout(context: MessageContentContext,
                              showAvatar: Bool,
                              showNickname: Bool,
                              showStatus: Bool,
                              multiSelect: Bool) {
        applyBubbleBackground(context: context)
        applyBubbleMinimumSize(activeBubbleAppearance?.minimumSize)
        let hp = context.config._horizontalPadding
        let avatarSpacing = context.config._avatarSpacing
        let cellSpacing = context.config._cellSpacing
        let timeShown = !timeLabel.isHidden
        let statusReserve = resolveStatusReserve(showStatus: showStatus)
        let effectiveBubbleMaxWidth = resolveEffectiveBubbleMaxWidth(
            isLeft: context.isLeft,
            showAvatar: showAvatar,
            showNickname: showNickname,
            multiSelect: multiSelect,
            hp: hp,
            avatarSpacing: avatarSpacing,
            statusReserve: statusReserve
        )
        (contentView0 as? MessageBubbleMaxWidthUpdatable)?.updateMaxBubbleWidth(effectiveBubbleMaxWidth)
        layoutBubbleColumnContent(showQuote: !quoteView.isHidden, isLeft: context.isLeft, maxWidth: effectiveBubbleMaxWidth)

        layoutHeader(timeShown: timeShown, cellSpacing: cellSpacing)
        layoutCheckbox(show: multiSelect, leadingInset: hp)

        if context.isLeft {
            layoutLeft(showAvatar: showAvatar, showNickname: showNickname, showStatus: showStatus,
                       multiSelect: multiSelect, hp: hp, avatarSpacing: avatarSpacing,
                       statusReserve: statusReserve)
        } else {
            layoutRight(showAvatar: showAvatar, showNickname: showNickname, showStatus: showStatus,
                        multiSelect: multiSelect, hp: hp, avatarSpacing: avatarSpacing,
                        statusReserve: statusReserve)
        }
    }

    private func resolveStatusReserve(showStatus: Bool) -> CGFloat {
        guard showStatus else { return 0 }
        var contentWidth: CGFloat = 0
        if !statusImageView.isHidden || sendingIndicator.isAnimating {
            contentWidth = max(contentWidth, Self.statusIconSize)
        }
        if !readReceiptLabel.isHidden {
            contentWidth = max(contentWidth, ceil(readReceiptLabel.intrinsicContentSize.width))
        }
        guard contentWidth > 0 else { return 0 }
        return contentWidth + Self.statusSlotGap
    }

    private func resolveEffectiveBubbleMaxWidth(isLeft: Bool,
                                                showAvatar: Bool,
                                                showNickname: Bool,
                                                multiSelect: Bool,
                                                hp: CGFloat,
                                                avatarSpacing: CGFloat,
                                                statusReserve: CGFloat) -> CGFloat {
        let screenWidth = window?.bounds.width ?? UIScreen.main.bounds.width
        let containerWidth = screenWidth > 0 ? screenWidth : UIScreen.main.bounds.width
        let checkboxReserve: CGFloat = multiSelect ? (Self.checkboxSize + Self.checkboxMarginEnd) : 0
        let avatarReserve: CGFloat = showAvatar ? (Self.avatarSize + avatarSpacing) : 0
        let detailTimeReserve: CGFloat
        if !detailTimeLabel.isHidden && (!isLeft || !showNickname) {
            detailTimeReserve = ceil(detailTimeLabel.intrinsicContentSize.width) + Self.nicknameDetailTimeSpacing
        } else {
            detailTimeReserve = 0
        }
        let availableWidth = max(0, containerWidth - hp * 2 - checkboxReserve - avatarReserve - detailTimeReserve - statusReserve)
        return min(bubbleMaxWidth, availableWidth)
    }

    private func layoutHeader(timeShown: Bool, cellSpacing: CGFloat) {
        let timeToBody = Self.timeVerticalMargin
        timeLabel.snp.remakeConstraints { make in
            make.top.equalToSuperview().offset(timeShown ? Self.timeVerticalMargin : 0)
            make.centerX.equalToSuperview()
            if !timeShown { make.height.equalTo(0) }
        }
        bodyContainer.snp.remakeConstraints { make in
            make.top.equalTo(timeLabel.snp.bottom).offset(timeShown ? timeToBody : cellSpacing)
            make.leading.trailing.equalToSuperview()
            make.bottom.equalToSuperview().offset(-cellSpacing)
        }
    }

    private func layoutCheckbox(show: Bool, leadingInset: CGFloat) {
        guard show else {
            checkboxView.snp.removeConstraints()
            return
        }
        checkboxView.snp.remakeConstraints { make in
            make.leading.equalToSuperview().offset(leadingInset)
            make.centerY.equalTo(bubbleColumn)
            make.width.height.equalTo(Self.checkboxSize)
        }
    }

    private func layoutLeft(showAvatar: Bool, showNickname: Bool, showStatus: Bool,
                            multiSelect: Bool, hp: CGFloat, avatarSpacing: CGFloat,
                            statusReserve: CGFloat) {
        avatarView.snp.removeConstraints()
        nicknameLabel.snp.removeConstraints()
        detailTimeLabel.snp.removeConstraints()
        if showAvatar {
            avatarView.snp.makeConstraints { make in
                if multiSelect {
                    make.leading.equalTo(checkboxView.snp.trailing).offset(Self.checkboxMarginEnd)
                } else {
                    make.leading.equalToSuperview().offset(hp)
                }
                make.top.equalToSuperview()
                make.width.height.equalTo(Self.avatarSize)
                make.bottom.lessThanOrEqualToSuperview()
            }
        }

        bubbleColumn.snp.remakeConstraints { make in
            if showAvatar {
                make.leading.equalTo(avatarView.snp.trailing).offset(avatarSpacing)
            } else if multiSelect {
                make.leading.equalTo(checkboxView.snp.trailing).offset(Self.checkboxMarginEnd)
            } else {
                make.leading.equalToSuperview().offset(hp)
            }
            if showNickname {
                make.top.equalTo(nicknameLabel.snp.bottom).offset(Self.nicknameBottomMargin)
            } else {
                make.top.equalToSuperview()
            }
            make.bottom.lessThanOrEqualToSuperview()
            if detailTimeLabel.isHidden || showNickname {
                make.trailing.lessThanOrEqualToSuperview().offset(-hp)
                if statusReserve > 0 {
                    make.trailing.lessThanOrEqualToSuperview().offset(-(hp + statusReserve)).priority(Self.bubbleStatusReservePriority)
                }
            } else {
                make.trailing.lessThanOrEqualTo(detailTimeLabel.snp.leading).offset(-Self.nicknameDetailTimeSpacing)
                if statusReserve > 0 {
                    make.trailing.lessThanOrEqualTo(detailTimeLabel.snp.leading)
                        .offset(-(Self.nicknameDetailTimeSpacing + statusReserve))
                        .priority(Self.bubbleStatusReservePriority)
                }
            }
            make.width.equalTo(0).priority(.low)
        }

        if showNickname {
            nicknameLabel.snp.makeConstraints { make in
                make.leading.equalTo(bubbleColumn.snp.leading)
                make.top.equalToSuperview()
                if detailTimeLabel.isHidden {
                    make.trailing.lessThanOrEqualToSuperview().offset(-(hp + statusReserve))
                } else {
                    make.trailing.lessThanOrEqualTo(detailTimeLabel.snp.leading).offset(-Self.nicknameDetailTimeSpacing)
                }
            }
        }
        if !detailTimeLabel.isHidden {
            detailTimeLabel.snp.makeConstraints { make in
                make.trailing.equalToSuperview().offset(-hp)
                if showNickname {
                    make.centerY.equalTo(nicknameLabel)
                } else {
                    make.top.equalToSuperview()
                }
            }
        }

        let belowBubbleLeadingBound = hp + (multiSelect ? (Self.checkboxSize + Self.checkboxMarginEnd) : 0)
        layoutStatusSlot(show: showStatus, isLeft: true, showNickname: showNickname, multiSelect: multiSelect, hp: hp)
        layoutReactionBar(isLeft: true, hp: hp, leadingBound: belowBubbleLeadingBound)
        layoutAuxiliaryTextBubble(isLeft: true, hp: hp, multiSelect: multiSelect)
        layoutViolationLabel(isLeft: true, hp: hp)
    }

    private func layoutRight(showAvatar: Bool, showNickname: Bool, showStatus: Bool,
                             multiSelect: Bool, hp: CGFloat, avatarSpacing: CGFloat,
                             statusReserve: CGFloat) {
        avatarView.snp.removeConstraints()
        nicknameLabel.snp.removeConstraints()
        detailTimeLabel.snp.removeConstraints()
        if showAvatar {
            avatarView.snp.makeConstraints { make in
                if detailTimeLabel.isHidden {
                    make.trailing.equalToSuperview().offset(-hp)
                } else {
                    make.trailing.equalTo(detailTimeLabel.snp.leading).offset(-Self.nicknameDetailTimeSpacing)
                }
                make.top.equalToSuperview()
                make.width.height.equalTo(Self.avatarSize)
                make.bottom.lessThanOrEqualToSuperview()
            }
        }

        let belowBubbleLeadingBound = hp + (multiSelect ? (Self.checkboxSize + Self.checkboxMarginEnd) : 0)
        let leadingBound = belowBubbleLeadingBound + statusReserve
        bubbleColumn.snp.remakeConstraints { make in
            if showAvatar {
                make.trailing.equalTo(avatarView.snp.leading).offset(-avatarSpacing)
            } else if !detailTimeLabel.isHidden {
                make.trailing.equalTo(detailTimeLabel.snp.leading).offset(-Self.nicknameDetailTimeSpacing)
            } else {
                make.trailing.equalToSuperview().offset(-hp)
            }
            if showNickname {
                make.top.equalTo(nicknameLabel.snp.bottom).offset(Self.nicknameBottomMargin)
            } else {
                make.top.equalToSuperview()
            }
            make.bottom.lessThanOrEqualToSuperview()
            make.leading.greaterThanOrEqualToSuperview().offset(belowBubbleLeadingBound)
            if statusReserve > 0 {
                make.leading.greaterThanOrEqualToSuperview().offset(leadingBound).priority(Self.bubbleStatusReservePriority)
            }
            make.width.equalTo(0).priority(.low)
        }

        if showNickname {
            nicknameLabel.snp.makeConstraints { make in
                make.trailing.equalTo(bubbleColumn.snp.trailing)
                make.top.equalToSuperview()
                make.leading.greaterThanOrEqualToSuperview().offset(leadingBound)
            }
        }
        if !detailTimeLabel.isHidden {
            detailTimeLabel.snp.makeConstraints { make in
                make.trailing.equalToSuperview().offset(-hp)
                if showNickname {
                    make.centerY.equalTo(nicknameLabel)
                } else {
                    make.top.equalToSuperview()
                }
            }
        }

        layoutStatusSlot(show: showStatus, isLeft: false, showNickname: showNickname, multiSelect: multiSelect, hp: hp)
        layoutReactionBar(isLeft: false, hp: hp, leadingBound: belowBubbleLeadingBound)
        layoutAuxiliaryTextBubble(isLeft: false, hp: hp, multiSelect: multiSelect)
        layoutViolationLabel(isLeft: false, hp: hp)
    }

    private func layoutReactionBar(isLeft: Bool, hp: CGFloat, leadingBound: CGFloat) {
        guard let contentView = contentView0 else { return }
        let contentInsets = activeBubbleAppearance?.contentInsets ?? .zero
        contentView.snp.remakeConstraints { make in
            make.top.equalToSuperview().offset(contentInsets.top)
            make.leading.equalToSuperview().offset(contentInsets.left)
            make.trailing.equalToSuperview().offset(-contentInsets.right)
            make.height.greaterThanOrEqualTo(Self.bubbleMinHeight)
            make.bottom.equalToSuperview().offset(-contentInsets.bottom)
        }
        guard !reactionBar.isHidden else {
            reactionBar.snp.removeConstraints()
            return
        }
        let isLastView = auxiliaryTextBubbleView.isHidden && violationLabel.isHidden
        reactionBar.snp.remakeConstraints { make in
            make.top.equalTo(bubbleColumn.snp.bottom).offset(Self.reactionBarTopInset)
            if isLastView {
                make.bottom.equalToSuperview()
            }
            if isLeft {
                make.leading.equalTo(bubbleColumn.snp.leading)
                make.trailing.lessThanOrEqualToSuperview().offset(-hp)
            } else {
                make.trailing.equalTo(bubbleColumn.snp.trailing)
                make.leading.greaterThanOrEqualToSuperview().offset(leadingBound)
            }
        }
    }

    private var chainAnchorBottom: ConstraintItem {
        return reactionBar.isHidden ? bubbleColumn.snp.bottom : reactionBar.snp.bottom
    }

    private func layoutViolationLabel(isLeft: Bool, hp: CGFloat) {
        if violationLabel.isHidden {
            violationLabel.snp.removeConstraints()
            return
        }
        violationLabel.snp.remakeConstraints { make in
            make.top.equalTo(chainAnchorBottom).offset(Self.violationTopInset)
            make.bottom.equalToSuperview()
            if isLeft {
                make.leading.equalTo(bubbleColumn)
                make.trailing.lessThanOrEqualToSuperview().offset(-hp)
            } else {
                make.trailing.equalTo(bubbleColumn)
                make.leading.greaterThanOrEqualToSuperview().offset(hp)
            }
        }
    }

    private func layoutAuxiliaryTextBubble(isLeft: Bool, hp: CGFloat, multiSelect: Bool) {
        guard !auxiliaryTextBubbleView.isHidden else {
            auxiliaryTextBubbleView.snp.removeConstraints()
            return
        }
        let topInset = contentKind == .audio ? Self.auxiliaryAudioTopInset : Self.auxiliaryTextTopInset
        let leadingBound = hp + (multiSelect ? (Self.checkboxSize + Self.checkboxMarginEnd) : 0)
        auxiliaryTextBubbleView.snp.remakeConstraints { make in
            make.top.equalTo(chainAnchorBottom).offset(topInset)
            make.bottom.equalToSuperview()
            if isLeft {
                make.leading.equalTo(bubbleColumn)
                make.trailing.lessThanOrEqualToSuperview().offset(-hp)
            } else {
                make.trailing.equalTo(bubbleColumn)
                make.leading.greaterThanOrEqualToSuperview().offset(leadingBound)
            }
        }
    }

    private func layoutStatusSlot(show: Bool, isLeft: Bool, showNickname: Bool, multiSelect: Bool, hp: CGFloat) {
        guard show else {
            statusImageView.snp.removeConstraints()
            sendingIndicator.snp.removeConstraints()
            readReceiptLabel.snp.removeConstraints()
            return
        }
        statusImageView.snp.remakeConstraints { make in
            if isLeft {
                make.leading.equalTo(contentContainer.snp.trailing).offset(Self.statusSlotGap)
            } else {
                make.trailing.equalTo(contentContainer.snp.leading).offset(-Self.statusSlotGap)
            }
            make.bottom.equalTo(contentContainer)
            make.width.height.equalTo(Self.statusIconSize)
        }
        sendingIndicator.snp.remakeConstraints { make in
            make.center.equalTo(statusImageView)
        }
        if !readReceiptLabel.isHidden {
            readReceiptLabel.snp.remakeConstraints { make in
                if isLeft {
                    make.leading.equalTo(contentContainer.snp.trailing).offset(Self.statusSlotGap)
                    if !detailTimeLabel.isHidden && !showNickname {
                        make.trailing.lessThanOrEqualTo(detailTimeLabel.snp.leading).offset(-Self.nicknameDetailTimeSpacing)
                    } else {
                        make.trailing.lessThanOrEqualToSuperview().offset(-hp)
                    }
                } else {
                    make.trailing.equalTo(contentContainer.snp.leading).offset(-Self.statusSlotGap)
                    if multiSelect {
                        make.leading.greaterThanOrEqualTo(checkboxView.snp.trailing).offset(Self.checkboxMarginEnd)
                    } else {
                        make.leading.greaterThanOrEqualToSuperview().offset(hp)
                    }
                }
                make.bottom.equalTo(contentContainer)
            }
        } else {
            readReceiptLabel.snp.removeConstraints()
        }
    }
}