import AtomicXCore
import Combine
import SnapKit
import UIKit

func chatSettingMemberDisplayName(_ member: GroupMember) -> String {
    if let nameCard = member.nameCard, !nameCard.isEmpty {
        return nameCard
    } else if let friendRemark = member.friendRemark, !friendRemark.isEmpty {
        return friendRemark
    } else if let nickname = member.nickname, !nickname.isEmpty {
        return nickname
    } else {
        return member.userID
    }
}

func chatSettingContactDisplayName(_ contact: ContactInfo) -> String {
    if let friendRemark = contact.friendRemark, !friendRemark.isEmpty {
        return friendRemark
    } else if let nickname = contact.nickname, !nickname.isEmpty {
        return nickname
    } else {
        return contact.userID
    }
}

final class GroupChatSettingViewControllerImpl: ChatSettingPageImplementation {
    private static let headerAvatarSize = ChatAvatarSize.l

    private static let headerSpacing: CGFloat = CGFloat(SpacingScheme.bubbleSpacing)
    private static let nameEditIconSize: CGFloat = 15
    private static let nameEditIconSpacing: CGFloat = CGFloat(SpacingScheme.bubbleSpacing)

    private static let headerHorizontalPadding: CGFloat = CGFloat(SpacingScheme.bubbleSpacing)

    private static let headerVerticalPadding: CGFloat = CGFloat(SpacingScheme.iconIconSpacing)


    private static let headerIDTopSpacing: CGFloat = CGFloat(SpacingScheme.iconTextSpacing)

    private static let memberGridColumns = 6

    private static let memberGridMaxCount = 12

    private static let memberGridItemWidth: CGFloat = 56

    private static let memberGridAvatarSize = ChatAvatarSize.l

    private static let memberGridRowSpacing: CGFloat = CGFloat(SpacingScheme.iconIconSpacing)

    private static let memberGridHorizontalPadding: CGFloat = CGFloat(SpacingScheme.bubbleSpacing)

    /// 网格底部留白，和 Android 的 GroupMemberPreviewSection（16dp）保持一致；
    /// 之前用 iconIconSpacing(12)，第二排的昵称会贴着分组底边。
    private static let memberGridBottomPadding: CGFloat = CGFloat(SpacingScheme.bubbleSpacing)

    private static let memberGridNameTopSpacing: CGFloat = 3

    private static let memberSymbolFontSize: CGFloat = 22

    private static let memberSymbolCornerRadius: CGFloat = CGFloat(RadiusScheme.tipsRadius)

    private static let presetAvatarCount: Int = 24

    private static let avatarPickerColumnCount: Int = 4

    private static let noticeMaxInputLength: Int = 300

    private static let toastDuration: TimeInterval = 2

    private let groupID: String

    private let groupStore: GroupStore

    private let memberStore: GroupMemberStore

    private let conversationStore: ConversationListStore

    private let onSendMessageClick: (() -> Void)?

    private let onGroupDelete: (() -> Void)?

    private let onGroupMemberClick: ((String) -> Void)?

    private let config: GroupChatSettingConfigProtocol

    private var groupName: String = ""

    private var avatar: String = ""

    private var notice: String = ""

    private var groupType: GroupType = .work

    private var memberCount: Int = 0

    private var currentUserRole: GroupMemberRole = .member

    private var selfNameCard: String?

    private var joinGroupApprovalType: GroupJoinOption = .forbid

    private var inviteToGroupApprovalType: GroupInviteOption = .forbid

    private var allMembers: [GroupMember] = []

    private var currentUserID: String = ""

    private var isNotDisturb: Bool = false

    private var isPinned: Bool = false

    private var chatBackgroundURI: String?

    private var cancellables = Set<AnyCancellable>()

    private let scrollView = UIScrollView()

    private let stackView = UIStackView()

    private let headerView = UIView()

    private let avatarButton = UIButton(type: .custom)

    private let headerAvatarView = ChatAvatarView(size: .l, isRound: false)

    private let nameLabel = UILabel()
    private let nameRow = UIStackView()
    private let nameEditImageView = UIImageView()

    private let groupIDLabel = UILabel()

    private let headerTextStack = UIStackView()

    private let memberSection = UIStackView()

    private lazy var memberHeaderRow = ChatSettingRowView(
        title: LocalizedChatString("GroupMember"),
        accessory: .arrow
    )

    private let gridContainer = UIView()

    private let gridRow1 = UIStackView()

    private let gridRow2 = UIStackView()

    private var gridRow2TopConstraint: Constraint?

    private let settingsSection = UIStackView()

    private lazy var noticeRow = ChatSettingRowView(title: LocalizedChatString("GroupNotice"), accessory: .none)

    private lazy var manageRow = ChatSettingRowView(title: LocalizedChatString("GroupProfileManage"), accessory: .arrow)

    private lazy var typeRow = ChatSettingRowView(title: LocalizedChatString("GroupProfileType"), accessory: .none)

    private lazy var joinRow = ChatSettingRowView(title: LocalizedChatString("GroupProfileJoinType"), accessory: .none)

    private lazy var inviteRow = ChatSettingRowView(title: LocalizedChatString("GroupProfileInviteType"), accessory: .none)

