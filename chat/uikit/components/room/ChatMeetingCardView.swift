import UIKit
import Combine
import SnapKit
import AtomicXCore

internal final class ChatMeetingCardView: UIView, MessageContentView, UIGestureRecognizerDelegate {
    private enum Layout {
        static let spacing = TUIChatKitTheme.spacing
        static let width = CGFloat(spacing.cardSpacing * 7)
        static let widthRatio: CGFloat = 5.0 / 8.0
        static let headerHeight = CGFloat(spacing.maxSpacing + spacing.titleSpacing + spacing.iconTextSpacing)
        static let footerHeight = CGFloat(spacing.cardSpacing + spacing.iconIconSpacing)
        static let padding = CGFloat(spacing.iconIconSpacing)
        static let cornerRadius = CGFloat(TUIChatKitTheme.radius.smallRadius)
        static let avatarSize = ChatAvatarSize.s.size
        static let avatarSpacing = CGFloat(spacing.smallSpacing)
        static let actionHeight = CGFloat(spacing.titleSpacing)
        static let statusHeight = CGFloat(spacing.bubbleSpacing)
        static let titleHeight = CGFloat(spacing.normalSpacing)
        static let iconSize = CGSize(width: CGFloat(spacing.bubbleSpacing), height: CGFloat(spacing.iconIconSpacing))
        static let titleGap = CGFloat(spacing.iconTextSpacing)
        static let avatarGap = CGFloat(spacing.smallSpacing)
        static let actionHorizontalInset = CGFloat(spacing.iconIconSpacing)
        static let titleFont = TUIChatKitTheme.fonts.caption1Medium
        static let statusFont = TUIChatKitTheme.fonts.caption3Regular
        static let detailFont = TUIChatKitTheme.fonts.caption2Regular
    }

    private enum Appearance {
        static let colors = TUIChatKitTheme.colors
        static let activeHeader = colors.bgColorEntryCard
        static let runningForeground = colors.textColorSuccess
        static let title = colors.textColorPrimary
        static let secondary = colors.textColorSecondary
        static let endedForeground = colors.textColorSummary
        static let accent = colors.tagColorLevel1
        static let inviteForeground = colors.textColorLinkDisabled
        static let inviteBackground = colors.bgColorEntryCard
        static let joinedBackground = colors.buttonColorSecondaryDefault
    }

