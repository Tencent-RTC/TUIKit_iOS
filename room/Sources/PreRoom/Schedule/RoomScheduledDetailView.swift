import AtomicXCore
import Combine
import SnapKit
import UIKit

final class RoomScheduledDetailView: UIView {

    weak var routerContext: RouterContext?

    private let roomID: String
    private let navigation = RoomScheduleNavigationBar()
    private let roomNameLabel = UILabel()
    private let hostAvatar = RoomAvatar()
    private let hostNameLabel = UILabel()
    private let startTimeLabel = UILabel()
    private let durationLabel = UILabel()
    private let timeZoneLabel = UILabel()
    private let membersControl = UIControl()
    private let memberAvatarStack = UIStackView()
    private let membersCountLabel = UILabel()
    private let roomIDLabel = UILabel()
    private let roomIDCopyButton = UIButton(type: .custom)
    private let passwordCopyButton = UIButton(type: .custom)
    private let passwordRow = UIStackView()
    private let passwordLabel = UILabel()
    private let copyInviteButton = UIButton(type: .custom)
    private let enterButton = UIButton(type: .custom)
    private var roomInfo: RoomInfo?
    private var attendees: [RoomUser] = []
    private var cancellableSet = Set<AnyCancellable>()
    private var popover: RoomPopover?
    private var requestGeneration = 0
    private var isLoadingRoomInfo = false
    private var isCancelling = false
    private var skipsFirstReload = false