    private lazy var aliasRow = ChatSettingRowView(title: LocalizedChatString("GroupProfileAlias"), accessory: .none)

    private let switchSection = UIStackView()

    private lazy var doNotDisturbRow = ChatSettingToggleRowView(title: LocalizedChatString("ProfileMessageDoNotDisturb"))

    private lazy var pinRow = ChatSettingToggleRowView(title: LocalizedChatString("ProfileStickyonTop"))

    private lazy var backgroundRow = ChatSettingRowView(title: LocalizedChatString("ChatBackgroundSetting"), accessory: .arrow)

    private let actionSection = UIStackView()

    private let actionSpacer = makeChatSettingSectionSpacer()

    private var conversationID: String {
        return ChatUtil.getGroupConversationID(groupID)
    }

    private var headerDisplayName: String {
        return groupName.isEmpty ? groupID : groupName
    }

    private var showAddMemberButton: Bool {
        return canPerformAction(.addGroupMember) && inviteToGroupApprovalType != .forbid
    }

    private var showRemoveMemberButton: Bool {
        return canPerformAction(.removeGroupMember)
    }

    private var groupTypeDisplayName: String {
        switch groupType {
        case .work: return LocalizedChatString("CreatGroupType_Work")
        case .publicGroup: return LocalizedChatString("PublicGroup")
        case .meeting: return LocalizedChatString("MeetingGroup")
        case .community: return LocalizedChatString("Community")
        case .avChatRoom: return LocalizedChatString("LiveGroup")
        }
    }

    init(
        groupID: String,
        config: GroupChatSettingConfig = GroupChatSettingConfig(isShowHeader: nil),
        onSendMessageClick: (() -> Void)? = nil,
        onGroupDelete: (() -> Void)? = nil,
        onGroupMemberClick: ((String) -> Void)? = nil
    ) {
        self.groupID = groupID
        self.groupStore = GroupStore.shared
        self.memberStore = GroupMemberStore.create(groupID: groupID)
        self.conversationStore = ConversationListStore.create()
        self.config = config
        self.onSendMessageClick = onSendMessageClick
        self.onGroupDelete = onGroupDelete
        self.onGroupMemberClick = onGroupMemberClick
        super.init()
    }

    func viewDidLoad() {
        setNavTitle(LocalizedChatString("GroupChatInfoTitle"))
        constructViewHierarchy()
        applyCustomItems()
        activateConstraints()
        setupViewStyle()
        bindInteraction()
        subscribeStores()
        currentUserID = LoginStore.shared.state.value.loginUserInfo?.userID ?? ""
        chatBackgroundURI = ChatBackgroundStore.shared.imageURI(forConversationID: conversationID)
        fetchInitialInfo()
        ContactStore.shared.loadFriends(completion: nil)
        refreshUI()
    }

    // MARK: - Actions

    func openMemberDetail(userID: String) {
        if let onGroupMemberClick = onGroupMemberClick {
            onGroupMemberClick(userID)
        } else {
            UserProfileRouter.open(userID: userID, from: page)
        }
    }

    // MARK: - Helpers

    private func constructViewHierarchy() {
        view.addSubview(scrollView)
        scrollView.addSubview(stackView)

        headerView.addSubview(headerAvatarView)
        headerView.addSubview(avatarButton)
        nameRow.addArrangedSubview(nameLabel)
        nameRow.addArrangedSubview(nameEditImageView)
        headerTextStack.addArrangedSubview(nameRow)
        headerTextStack.addArrangedSubview(groupIDLabel)
        headerView.addSubview(headerTextStack)

        gridContainer.addSubview(gridRow1)
        gridContainer.addSubview(gridRow2)
        memberSection.addArrangedSubview(memberHeaderRow)
        memberSection.addArrangedSubview(gridContainer)

        let showsAnySettingsRow = config.isShowNotice || config.isShowManagement
            || config.isShowGroupType || config.isShowJoinMethod || config.isShowInviteMethod
        let sections: [(UIView, Bool)] = [
            (headerView, config.isShowHeader),
            (memberSection, config.isShowMemberPreview),
            (settingsSection, showsAnySettingsRow),
            (aliasRow, config.isShowAlias),
            (switchSection, config.isShowDoNotDisturb || config.isShowPin),
            (backgroundRow, config.isShowChatBackground),
        ]
        var isFirstVisible = true
        for (sectionView, isVisible) in sections where isVisible {
            if !isFirstVisible {
                stackView.addArrangedSubview(makeChatSettingSectionSpacer())
            }
            stackView.addArrangedSubview(sectionView)
            isFirstVisible = false
        }
        stackView.addArrangedSubview(actionSpacer)
        stackView.addArrangedSubview(actionSection)
    }