    var drawsOwnBackground: Bool { true }
    private let header = UIView()
    private let footer = UIView()
    private let meetingIcon = UIImageView(image: AtomicXChatResources.image(named: "demo_meeting_camera")?.withRenderingMode(.alwaysTemplate))
    private let statusLabel = UILabel()
    private let titleLabel = UILabel()
    private let avatarScrollView = UIScrollView()
    private let avatarRow = UIStackView()
    private let avatars = UIStackView()
    private let detailLabel = UILabel()
    private let joinButton = ExpandedHitButton(type: .system)
    private let inviteButton = ExpandedHitButton(type: .system)
    private let centeredStatus = UIStackView()
    private let centeredLabel = UILabel()
    private let activity = UIActivityIndicatorView(style: .medium)
    private var meeting: ChatMeetingMessage?
    private var messageIsSending = false
    private var messageSendFailed = false
    private var allowsActions = true
    private var subscriptions = Set<AnyCancellable>()
    private var renderedAvatars: [ChatMeetingPerson] = []
    private var renderedStatuses: [String: ChatRoomParticipantStatus] = [:]

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = Layout.cornerRadius
        clipsToBounds = true
        let tap = UITapGestureRecognizer(target: self, action: #selector(openMeeting))
        tap.delegate = self
        tap.cancelsTouchesInView = false
        addGestureRecognizer(tap)
        addSubview(header)
        addSubview(footer)
        header.snp.makeConstraints {
            $0.top.leading.trailing.equalToSuperview()
            $0.height.equalTo(Layout.headerHeight)
            $0.width.equalTo(min(Layout.width, UIScreen.main.bounds.width * Layout.widthRatio)).priority(.high)
        }
        footer.snp.makeConstraints {
            $0.top.equalTo(header.snp.bottom)
            $0.leading.trailing.bottom.equalToSuperview()
            $0.height.equalTo(Layout.footerHeight)
        }
        header.addSubview(meetingIcon)
        header.addSubview(statusLabel)
        meetingIcon.contentMode = .scaleAspectFit
        meetingIcon.snp.makeConstraints {
            $0.leading.equalToSuperview().inset(Layout.padding)
            $0.centerY.equalTo(statusLabel)
            $0.size.equalTo(Layout.iconSize)
        }
        statusLabel.font = Layout.statusFont
        statusLabel.snp.makeConstraints {
            $0.top.equalToSuperview().offset(Layout.padding)
            $0.leading.equalTo(meetingIcon.snp.trailing).offset(Layout.titleGap)
            $0.trailing.lessThanOrEqualToSuperview().inset(Layout.padding)
            $0.height.equalTo(Layout.statusHeight)
        }
        titleLabel.font = Layout.titleFont
        titleLabel.lineBreakMode = .byTruncatingTail
        header.addSubview(titleLabel)
        titleLabel.snp.makeConstraints {
            $0.top.equalTo(statusLabel.snp.bottom).offset(Layout.titleGap)
            $0.leading.trailing.equalToSuperview().inset(Layout.padding)
            $0.height.equalTo(Layout.titleHeight)
        }
        avatarRow.axis = .horizontal
        avatarRow.spacing = Layout.avatarSpacing
        avatarRow.alignment = .center
        avatarScrollView.showsHorizontalScrollIndicator = false
        avatarScrollView.isDirectionalLockEnabled = true
        avatarScrollView.contentInsetAdjustmentBehavior = .never
        avatars.axis = .horizontal
        avatars.spacing = Layout.avatarSpacing
        avatars.alignment = .center
        avatarScrollView.addSubview(avatars)
        avatars.snp.makeConstraints {
            $0.edges.equalTo(avatarScrollView.contentLayoutGuide)
            $0.height.equalTo(avatarScrollView.frameLayoutGuide)
        }
        avatarRow.addArrangedSubview(avatarScrollView)
        avatarRow.addArrangedSubview(inviteButton)
        avatarScrollView.snp.makeConstraints {
            $0.height.equalToSuperview()
            $0.width.equalTo(avatars).priority(.medium)
        }
        header.addSubview(avatarRow)
        avatarRow.snp.makeConstraints {
            $0.leading.equalToSuperview().inset(Layout.padding)
            $0.trailing.lessThanOrEqualToSuperview().inset(Layout.padding)
            $0.top.equalTo(titleLabel.snp.bottom).offset(Layout.avatarGap)
            $0.height.equalTo(Layout.avatarSize)
        }
        inviteButton.isHidden = true
        inviteButton.hitAreaExpansion = Layout.titleGap
        inviteButton.setImage(UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(
            pointSize: TUIChatKitTheme.fonts.body4Regular.pointSize, weight: .regular
        )), for: .normal)
        inviteButton.accessibilityLabel = meetingText("Invite")
        inviteButton.layer.cornerRadius = CGFloat(TUIChatKitTheme.radius.tipsRadius)
        inviteButton.addAction(UIAction { [weak self] _ in
            guard let self, self.allowsActions, let meeting = self.meeting,
                  let presenter = self.presenter else {
                return
            }
            ChatMeetingCoordinator.shared.invite(meeting, from: presenter)
        }, for: .touchUpInside)
        inviteButton.snp.makeConstraints {
            $0.width.equalTo(Layout.avatarSize).priority(.high)
            $0.height.equalTo(Layout.avatarSize)
        }
        detailLabel.font = Layout.detailFont
        detailLabel.numberOfLines = 2
        footer.addSubview(detailLabel)
        footer.addSubview(joinButton)
        detailLabel.snp.makeConstraints {
            $0.leading.equalToSuperview().offset(Layout.padding)
            $0.centerY.equalToSuperview()
            $0.trailing.lessThanOrEqualTo(joinButton.snp.leading).offset(-Layout.avatarGap)
        }
        joinButton.titleLabel?.font = Layout.detailFont
        joinButton.contentEdgeInsets = UIEdgeInsets(
            top: 0, left: Layout.actionHorizontalInset, bottom: 0, right: Layout.actionHorizontalInset
        )
        joinButton.layer.cornerRadius = CGFloat(TUIChatKitTheme.radius.smallRadius)
        joinButton.hitAreaExpansion = 0
        let hitSize = CGFloat(Layout.spacing.cardSpacing + Layout.spacing.iconTextSpacing)
        joinButton.minimumHitSize = CGSize(width: hitSize, height: hitSize)
        joinButton.setContentHuggingPriority(.required, for: .horizontal)
        joinButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        joinButton.snp.makeConstraints {
            $0.trailing.equalToSuperview().inset(Layout.padding)
            $0.centerY.equalToSuperview()
            $0.height.equalTo(Layout.actionHeight)
        }
        joinButton.addAction(UIAction { [weak self] _ in self?.openMeeting() }, for: .touchUpInside)
        centeredStatus.axis = .horizontal
        centeredStatus.alignment = .center
        centeredStatus.spacing = Layout.avatarGap
        centeredStatus.addArrangedSubview(activity)
        activity.snp.makeConstraints { $0.width.height.equalTo(Layout.statusHeight) }
        centeredStatus.addArrangedSubview(centeredLabel)
        centeredLabel.font = Layout.detailFont
        centeredLabel.textAlignment = .center
        centeredLabel.numberOfLines = 2
        activity.hidesWhenStopped = true
        footer.addSubview(centeredStatus)
        centeredStatus.snp.makeConstraints {
            $0.center.equalToSuperview()
            $0.leading.greaterThanOrEqualToSuperview().inset(Layout.padding)
            $0.trailing.lessThanOrEqualToSuperview().inset(Layout.padding)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func bind(message: MessageInfo, context: MessageContentContext) {
        unbind()
        meeting = invitation(from: message, in: context)
        messageIsSending = message.isSentBySelf && message.status == .sending
        messageSendFailed = message.isSentBySelf && message.status == .sendFail
        allowsActions = !context.isMultiSelectMode
        isUserInteractionEnabled = allowsActions
        render()
        observeIfVisible()
    }

    private func invitation(from message: MessageInfo, in context: MessageContentContext) -> ChatMeetingMessage? {
        guard case .custom(let payload) = message.messagePayload,
              let meeting = ChatMeetingMessage.decode(payload.customData),
              meeting.businessID == ChatMeetingMessage.invitationID else { return nil }
        guard meeting.directPeerID != nil else { return meeting }
        guard message.conversationType == .c2c, let accountID = LoginStore.shared.state.value.loginUserInfo?.userID else { return nil }
        return meeting.directCard(for: accountID, senderID: message.from.userID, messagePeerID: message.to,
                                  conversationID: context.conversationID, isSentBySelf: message.isSentBySelf)
    }

    func unbind() {
        subscriptions.removeAll()
        clearAvatars()
        meeting = nil
        messageIsSending = false
        messageSendFailed = false
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            subscriptions.removeAll()
        } else {
            observeIfVisible()
        }
    }