    init(roomID: String, roomInfo: RoomInfo? = nil) {
        self.roomID = roomID
        self.roomInfo = roomInfo
        super.init(frame: .zero)
        setupViews()
        setupConstraints()
        setupStyles()
        setupBindings()
        if roomInfo != nil {
            skipsFirstReload = true
            updateRoomInfo()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        cancellableSet.removeAll()
        guard window != nil else {
            requestGeneration += 1
            isLoadingRoomInfo = false
            closeMenu()
            return
        }
        setupStoreBindings()
        if roomInfo == nil { loadRoomInfo() }
    }

    func reload() {
        guard !isCancelling else { return }
        if skipsFirstReload {
            skipsFirstReload = false
            return
        }
        loadRoomInfo()
    }

    func closeMenu() {
        popover?.close(animated: false)
        popover = nil
    }

    private func setupViews() {
        addSubview(navigation)
        let scrollView = UIScrollView()
        scrollView.showsVerticalScrollIndicator = false
        addSubview(scrollView)
        let contentStack = UIStackView()
        contentStack.axis = .vertical
        contentStack.spacing = 12
        scrollView.addSubview(contentStack)
        let infoCard = makeCard()
        infoCard.addArrangedSubview(makeValueRow(title: RoomKitResources.localizedString("roomkit.pre_room_meeting_name"), valueLabel: roomNameLabel))
        infoCard.addArrangedSubview(makeHostRow())
        infoCard.addArrangedSubview(makeValueRow(title: RoomKitResources.localizedString("roomkit.schedule_start_time"), valueLabel: startTimeLabel))
        infoCard.addArrangedSubview(makeValueRow(title: RoomKitResources.localizedString("roomkit.schedule_duration"), valueLabel: durationLabel))
        infoCard.addArrangedSubview(makeValueRow(title: RoomKitResources.localizedString("roomkit.schedule_timezone"), valueLabel: timeZoneLabel))
        infoCard.addArrangedSubview(makeMembersRow())
        let invitationCard = makeCard()
        configureCopyButton(roomIDCopyButton, action: #selector(copyRoomID))
        let roomIDRow = makeValueRow(title: RoomKitResources.localizedString("roomkit.invitation_room_id"), valueLabel: roomIDLabel, copyButton: roomIDCopyButton)
        invitationCard.addArrangedSubview(roomIDRow)
        configurePasswordRow()
        invitationCard.addArrangedSubview(passwordRow)
        contentStack.addArrangedSubview(infoCard)
        contentStack.addArrangedSubview(invitationCard)
        let footer = UIStackView(arrangedSubviews: [copyInviteButton, enterButton])
        footer.axis = .horizontal
        footer.distribution = .fillEqually
        footer.spacing = 12
        addSubview(footer)
        scrollView.snp.makeConstraints { $0.top.equalTo(navigation.snp.bottom); $0.leading.trailing.equalToSuperview(); $0.bottom.equalTo(footer.snp.top).offset(-8) }
        contentStack.snp.makeConstraints {
            $0.edges.equalToSuperview().inset(UIEdgeInsets(top: 12, left: 16, bottom: 16, right: 16))
            $0.width.equalTo(scrollView).offset(-32)
        }
        footer.snp.makeConstraints { $0.leading.trailing.equalToSuperview().inset(16); $0.bottom.equalTo(safeAreaLayoutGuide).offset(-20); $0.height.equalTo(48) }
    }

    private func setupConstraints() {}

    private func setupStyles() {
        backgroundColor = .roomKitBgCanvas
        hostAvatar.snp.makeConstraints { $0.size.equalTo(24) }
        memberAvatarStack.axis = .horizontal
        memberAvatarStack.spacing = -6
        copyInviteButton.setTitle(RoomKitResources.localizedString("roomkit.pre_room_copy_invite"), for: .normal)
        copyInviteButton.setTitleColor(.roomKitFgPrimary, for: .normal)
        copyInviteButton.backgroundColor = .roomKitBgSurface
        copyInviteButton.layer.cornerRadius = 12
        enterButton.setTitle(RoomKitResources.localizedString("roomkit.calendar_enter"), for: .normal)
        enterButton.setTitleColor(.roomKitFgOnAccent, for: .normal)
        enterButton.backgroundColor = .roomKitAccent
        enterButton.layer.cornerRadius = 12
        [copyInviteButton, enterButton].forEach { $0.titleLabel?.font = .systemFont(ofSize: 15) }
        copyInviteButton.addTarget(self, action: #selector(copyInvitation), for: .touchUpInside)
        enterButton.addTarget(self, action: #selector(enterRoom), for: .touchUpInside)
    }

    private func setupBindings() {
        navigation.title = RoomKitResources.localizedString("roomkit.schedule_share_title_detail")
        navigation.backButton.addTarget(self, action: #selector(back), for: .touchUpInside)
        navigation.moreButton.addTarget(self, action: #selector(showMoreMenu), for: .touchUpInside)
    }

    private func setupStoreBindings() {
        RoomStore.shared.roomEventPublisher.receive(on: RunLoop.main).sink { [weak self] event in
            guard let self, !self.isCancelling else { return }
            switch event {
            case .onScheduledRoomCancelled(let info, _), .onRemovedFromScheduledRoom(let info, _):
                guard info.roomID == self.roomID else { return }
                RoomToast.show(RoomKitResources.localizedString("roomkit.schedule_meeting_cancelled"))
                self.routerContext?.pop(animated: true)
            default:
                break
            }
        }.store(in: &cancellableSet)
    }

    private func makeCard() -> UIStackView {
        let card = UIStackView()
        card.axis = .vertical
        card.backgroundColor = .roomKitBgSurface
        card.layer.cornerRadius = 12
        card.layoutMargins = UIEdgeInsets(top: 4, left: 16, bottom: 4, right: 16)
        card.isLayoutMarginsRelativeArrangement = true
        return card
    }

    private func makeTitleLabel(_ title: String) -> UILabel {
        let label = UILabel()
        label.text = title
        label.font = .systemFont(ofSize: 15)
        label.textColor = .roomKitFgPrimary
        label.snp.makeConstraints { $0.width.equalTo(88) }
        return label
    }

    private func configureValueLabel(_ label: UILabel) {
        label.font = .systemFont(ofSize: 15)
        label.textColor = .roomKitFgSecondary
        label.textAlignment = .right
        label.lineBreakMode = .byTruncatingTail
    }

    private func makeValueRow(title: String, valueLabel: UILabel, copyButton: UIButton? = nil) -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 16
        configureValueLabel(valueLabel)
        row.addArrangedSubview(makeTitleLabel(title))
        row.addArrangedSubview(valueLabel)
        if let copyButton {
            row.addArrangedSubview(copyButton)
            row.setCustomSpacing(4, after: valueLabel)
        }
        row.snp.makeConstraints { $0.height.equalTo(56) }
        return row
    }

    private func configureCopyButton(_ button: UIButton, action: Selector) {
        button.setImage(RoomKitResources.image(named: "roomkit_icon_copy"), for: .normal)
        button.tintColor = .roomKitFgTertiary
        button.imageEdgeInsets = UIEdgeInsets(top: 4, left: 4, bottom: 4, right: 4)
        button.layer.cornerRadius = 6
        button.addTarget(self, action: action, for: .touchUpInside)
        button.snp.makeConstraints { $0.size.equalTo(24) }
    }

    private func makeHostRow() -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 16
        configureValueLabel(hostNameLabel)
        let hostStack = UIStackView(arrangedSubviews: [UIView(), hostAvatar, hostNameLabel])
        hostStack.axis = .horizontal
        hostStack.alignment = .center
        hostStack.spacing = 4
        row.addArrangedSubview(makeTitleLabel(RoomKitResources.localizedString("roomkit.calendar_owner")))
        row.addArrangedSubview(hostStack)
        row.snp.makeConstraints { $0.height.equalTo(56) }
        return row
    }

    private func makeMembersRow() -> UIControl {
        let titleLabel = makeTitleLabel(RoomKitResources.localizedString("roomkit.schedule_participants"))
        configureValueLabel(membersCountLabel)
        let valueStack = UIStackView(arrangedSubviews: [UIView(), memberAvatarStack, membersCountLabel])
        valueStack.axis = .horizontal
        valueStack.alignment = .center
        valueStack.spacing = 4
        let chevron = UIImageView(image: RoomKitResources.image(named: "roomkit_icon_chevron_right_tertiary"))
        [titleLabel, valueStack, chevron].forEach(membersControl.addSubview)
        titleLabel.snp.makeConstraints { $0.leading.centerY.equalToSuperview() }
        valueStack.snp.makeConstraints { $0.leading.equalTo(titleLabel.snp.trailing).offset(16); $0.centerY.equalToSuperview() }
        chevron.snp.makeConstraints { $0.leading.equalTo(valueStack.snp.trailing).offset(4); $0.trailing.centerY.equalToSuperview(); $0.size.equalTo(16) }
        membersControl.snp.makeConstraints { $0.height.equalTo(56) }
        membersControl.addTarget(self, action: #selector(openAttendees), for: .touchUpInside)
        return membersControl
    }

    private func configurePasswordRow() {
        passwordRow.axis = .horizontal
        passwordRow.alignment = .center
        passwordRow.spacing = 16
        configureValueLabel(passwordLabel)
        configureCopyButton(passwordCopyButton, action: #selector(copyPassword))
        passwordRow.addArrangedSubview(makeTitleLabel(RoomKitResources.localizedString("roomkit.schedule_password")))
        passwordRow.addArrangedSubview(passwordLabel)
        passwordRow.addArrangedSubview(passwordCopyButton)
        passwordRow.setCustomSpacing(4, after: passwordLabel)
        passwordRow.snp.makeConstraints { $0.height.equalTo(56) }
    }

    private func loadRoomInfo() {
        guard !roomID.isEmpty, !isLoadingRoomInfo else { return }
        isLoadingRoomInfo = true
        requestGeneration += 1
        let generation = requestGeneration
        RoomStore.shared.getRoomInfo(roomID: roomID) { [weak self] result in
            DispatchQueue.main.async {
                guard let self, generation == self.requestGeneration else { return }
                self.isLoadingRoomInfo = false
                guard self.window != nil else { return }
                switch result {
                case .success(let info):
                    self.roomInfo = info
                    self.attendees = info.scheduleAttendees
                    self.updateRoomInfo()
                    self.loadAttendees(generation)
                case .failure(let error): ErrorLocalized.showError(code: error.code, message: error.message)
                }
            }
        }
    }

    private func loadAttendees(_ generation: Int) {
        var allAttendees: [RoomUser] = []
        var cursors = Set<String>()
        func loadPage(_ cursor: String?) {
            RoomStore.shared.getScheduledAttendees(roomID: roomID, cursor: cursor) { [weak self] result in
                DispatchQueue.main.async {
                    guard let self, self.window != nil, generation == self.requestGeneration, !self.isCancelling else { return }
                    switch result {
                    case .success((let users, let nextCursor)):
                        allAttendees.append(contentsOf: users)
                        if !nextCursor.isEmpty && cursors.insert(nextCursor).inserted {
                            loadPage(nextCursor)
                        } else {
                            var seen = Set<String>()
                            self.attendees = allAttendees.filter { seen.insert($0.userID).inserted }
                            self.updateMembers()
                        }
                    case .failure(let error): ErrorLocalized.showError(code: error.code, message: error.message)
                    }
                }
            }
        }
        loadPage(nil)
    }

    private func updateRoomInfo() {
        guard let info = roomInfo else { return }
        let start = Date(timeIntervalSince1970: TimeInterval(info.scheduledStartTime))
        roomNameLabel.text = info.roomName
        hostAvatar.text = info.roomOwner.displayName
        hostAvatar.url = info.roomOwner.avatarURL
        hostNameLabel.text = info.roomOwner.displayName
        startTimeLabel.text = ScheduleFormatter.formatDateTime(start)
        durationLabel.text = ScheduleFormatter.formatDuration(ScheduleTime.durationMinutes(startSeconds: info.scheduledStartTime, endSeconds: info.scheduledEndTime))
        timeZoneLabel.text = ScheduleFormatter.formatTimeZone(ScheduleTime.currentTimeZoneValue(date: start))
        roomIDLabel.text = ScheduleFormatter.formatRoomID(roomID)
        let hasPassword = !(info.password ?? "").isEmpty
        passwordRow.isHidden = !hasPassword
        passwordRow.snp.updateConstraints { $0.height.equalTo(hasPassword ? 56 : 0) }
        passwordLabel.text = info.password
        navigation.moreButton.isHidden = !canManage(info)
        updateMembers()
    }

    private func updateMembers() {
        guard let info = roomInfo else { return }
        let allMembers = [info.roomOwner] + attendees.filter { $0.userID != info.roomOwner.userID }
        membersControl.isHidden = allMembers.count <= 1
        membersControl.snp.updateConstraints { $0.height.equalTo(allMembers.count <= 1 ? 0 : 56) }
        memberAvatarStack.arrangedSubviews.forEach {
            memberAvatarStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        for user in allMembers.prefix(3) {
            let avatar = RoomAvatar()
            avatar.text = user.displayName
            avatar.url = user.avatarURL
            avatar.snp.makeConstraints { $0.size.equalTo(24) }
            memberAvatarStack.addArrangedSubview(avatar)
        }
        membersCountLabel.text = RoomKitResources.localizedFormat(
            allMembers.count > 3 ? "roomkit.schedule_members_more" : "roomkit.schedule_members_count", String(allMembers.count))
    }

    private func canManage(_ info: RoomInfo) -> Bool {
        info.roomOwner.userID == LoginStore.shared.state.value.loginUserInfo?.userID && info.roomStatus == .scheduled
    }

    @objc private func showMoreMenu() {
        guard let info = roomInfo, canManage(info), !isCancelling else { return }
        closeMenu()
        let content = UIStackView()
        content.axis = .vertical
        content.spacing = 2
        content.layoutMargins = UIEdgeInsets(top: 6, left: 6, bottom: 6, right: 6)
        content.isLayoutMarginsRelativeArrangement = true
        content.addArrangedSubview(menuButton(title: RoomKitResources.localizedString("roomkit.pre_room_edit_meeting"), icon: "roomkit_icon_edit_meeting", isDanger: false, action: #selector(editRoom)))
        content.addArrangedSubview(menuButton(title: RoomKitResources.localizedString("roomkit.pre_room_cancel_meeting"), icon: "roomkit_icon_calendar_cancel", isDanger: true, action: #selector(cancelRoom)))
        let popup = RoomPopover(anchor: navigation.moreButton)
        popup.placement = .bottom
        popup.align = .end
        popup.minWidth = 136
        popup.gap = 4
        popup.contentInset = .zero
        popup.contentView.addSubview(content)
        content.snp.makeConstraints { $0.edges.equalToSuperview(); $0.width.greaterThanOrEqualTo(136) }
        popup.onClose = { [weak self, weak popup] in
            popup?.close()
            self?.popover = nil
        }
        popover = popup
        popup.show(in: self)
    }

    private func menuButton(title: String, icon: String, isDanger: Bool, action: Selector) -> UIButton {
        let tintColor = isDanger ? UIColor.roomKitDanger : .roomKitFgPrimary
        let button = RoomScheduleMenuButton(type: .custom)
        let iconView = UIImageView(image: RoomKitResources.image(named: icon))
        iconView.tintColor = tintColor
        iconView.snp.makeConstraints { $0.size.equalTo(20) }
        let titleLabel = UILabel()
        titleLabel.text = title
        titleLabel.font = .systemFont(ofSize: 15)
        titleLabel.textColor = tintColor
        button.addSubview(iconView)
        button.addSubview(titleLabel)
        iconView.snp.makeConstraints {
            $0.leading.equalToSuperview().offset(12)
            $0.centerY.equalToSuperview()
        }
        titleLabel.snp.makeConstraints {
            $0.leading.equalTo(iconView.snp.trailing).offset(10)
            $0.centerY.equalToSuperview()
            $0.trailing.lessThanOrEqualToSuperview().offset(-16)
        }
        button.addTarget(self, action: action, for: .touchUpInside)
        button.snp.makeConstraints { $0.height.equalTo(44) }
        return button
    }

    @objc private func editRoom() {
        closeMenu()
        routerContext?.push(RoomScheduleViewController(roomID: roomID), animated: true)
    }

    @objc private func cancelRoom() {
        guard !isCancelling else { return }
        closeMenu()
        isCancelling = true
        copyInviteButton.isEnabled = false
        enterButton.isEnabled = false
        navigation.moreButton.isEnabled = false
        RoomStore.shared.cancelScheduledRoom(roomID: roomID) { [weak self] result in
            DispatchQueue.main.async {
                guard let self, self.window != nil else { return }
                switch result {
                case .success:
                    RoomToast.show(RoomKitResources.localizedString("roomkit.schedule_meeting_cancelled"))
                    self.routerContext?.pop(animated: true)
                case .failure(let error):
                    self.isCancelling = false
                    self.copyInviteButton.isEnabled = true
                    self.enterButton.isEnabled = true
                    self.navigation.moreButton.isEnabled = true
                    ErrorLocalized.showError(code: error.code, message: error.message)
                }
            }
        }
    }

    @objc private func copyRoomID() { copyField(roomID, button: roomIDCopyButton) }
    @objc private func copyPassword() { copyField(roomInfo?.password ?? "", button: passwordCopyButton) }

    private func copyField(_ text: String, button: UIButton) {
        guard !text.isEmpty else { return }
        UIPasteboard.general.string = text
        flashCopied(button)
    }

    private func flashCopied(_ button: UIButton) {
        [roomIDCopyButton, passwordCopyButton].filter { $0 !== button }.forEach(resetCopyButton)
        resetCopyButton(button)
        button.setImage(RoomKitResources.image(named: "roomkit_icon_check_success"), for: .normal)
        button.backgroundColor = UIColor.roomKitSuccess.withAlphaComponent(0.12)
        perform(#selector(resetCopyButton(_:)), with: button, afterDelay: 1.8)
    }

    @objc private func resetCopyButton(_ button: UIButton) {
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(resetCopyButton(_:)), object: button)
        button.setImage(RoomKitResources.image(named: "roomkit_icon_copy"), for: .normal)
        button.backgroundColor = .clear
    }

    @objc private func copyInvitation() {
        guard let info = roomInfo else { return }
        UIPasteboard.general.string = ScheduleFormatter.invitationText(info)
        RoomToast.show(RoomKitResources.localizedString("roomkit.pre_room_invite_copied"))
    }

    @objc private func openAttendees() {
        routerContext?.push(RoomScheduleAttendeesViewController(roomID: roomID), animated: true)
    }

    @objc private func enterRoom() {
        let meeting = MeetingViewController(
            roomID: roomID,
            behavior: .join,
            config: RoomConnectConfig(autoEnableMicrophone: true, autoEnableCamera: false, autoEnableSpeaker: true))
        if let navigation = (routerContext as? UIViewController)?.navigationController {
            navigation.popViewController(animated: false)
            navigation.pushViewController(meeting, animated: true)
        } else {
            routerContext?.push(meeting, animated: true)
        }
    }

    @objc private func back() { routerContext?.pop(animated: true) }
}

private final class RoomScheduleMenuButton: UIButton {

    override var isHighlighted: Bool {
        didSet { backgroundColor = isHighlighted ? .roomKitBgHover : .clear }
    }

    private override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = 12
        clipsToBounds = true
    }

    convenience init(type: UIButton.ButtonType) {
        self.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