    private func activateConstraints() {
        scrollView.snp.makeConstraints { make in
            make.top.equalTo(contentTopItem)
            make.leading.trailing.bottom.equalToSuperview()
        }
        stackView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
            make.width.equalToSuperview()
        }
        headerAvatarView.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(Self.headerHorizontalPadding)
            make.centerY.equalToSuperview()
            make.width.height.equalTo(Self.headerAvatarSize.size)
        }
        avatarButton.snp.makeConstraints { make in
            make.edges.equalTo(headerAvatarView)
        }
        headerTextStack.snp.makeConstraints { make in
            make.leading.equalTo(headerAvatarView.snp.trailing).offset(Self.headerSpacing)
            make.trailing.lessThanOrEqualToSuperview().offset(-Self.headerHorizontalPadding)
            make.centerY.equalToSuperview()
            make.top.greaterThanOrEqualToSuperview().offset(Self.headerVerticalPadding)
            make.bottom.lessThanOrEqualToSuperview().offset(-Self.headerVerticalPadding)
        }
        nameRow.snp.makeConstraints { make in
            make.width.lessThanOrEqualToSuperview()
        }
        nameEditImageView.snp.makeConstraints { make in
            make.width.equalTo(Self.nameEditIconSize).priority(.high)
            make.height.equalTo(Self.nameEditIconSize)
        }
        gridRow1.snp.makeConstraints { make in
            make.top.equalToSuperview()
            make.leading.equalToSuperview().offset(Self.memberGridHorizontalPadding)
            make.trailing.equalToSuperview().offset(-Self.memberGridHorizontalPadding)
        }
        gridRow2.snp.makeConstraints { make in
            gridRow2TopConstraint = make.top.equalTo(gridRow1.snp.bottom)
                .offset(Self.memberGridRowSpacing).constraint
            make.leading.equalToSuperview().offset(Self.memberGridHorizontalPadding)
            make.trailing.equalToSuperview().offset(-Self.memberGridHorizontalPadding)
            make.bottom.equalToSuperview().offset(-Self.memberGridBottomPadding)
        }
    }

    private func setupViewStyle() {
        let colors = TUIChatKitTheme.colors
        view.backgroundColor = colors.bgColorDefault
        scrollView.backgroundColor = colors.bgColorDefault
        stackView.axis = .vertical
        stackView.spacing = 0
        headerView.backgroundColor = colors.listColorDefault
        headerTextStack.axis = .vertical
        headerTextStack.spacing = Self.headerIDTopSpacing
        headerTextStack.alignment = .leading
        nameRow.axis = .horizontal
        nameRow.alignment = .center
        nameRow.spacing = Self.nameEditIconSpacing
        nameRow.isUserInteractionEnabled = false
        nameLabel.font = FontScheme.headline3Semibold
        nameLabel.textColor = colors.textColorPrimary
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        nameEditImageView.image = AtomicXChatResources.image(named: "group_setting_edit_icon")?
            .withRenderingMode(.alwaysTemplate)
        nameEditImageView.contentMode = .scaleAspectFit
        nameEditImageView.tintColor = colors.textColorTertiary
        nameEditImageView.isHidden = true
        groupIDLabel.font = FontScheme.fontTip
        groupIDLabel.textColor = colors.textColorSecondary
        groupIDLabel.lineBreakMode = .byTruncatingTail
        groupIDLabel.isUserInteractionEnabled = true
        memberSection.axis = .vertical
        memberSection.spacing = 0
        memberSection.backgroundColor = colors.listColorDefault
        gridContainer.backgroundColor = colors.listColorDefault
        for row in [gridRow1, gridRow2] {
            row.axis = .horizontal
            row.distribution = .fillEqually
            row.alignment = .top
            row.spacing = 0
        }
        settingsSection.axis = .vertical
        settingsSection.spacing = 0
        settingsSection.backgroundColor = colors.listColorDefault
        switchSection.axis = .vertical
        switchSection.spacing = 0
        switchSection.backgroundColor = colors.listColorDefault
        actionSection.axis = .vertical
        actionSection.spacing = 0
        actionSection.backgroundColor = colors.listColorDefault
    }

    private func bindInteraction() {
        avatarButton.addTarget(self, action: #selector(handleAvatarTapped), for: .touchUpInside)
        nameRow.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleNameTapped)))
        groupIDLabel.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleGroupIDTapped)))
        memberHeaderRow.addTarget(self, action: #selector(handleMemberListTapped), for: .touchUpInside)
        noticeRow.addTarget(self, action: #selector(handleNoticeTapped), for: .touchUpInside)
        manageRow.addTarget(self, action: #selector(handleManageTapped), for: .touchUpInside)
        joinRow.addTarget(self, action: #selector(handleJoinTapped), for: .touchUpInside)
        inviteRow.addTarget(self, action: #selector(handleInviteTapped), for: .touchUpInside)
        aliasRow.addTarget(self, action: #selector(handleAliasTapped), for: .touchUpInside)
        backgroundRow.addTarget(self, action: #selector(handleBackgroundTapped), for: .touchUpInside)
        doNotDisturbRow.onToggle = { [weak self] value in
            guard let self = self else { return }
            let opt: ReceiveMessageOption = value ? .notNotify : .receive
            self.conversationStore.setReceiveMessageOpt(conversationID: self.conversationID, opt: opt, completion: nil)
        }
        pinRow.onToggle = { [weak self] value in
            guard let self = self else { return }
            self.conversationStore.pinConversation(conversationID: self.conversationID, pin: value, completion: nil)
        }
    }

    private func subscribeStores() {
        groupStore.state
            .subscribe(StatePublisherSelector(keyPath: \GroupState.joinedGroupList))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] joinedGroupList in
                guard let self = self else { return }
                if let groupInfo = joinedGroupList.first(where: { $0.groupID == self.groupID }) {
                    self.applyGroupInfo(groupInfo)
                }
            }
            .store(in: &cancellables)
        memberStore.state
            .subscribe(StatePublisherSelector(keyPath: \GroupMemberState.memberList))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] memberList in
                self?.applyMemberList(memberList)
            }
            .store(in: &cancellables)
        conversationStore.state
            .subscribe(StatePublisherSelector(keyPath: \ConversationListState.conversationList))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] conversationList in
                guard let self = self else { return }
                if let info = conversationList.first(where: { $0.conversationID == self.conversationID }) {
                    self.isNotDisturb = info.receiveOption != .receive
                    self.isPinned = info.isPinned
                    self.refreshUI()
                }
            }
            .store(in: &cancellables)
    }

    private func fetchInitialInfo() {
        groupStore.getGroupInfo(
            groupID: groupID,
            completion: GroupSettingGroupInfoHandler(
                onSuccess: { [weak self] groupInfo in
                    DispatchQueue.main.async {
                        self?.applyGroupInfo(groupInfo)
                    }
                },
                onFailure: { _, _ in }
            )
        )
        conversationStore.getConversationInfo(
            conversationID: conversationID,
            completion: GroupSettingConversationInfoHandler(
                onSuccess: { [weak self] info in
                    DispatchQueue.main.async {
                        guard let self = self else { return }
                        self.isNotDisturb = info.receiveOption != .receive
                        self.isPinned = info.isPinned
                        self.refreshUI()
                    }
                },
                onFailure: { _, _ in }
            )
        )
        memberStore.loadMembers(roleList: [.all], completion: nil)
        groupStore.loadJoinedGroups(completion: nil)
    }

    private func applyGroupInfo(_ groupInfo: GroupInfo) {
        groupName = groupInfo.groupName ?? ""
        avatar = groupInfo.avatarURL ?? ""
        notice = groupInfo.notification ?? ""
        groupType = groupInfo.groupType ?? .work
        memberCount = groupInfo.memberCount ?? 0
        currentUserRole = groupInfo.selfRole ?? currentUserRole
        joinGroupApprovalType = groupInfo.joinOption ?? .forbid
        inviteToGroupApprovalType = groupInfo.inviteOption ?? .forbid
        refreshUI()
    }

    private func applyMemberList(_ memberList: [GroupMember]) {
        allMembers = memberList
        memberCount = memberList.isEmpty ? memberCount : memberList.count
        if let selfMember = memberList.first(where: { $0.userID == currentUserID }) {
            selfNameCard = selfMember.nameCard
            currentUserRole = selfMember.role
        }
        refreshUI()
    }

    private func canPerformAction(_ permission: GroupPermission) -> Bool {
        return GroupPermissionManager.hasPermission(
            groupType: groupType,
            memberRole: currentUserRole,
            permission: permission
        )
    }

    private func refreshUI() {
        headerAvatarView.configure(avatarURL: avatar, fallbackName: headerDisplayName)
        nameLabel.text = headerDisplayName
        let canEditGroupName = canPerformAction(.setGroupName)
        nameEditImageView.isHidden = !canEditGroupName
        nameRow.isUserInteractionEnabled = canEditGroupName
        groupIDLabel.text = "\(LocalizedChatString("GroupID")): \(groupID)"
        memberHeaderRow.update(value: "\(memberCount)", accessory: .arrow)
        rebuildMemberGrid()
        rebuildSettingsSection()
        rebuildSwitchSection()
        rebuildActionSection()
        let aliasValue: String
        if let nameCard = selfNameCard, !nameCard.isEmpty {
            aliasValue = nameCard
        } else {
            aliasValue = LocalizedChatString("Unsetted")
        }
        aliasRow.update(
            value: aliasValue,
            accessory: canPerformAction(.setGroupRemark) ? .edit : .none
        )
        aliasRow.isEnabled = canPerformAction(.setGroupRemark)
        doNotDisturbRow.setOn(isNotDisturb)
        pinRow.setOn(isPinned)
        backgroundRow.update(
            value: chatBackgroundURI == nil
                ? LocalizedChatString("ChatBackgroundDefault")
                : LocalizedChatString("ChatBackgroundCustom"),
            accessory: .arrow
        )
    }

    private func rebuildMemberGrid() {
        gridRow1.arrangedSubviews.forEach { $0.removeFromSuperview() }
        gridRow2.arrangedSubviews.forEach { $0.removeFromSuperview() }

        let buttonCount = (showAddMemberButton ? 1 : 0) + (showRemoveMemberButton ? 1 : 0)
        let previewMembers = Array(allMembers.prefix(max(0, Self.memberGridMaxCount - buttonCount)))
        var items: [UIView] = previewMembers.map { makeMemberGridItem($0) }
        if showAddMemberButton {
            items.append(makeSymbolGridItem("+", action: #selector(handleAddMemberTapped)))
        }
        if showRemoveMemberButton {
            items.append(makeSymbolGridItem("−", action: #selector(handleRemoveMemberTapped)))
        }
        for (index, item) in items.enumerated() {
            let slot = UIView()
            slot.addSubview(item)
            item.snp.makeConstraints { make in
                make.top.centerX.equalToSuperview()
                make.bottom.lessThanOrEqualToSuperview()
                make.width.equalTo(Self.memberGridItemWidth)
            }
            if index < Self.memberGridColumns {
                gridRow1.addArrangedSubview(slot)
            } else {
                gridRow2.addArrangedSubview(slot)
            }
        }
        let firstRowCount = min(items.count, Self.memberGridColumns)
        for _ in 0 ..< (Self.memberGridColumns - firstRowCount) {
            gridRow1.addArrangedSubview(UIView())
        }
        let secondRowCount = max(0, items.count - Self.memberGridColumns)
        if secondRowCount > 0 {
            gridRow2.isHidden = false
            gridRow2TopConstraint?.update(offset: Self.memberGridRowSpacing)
            for _ in 0 ..< (Self.memberGridColumns - secondRowCount) {
                gridRow2.addArrangedSubview(UIView())
            }
        } else {
            gridRow2.isHidden = true
            gridRow2TopConstraint?.update(offset: 0)
        }
    }

    private func gridDisplayName(for member: GroupMember) -> String {
        if let nameCard = member.nameCard, !nameCard.isEmpty { return nameCard }
        if let nickname = member.nickname, !nickname.isEmpty { return nickname }
        return member.userID
    }

    private func makeMemberGridItem(_ member: GroupMember) -> UIView {
        let container = UIControl()
        let avatarView = ChatAvatarView(size: Self.memberGridAvatarSize, isRound: false)
        avatarView.configure(avatarURL: member.avatarURL, fallbackName: gridDisplayName(for: member))
        avatarView.isUserInteractionEnabled = false
        let nameLabel = UILabel()
        nameLabel.text = gridDisplayName(for: member)
        nameLabel.font = FontScheme.fontCaption
        nameLabel.textColor = TUIChatKitTheme.colors.textColorSecondary
        nameLabel.textAlignment = .center
        nameLabel.lineBreakMode = .byTruncatingTail
        container.addSubview(avatarView)
        container.addSubview(nameLabel)
        avatarView.snp.makeConstraints { make in
            make.top.centerX.equalToSuperview()
            make.width.height.equalTo(Self.memberGridAvatarSize.size)
        }
        nameLabel.snp.makeConstraints { make in
            make.top.equalTo(avatarView.snp.bottom).offset(Self.memberGridNameTopSpacing)
            make.leading.trailing.bottom.equalToSuperview()
        }
        container.tag = allMembers.firstIndex(where: { $0.userID == member.userID }) ?? 0
        container.addTarget(self, action: #selector(handleMemberItemTapped(_:)), for: .touchUpInside)
        return container
    }

    private func makeSymbolGridItem(_ symbol: String, action: Selector) -> UIView {
        let container = UIControl()
        let symbolBox = DashedBorderView()
        symbolBox.dashCornerRadius = Self.memberSymbolCornerRadius
        let symbolLabel = UILabel()
        symbolLabel.text = symbol
        symbolLabel.font = .systemFont(ofSize: Self.memberSymbolFontSize)
        symbolLabel.textColor = TUIChatKitTheme.colors.textColorTertiary
        symbolLabel.textAlignment = .center
        symbolLabel.isUserInteractionEnabled = false
        symbolBox.addSubview(symbolLabel)
        symbolLabel.snp.makeConstraints { $0.edges.equalToSuperview() }
        let placeholderLabel = UILabel()
        placeholderLabel.text = " "
        placeholderLabel.font = FontScheme.fontCaption
        container.addSubview(symbolBox)
        container.addSubview(placeholderLabel)
        symbolBox.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.top.equalToSuperview()
            make.width.height.equalTo(Self.memberGridAvatarSize.size)
        }
        placeholderLabel.snp.makeConstraints { make in
            make.top.equalTo(symbolBox.snp.bottom).offset(Self.memberGridNameTopSpacing)
            make.leading.trailing.bottom.equalToSuperview()
        }
        container.addTarget(self, action: action, for: .touchUpInside)
        return container
    }

    private func rebuildSettingsSection() {
        settingsSection.arrangedSubviews.forEach { $0.removeFromSuperview() }
        var rows: [UIView] = []
        if config.isShowNotice {
            let canEditNotice = canPerformAction(.setGroupNotice)
            let trimmedNotice = notice.trimmingCharacters(in: .whitespacesAndNewlines)
            noticeRow.update(
                value: trimmedNotice.isEmpty ? LocalizedChatString("GroupNoticeNull") : trimmedNotice,
                accessory: canEditNotice ? .edit : .none
            )
            noticeRow.isEnabled = canEditNotice
            rows.append(noticeRow)
        }
        if config.isShowManagement, canPerformAction(.setGroupManagement) {
            rows.append(manageRow)
        }
        if config.isShowGroupType {
            typeRow.update(value: groupTypeDisplayName, accessory: .none)
            typeRow.isEnabled = false
            rows.append(typeRow)
        }
        if config.isShowJoinMethod {
            let canEditJoin = canPerformAction(.setJoinGroupApprovalType)
            joinRow.update(value: joinGroupDisplayName(joinGroupApprovalType), accessory: canEditJoin ? .arrow : .none)
            joinRow.isEnabled = canEditJoin
            rows.append(joinRow)
        }
        if config.isShowInviteMethod {
            let canEditInvite = canPerformAction(.setInviteToGroupApprovalType)
            inviteRow.update(value: inviteOptionDisplayName(inviteToGroupApprovalType), accessory: canEditInvite ? .arrow : .none)
            inviteRow.isEnabled = canEditInvite
            rows.append(inviteRow)
        }
        for (index, row) in rows.enumerated() {
            if index > 0 {
                settingsSection.addArrangedSubview(makeChatSettingRowDivider())
            }
            settingsSection.addArrangedSubview(row)
        }
        settingsSection.isHidden = rows.isEmpty
    }

    private func rebuildSwitchSection() {
        switchSection.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let showDoNotDisturb = config.isShowDoNotDisturb && canPerformAction(.setDoNotDisturb)
        let showPin = config.isShowPin && canPerformAction(.pinGroup)
        if showDoNotDisturb {
            switchSection.addArrangedSubview(doNotDisturbRow)
        }
        if showDoNotDisturb && showPin {
            switchSection.addArrangedSubview(makeChatSettingRowDivider())
        }
        if showPin {
            switchSection.addArrangedSubview(pinRow)
        }
        switchSection.isHidden = !showDoNotDisturb && !showPin
    }

    private func rebuildActionSection() {
        actionSection.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let colors = TUIChatKitTheme.colors
        var rows: [UIView] = []
        if config.isShowTransferOwner, canPerformAction(.transferOwner) {
            rows.append(makeActionRow(
                titleKey: "GroupTransferOwner",
                textColor: colors.textColorLink,
                action: #selector(handleTransferTapped)
            ))
        }
        if config.isShowClearHistory, canPerformAction(.clearHistoryMessages) {
            rows.append(makeActionRow(
                titleKey: "ClearAllChatHistory",
                textColor: colors.textColorError,
                action: #selector(handleClearHistoryTapped)
            ))
        }
        if config.isShowDeleteAndQuit, canPerformAction(.deleteAndQuit) {
            rows.append(makeActionRow(
                titleKey: "GroupProfileDeleteAndExit",
                textColor: colors.textColorError,
                action: #selector(handleQuitTapped)
            ))
        }
        if config.isShowDismiss, canPerformAction(.dismissGroup) {
            rows.append(makeActionRow(
                titleKey: "GroupProfileDissolve",
                textColor: colors.textColorError,
                action: #selector(handleDismissTapped)
            ))
        }
        for (index, row) in rows.enumerated() {
            if index > 0 {
                actionSection.addArrangedSubview(makeChatSettingRowDivider())
            }
            actionSection.addArrangedSubview(row)
        }
        actionSection.isHidden = rows.isEmpty
        actionSpacer.isHidden = rows.isEmpty
    }

    private func applyCustomItems() {
        guard let customizer = config.itemCustomizer else { return }
        let editor = ChatSettingItemEditor<GroupChatSettingSection>()
        customizer(editor)
        var lastInsertedByAnchor: [ObjectIdentifier: UIView] = [:]
        for (section, row) in editor.customRows {
            guard let anchor = anchorView(for: section) else {
                stackView.addArrangedSubview(row)
                continue
            }
            let anchorID = ObjectIdentifier(anchor)
            let base = lastInsertedByAnchor[anchorID] ?? anchor
            if let index = stackView.arrangedSubviews.firstIndex(of: base) {
                stackView.insertArrangedSubview(row, at: index + 1)
            } else {
                stackView.addArrangedSubview(row)
            }
            lastInsertedByAnchor[anchorID] = row
        }
    }

    private func anchorView(for section: GroupChatSettingSection) -> UIView? {
        switch section {
        case .header: return config.isShowHeader ? headerView : nil
        case .memberPreview: return config.isShowMemberPreview ? memberSection : nil
        case .settings: return settingsSection.isHidden ? nil : settingsSection
        case .alias: return config.isShowAlias ? aliasRow : nil
        case .switches: return switchSection.isHidden ? nil : switchSection
        case .background: return config.isShowChatBackground ? backgroundRow : nil
        case .actions: return actionSection.isHidden ? nil : actionSection
        case .end: return nil
        }
    }

    private func makeActionRow(titleKey: String, textColor: UIColor, action: Selector) -> ChatSettingActionRowView {
        let row = ChatSettingActionRowView(title: LocalizedChatString(titleKey), textColor: textColor)
        row.addTarget(self, action: action, for: .touchUpInside)
        return row
    }

    private func inviteOptionDisplayName(_ option: GroupInviteOption) -> String {
        switch option {
        case .forbid: return LocalizedChatString("GroupProfileInviteDisable")
        case .auth: return LocalizedChatString("GroupProfileAdminApprove")
        case .any: return LocalizedChatString("GroupProfileAutoApproval")
        }
    }

    private func joinGroupDisplayName(_ option: GroupJoinOption) -> String {
        switch option {
        case .forbid: return LocalizedChatString("GroupProfileJoinDisable")
        case .auth: return LocalizedChatString("GroupProfileAdminApprove")
        case .any: return LocalizedChatString("GroupProfileAutoApproval")
        }
    }

    @objc private func handleAvatarTapped() {
        guard canPerformAction(.setGroupAvatar) else { return }
        let picker = AvatarPickerSheetController(
            title: LocalizedChatString("ChooseAvatar"),
            imageUrlList: (1 ... Self.presetAvatarCount).map {
                "https://im.sdk.qcloud.com/download/tuikit-resource/group-avatar/group_avatar_\($0).png"
            },
            columnCount: Self.avatarPickerColumnCount,
            onImageSelected: { [weak self] selectedImageUrl in
                self?.updateGroupProfile(name: nil, notice: nil, avatar: selectedImageUrl)
            }
        )
        present(picker, animated: true)
    }

    @objc private func handleNameTapped() {
        guard canPerformAction(.setGroupName) else { return }
        let dialog = TextInputDialogViewController(
            title: LocalizedChatString("GroupProfileEditGroupName"),
            initialText: groupName
        ) { [weak self] text in
            guard !text.isEmpty else { return }
            self?.updateGroupProfile(name: text, notice: nil, avatar: nil)
        }
        present(dialog, animated: true)
    }

    @objc private func handleGroupIDTapped() {
        UIPasteboard.general.string = groupID
        WindowToastManager.shared.show(LocalizedChatString("Copied"), type: .success, duration: Self.toastDuration)
    }

    @objc private func handleMemberListTapped() {
        guard canPerformAction(.getGroupMemberList) else { return }
        let memberListPage = GroupMemberListViewController(
            groupStore: groupStore,
            memberStore: memberStore,
            onGroupMemberClick: onGroupMemberClick
        )
        pushOrPresent(memberListPage)
    }

    @objc private func handleMemberItemTapped(_ sender: UIControl) {
        let member = allMembers[sender.tag]
        guard canPerformAction(.getGroupMemberInfo), member.userID != currentUserID else { return }
        openMemberDetail(userID: member.userID)
    }

    @objc private func handleAddMemberTapped() {
        let picker = GroupMemberPickerViewController(
            mode: .addMember(memberStore: memberStore)
        )
        pushOrPresent(picker)
    }

    @objc private func handleRemoveMemberTapped() {
        let picker = GroupMemberPickerViewController(
            mode: .removeMember(memberStore: memberStore, currentUserRole: currentUserRole)
        )
        pushOrPresent(picker)
    }

    @objc private func handleNoticeTapped() {
        guard canPerformAction(.setGroupNotice) else { return }
        let currentNotice = notice
        let dialog = TextInputDialogViewController(
            title: LocalizedChatString("GroupNotice"),
            initialText: currentNotice,
            maxLength: Self.noticeMaxInputLength,
            multiline: true
        ) { [weak self] text in
            if text != currentNotice {
                self?.updateGroupProfile(name: nil, notice: text, avatar: nil)
            }
        }
        present(dialog, animated: true)
    }

    @objc private func handleManageTapped() {
        let managementPage = GroupManagementViewController(groupID: groupID, groupStore: groupStore, memberStore: memberStore)
        pushOrPresent(managementPage)
    }

    @objc private func handleJoinTapped() {
        presentPermissionActionSheet(isJoinOption: true)
    }

    @objc private func handleInviteTapped() {
        presentPermissionActionSheet(isJoinOption: false)
    }

    @objc private func handleAliasTapped() {
        guard canPerformAction(.setGroupRemark) else { return }
        let dialog = TextInputDialogViewController(
            title: LocalizedChatString("GroupEditNameCard"),
            initialText: selfNameCard ?? ""
        ) { [weak self] text in
            self?.memberStore.setSelfNameCard(nameCard: text, completion: nil)
        }
        present(dialog, animated: true)
    }

    @objc private func handleBackgroundTapped() {
        let picker = ChatBackgroundPickerViewController(conversationID: conversationID) { [weak self] uri in
            guard let self = self else { return }
            ChatBackgroundStore.shared.setImageURI(uri, forConversationID: self.conversationID)
            self.chatBackgroundURI = uri
            self.refreshUI()
        }
        present(picker, animated: true)
    }

    @objc private func handleTransferTapped() {
        let picker = GroupMemberPickerViewController(
            mode: .transferOwner(groupID: groupID, groupStore: groupStore, memberStore: memberStore)
        )
        pushOrPresent(picker)
    }

    @objc private func handleClearHistoryTapped() {
        WindowAlertManager.shared.showAlert(
            message: LocalizedChatString("ClearGroupHistoryTips"),
            cancelText: LocalizedChatString("Cancel"),
            confirmText: LocalizedChatString("Clear"),
            isDestructive: true,
            onConfirm: { [weak self] in
                guard let self = self else { return }
                ConversationUnreadClearer.clearMessages(store: self.conversationStore, conversationID: self.conversationID)
            }
        )
    }

    @objc private func handleQuitTapped() {
        presentDangerConfirmSheet(
            message: LocalizedChatString("GroupProfileDeleteGroupTips"),
            actionTitle: LocalizedChatString("GroupProfileDeleteAndExit")
        ) { [weak self] in
            self?.quitGroup()
        }
    }

    @objc private func handleDismissTapped() {
        presentDangerConfirmSheet(
            message: LocalizedChatString("DismissGroupConfirmMessage"),
            actionTitle: LocalizedChatString("DismissGroup")
        ) { [weak self] in
            self?.dismissGroup()
        }
    }

    // 04-03: bottom action sheet with a description header and one red action above "Cancel".
    private func presentDangerConfirmSheet(message: String, actionTitle: String, onConfirm: @escaping () -> Void) {
        let panel = BottomOptionSheetPanel(
            options: [BottomOptionSheetPanel.Option(title: actionTitle, isDangerous: true)],
            headerMessage: message
        ) { _ in
            onConfirm()
        }
        panel.modalPresentationStyle = .overFullScreen
        present(panel, animated: false)
    }

    private func presentPermissionActionSheet(isJoinOption: Bool) {
        let forbidKey = isJoinOption ? "GroupProfileJoinDisable" : "GroupProfileInviteDisable"
        let choices: [(String, GroupJoinOption)] = [
            (LocalizedChatString(forbidKey), .forbid),
            (LocalizedChatString("GroupProfileAdminApprove"), .auth),
            (LocalizedChatString("GroupProfileAutoApproval"), .any)
        ]
        let panel = BottomOptionSheetPanel(
            options: choices.map { BottomOptionSheetPanel.Option(title: $0.0) }
        ) { [weak self] index in
            guard choices.indices.contains(index) else { return }
            self?.setGroupPermission(choices[index].1, isJoinOption: isJoinOption)
        }
        panel.modalPresentationStyle = .overFullScreen
        present(panel, animated: false)
    }

    private func setGroupPermission(_ option: GroupJoinOption, isJoinOption: Bool) {
        if isJoinOption {
            groupStore.setJoinOption(groupID: groupID, option: option, completion: nil)
        } else {
            let inviteOption = GroupInviteOption(rawValue: option.rawValue) ?? .forbid
            groupStore.setInviteOption(groupID: groupID, option: inviteOption, completion: nil)
        }
    }

    private func updateGroupProfile(name: String?, notice: String?, avatar: String?) {
        var groupInfo = GroupInfo(groupID: groupID)
        groupInfo.groupName = name
        groupInfo.notification = notice
        groupInfo.avatarURL = avatar
        groupStore.updateProfile(groupInfo: groupInfo, completion: nil)
    }

    private func quitGroup() {
        groupStore.quitGroup(groupID: groupID) { [weak self] result in
            DispatchQueue.main.async {
                self?.handleGroupRemovalResult(result)
            }
        }
    }

    private func dismissGroup() {
        groupStore.dismissGroup(groupID: groupID) { [weak self] result in
            DispatchQueue.main.async {
                self?.handleGroupRemovalResult(result)
            }
        }
    }

    private func handleGroupRemovalResult(_ result: Result<Void, ErrorInfo>) {
        switch result {
        case .success:
            exitAfterGroupGone()
        case .failure(let error):
            WindowToastManager.shared.show(error.message, type: .error, duration: Self.toastDuration)
        }
    }

    private func exitAfterGroupGone() {
        conversationStore.deleteConversation(conversationID: conversationID, completion: nil)
        if let onGroupDelete = onGroupDelete {
            onGroupDelete()
        } else if let navigationController = navigationController {
            navigationController.popViewController(animated: true)
        } else {
            dismiss(animated: true)
        }
    }
}

final class GroupSettingGroupInfoHandler: GetGroupInfoCompletionHandler {
    private let onSuccessBlock: (GroupInfo) -> Void

    private let onFailureBlock: (Int, String) -> Void

    init(onSuccess: @escaping (GroupInfo) -> Void, onFailure: @escaping (Int, String) -> Void) {
        self.onSuccessBlock = onSuccess
        self.onFailureBlock = onFailure
    }

    func onSuccess(groupInfo: GroupInfo) {
        onSuccessBlock(groupInfo)
    }

    func onFailure(code: Int, desc: String) {
        onFailureBlock(code, desc)
    }
}

final class GroupSettingConversationInfoHandler: GetConversationInfoCompletionHandler {
    private let onSuccessBlock: (ConversationInfo) -> Void

    private let onFailureBlock: (Int, String) -> Void

    init(onSuccess: @escaping (ConversationInfo) -> Void, onFailure: @escaping (Int, String) -> Void) {
        self.onSuccessBlock = onSuccess
        self.onFailureBlock = onFailure
    }

    func onSuccess(conversationInfo: ConversationInfo) {
        onSuccessBlock(conversationInfo)
    }

    func onFailure(code: Int, desc: String) {
        onFailureBlock(code, desc)
    }
}


internal final class DashedBorderView: UIView {
    internal var dashCornerRadius: CGFloat = 4 {
        didSet { setNeedsLayout() }
    }

    private let borderLayer = CAShapeLayer()

    internal override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        borderLayer.fillColor = UIColor.clear.cgColor
        borderLayer.lineWidth = 1.5
        borderLayer.lineDashPattern = [4, 3]
        layer.addSublayer(borderLayer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    internal override func layoutSubviews() {
        super.layoutSubviews()
        borderLayer.frame = bounds
        let inset = borderLayer.lineWidth / 2
        borderLayer.path = UIBezierPath(
            roundedRect: bounds.insetBy(dx: inset, dy: inset),
            cornerRadius: dashCornerRadius
        ).cgPath
        borderLayer.strokeColor = TUIChatKitTheme.colors.textColorTertiary
            .resolvedColor(with: traitCollection).cgColor
    }
}