    private func observeIfVisible() {
        guard window != nil, subscriptions.isEmpty, let meeting else {
            return
        }
        render()
        ChatMeetingCoordinator.shared.changes.receive(on: DispatchQueue.main)
            .filter { $0.isEmpty || $0 == meeting.meetingID }
            .sink { [weak self] identifier in
                guard let self else { return }
                self.render()
                if identifier.isEmpty { ChatMeetingCoordinator.shared.refresh(meeting, force: true) }
            }.store(in: &subscriptions)
        Timer.publish(every: 20, on: .main, in: .common).autoconnect()
            .sink { _ in
                guard UIApplication.shared.applicationState == .active else {
                    return
                }
                ChatMeetingCoordinator.shared.refresh(meeting)
            }.store(in: &subscriptions)
        NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
            .sink { _ in ChatMeetingCoordinator.shared.refresh(meeting, force: true) }.store(in: &subscriptions)
        ChatMeetingCoordinator.shared.refresh(meeting)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateTitle()
    }

    private func updateTitle() {
        guard let meeting else { return }
        let fullTitle = meeting.title
        let availableWidth = titleLabel.bounds.width
        guard availableWidth > 0, !meeting.creatorName.isEmpty,
              let nameRange = fullTitle.range(of: meeting.creatorName) else {
            if titleLabel.text != fullTitle { titleLabel.text = fullTitle }
            return
        }
        let prefix = String(fullTitle[..<nameRange.lowerBound])
        let suffix = String(fullTitle[nameRange.upperBound...])
        let font = titleLabel.font ?? Layout.titleFont
        func fits(_ text: String) -> Bool {
            ceil((text as NSString).size(withAttributes: [.font: font]).width) <= availableWidth
        }
        var displayTitle = fullTitle
        if !fits(fullTitle) {
            let characters = Array(meeting.creatorName)
            var lower = 0
            var upper = characters.count
            while lower < upper {
                let count = (lower + upper + 1) / 2
                let candidate = prefix + String(characters.prefix(count)) + "…" + suffix
                if fits(candidate) { lower = count } else { upper = count - 1 }
            }
            displayTitle = prefix + String(characters.prefix(lower)) + "…" + suffix
        }
        if titleLabel.text != displayTitle { titleLabel.text = displayTitle }
    }

    private func render() {
        let colors = TUIChatKitTheme.colors
        backgroundColor = .clear
        footer.backgroundColor = colors.bgColorOperate
        guard let meeting else {
            header.backgroundColor = colors.bgColorEntryCard
            titleLabel.text = meetingText("Invalid")
            titleLabel.textColor = Appearance.title
            statusLabel.text = meetingText("Meeting")
            statusLabel.textColor = Appearance.secondary
            meetingIcon.tintColor = Appearance.secondary
            centeredLabel.textColor = Appearance.endedForeground
            avatars.arrangedSubviews.forEach { $0.removeFromSuperview() }
            showCentered(meetingText("Invalid"), loading: false)
            return
        }
        let snapshot = ChatMeetingCoordinator.shared.snapshot(for: meeting)
        let finished = snapshot.status == .ended
        let running = snapshot.isRunning
        let starting = snapshot.status == .starting || (messageIsSending && !running)
        let loading = !finished && !messageSendFailed && (starting || snapshot.busy)
        let canOpen = snapshot.canOpenCard(invitationFailed: messageSendFailed)
        header.backgroundColor = running ? Appearance.accent.withAlphaComponent(0.1) : Appearance.activeHeader
        statusLabel.textColor = running ? Appearance.runningForeground
            : starting && !finished ? Appearance.accent : Appearance.secondary
        meetingIcon.tintColor = statusLabel.textColor
        statusLabel.text = meetingText("Meeting") + (running ? " · " + meetingText("Running") : "")
        titleLabel.textColor = Appearance.title
        updateTitle()
        detailLabel.textColor = Appearance.secondary
        centeredLabel.textColor = finished ? Appearance.endedForeground : Appearance.secondary
        activity.color = Appearance.endedForeground
        if finished {
            showCentered(meetingText("Ended"), loading: false)
        } else if loading {
            showCentered(meetingText(starting ? "Starting" : "Joining"), loading: true)
        } else {
            centeredStatus.isHidden = true
            activity.stopAnimating()
            joinButton.isHidden = false
            if messageSendFailed {
                detailLabel.text = meetingText("InvitationFailed")
            } else if !running {
                detailLabel.text = snapshot.status == .unavailable ? nil : meetingText("Checking")
            } else if let count = snapshot.participantCount, count > 0 {
                detailLabel.text = snapshot.joined && count == 1
                    ? meetingText("Waiting") : String(format: meetingText("CountFormat"), count)
            } else {
                detailLabel.text = meetingText(snapshot.joined ? "Waiting" : "CountUnavailable")
            }
            detailLabel.isHidden = detailLabel.text == nil
            joinButton.setTitle(
                meetingText(snapshot.joined ? "Joined" : messageSendFailed ? "Retry" : "Join"),
                for: .normal
            )
            joinButton.setTitleColor(snapshot.joined ? Appearance.secondary : colors.textColorButton, for: .normal)
            joinButton.setTitleColor(colors.textColorTertiary, for: .disabled)
            if snapshot.joined || !canOpen {
                joinButton.backgroundColor = Appearance.joinedBackground
            } else {
                joinButton.backgroundColor = messageSendFailed ? colors.buttonColorPrimaryDefault : Appearance.accent
            }
            joinButton.isEnabled = allowsActions && canOpen
        }
        renderAvatars(for: meeting, snapshot: snapshot, showsInvite: snapshot.joined && !finished)
        inviteButton.tintColor = Appearance.inviteForeground
        inviteButton.backgroundColor = Appearance.inviteBackground
        accessibilityLabel = [statusLabel.text, meeting.title,
                              centeredStatus.isHidden ? detailLabel.text : centeredLabel.text].compactMap { $0 }
            .joined(separator: ", ")
    }

    private func renderAvatars(for meeting: ChatMeetingMessage, snapshot: ChatMeetingSnapshot, showsInvite: Bool) {
        let people = snapshot.status != .ended && snapshot.participants.isEmpty
            ? [ChatMeetingPerson(id: meeting.creatorID, name: meeting.creatorName)] : snapshot.participants
        inviteButton.isHidden = !showsInvite
        let participantIDs = Set(people.map(\.id))
        let coordinator = ChatMeetingCoordinator.shared
        let calling = coordinator.callingPeople(for: meeting).filter { !participantIDs.contains($0.id) }
        let inactive = coordinator.inactivePeople(for: meeting).filter { !participantIDs.contains($0.id) }
        let callingIDs = Set(calling.map(\.id))
        let inactiveIDs = Set(inactive.map(\.id))
        let displayed = coordinator.displayPeople(people + calling + inactive, for: meeting)
        var statuses: [String: ChatRoomParticipantStatus] = [:]
        for person in displayed {
            if callingIDs.contains(person.id) { statuses[person.id] = .calling }
            else if inactiveIDs.contains(person.id) { statuses[person.id] = .disconnected }
        }
        guard renderedAvatars != displayed || renderedStatuses != statuses else { return }
        avatars.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for person in displayed {
            let avatar = ChatAvatarView(size: .s, isRound: false)
            let fallback = person.id == meeting.creatorID ? meeting.creatorName : ""
            avatar.configure(avatarURL: person.avatar, fallbackName: person.displayName(fallback: fallback))
            if let status = statuses[person.id] {
                let overlay = ChatMeetingParticipantStatusOverlay(
                    status: status, cornerRadius: CGFloat(TUIChatKitTheme.radius.tipsRadius)
                )
                avatar.addSubview(overlay)
                overlay.snp.makeConstraints { $0.edges.equalToSuperview() }
            }
            avatars.addArrangedSubview(avatar)
            avatar.snp.makeConstraints { $0.width.height.equalTo(Layout.avatarSize) }
        }
        renderedAvatars = displayed
        renderedStatuses = statuses
    }

    private func clearAvatars() {
        avatars.arrangedSubviews.forEach { $0.removeFromSuperview() }
        renderedAvatars = []
        renderedStatuses = [:]
        inviteButton.isHidden = true
        avatarScrollView.contentOffset = .zero
    }

    private func showCentered(_ text: String, loading: Bool) {
        detailLabel.isHidden = true
        joinButton.isHidden = true
        centeredStatus.isHidden = false
        centeredLabel.text = text
        if loading {
            activity.startAnimating()
        } else {
            activity.stopAnimating()
        }
    }

    func shouldIgnoreBlankAreaTap(on hitView: UIView) -> Bool {
        allowsActions && inviteButton.superview === avatarRow && !inviteButton.isHidden && inviteButton.isEnabled
            && (hitView === inviteButton || hitView.isDescendant(of: inviteButton))
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard allowsActions else {
            return false
        }
        var view = touch.view
        while let current = view, current !== self {
            if current is UIControl {
                return false
            }
            view = current.superview
        }
        return true
    }

    @objc private func openMeeting() {
        guard allowsActions, let meeting, let presenter else {
            return
        }
        let snapshot = ChatMeetingCoordinator.shared.snapshot(for: meeting)
        guard !snapshot.busy else {
            return
        }
        if snapshot.status == .ended {
            WindowToastManager.shared.error(meetingText("Ended"), duration: 1.5)
            return
        }
        guard snapshot.canOpenCard(invitationFailed: messageSendFailed) else { return }
        ChatMeetingCoordinator.shared.join(meeting, from: presenter)
    }

    private var presenter: UIViewController? {
        guard let window else { return nil }
        var responder: UIResponder? = next
        while let current = responder {
            if let controller = current as? UIViewController, controller.viewIfLoaded?.window === window {
                if let top = controller.navigationController?.topViewController {
                    var ancestor: UIViewController? = controller
                    while let owner = ancestor {
                        if owner === top { return top }
                        ancestor = owner.parent
                    }
                }
                return controller
            }
            responder = current.next
        }
        var result = window.rootViewController
        while let current = result {
            if let presented = current.presentedViewController {
                result = presented
            } else if let navigation = current as? UINavigationController {
                result = navigation.visibleViewController
            } else if let tabs = current as? UITabBarController {
                result = tabs.selectedViewController
            } else if let child = current.children.reversed().first(where: {
                guard let view = $0.viewIfLoaded else { return false }
                return view.window === window && !view.isHidden && view.alpha > 0.01
            }) {
                result = child
            } else {
                return current
            }
        }
        return nil
    }
}
