import Foundation
import AtomicXCore
import Kingfisher
import SnapKit
import UIKit

private let groupCreateTipsMessageDelay: TimeInterval = 0.5

final class ConfigGroupInfoViewController: UIViewController, SystemNavigationBarPage {
    private static let horizontalPadding: CGFloat = MetricsScheme.screenPaddingH

    private static let rowHeight: CGFloat = MetricsScheme.settingCellH

    private static let rowContentSpacing: CGFloat = CGFloat(SpacingScheme.iconIconSpacing)

    private static let listTopGap: CGFloat = MetricsScheme.groupGap

    private static let dividerHeight: CGFloat = MetricsScheme.hairline

    private static let arrowIconSize: CGFloat = 16

    private static let groupAvatarThumbSize: CGFloat = 36

    private static let groupAvatarThumbFontSize: CGFloat = 14

    private static let sectionHeaderHeight: CGFloat = 52

    private static let sectionHeaderBottomPadding: CGFloat = CGFloat(SpacingScheme.smallSpacing)

    private static let membersPadding: CGFloat = MetricsScheme.screenPaddingH

    private static let memberItemSpacing: CGFloat = 20

    private static let memberAvatarSize: CGFloat = 56

    private static let memberAvatarFontSize: CGFloat = 23

    private static let memberNameTopGap: CGFloat = 6

    private static let createButtonTopPadding: CGFloat = CGFloat(SpacingScheme.iconIconSpacing)

    private static let createButtonBottomPadding: CGFloat = 30

    private static let toastBottomOffset: CGFloat = 200

    private static let groupNamePreviewCount = 3

    private static let presetAvatarCount = 24

    private static let avatarPickerColumnCount = 4

    private static let createErrorToastDuration: TimeInterval = 3

    private static let validationErrorToastDuration: TimeInterval = 2

    private var avatarURLList: [String] {
        (1 ... Self.presetAvatarCount).map { "https://im.sdk.qcloud.com/download/tuikit-resource/group-avatar/group_avatar_\($0).png" }
    }

    private var members: [UserPickerItem]

    private let onComplete: (String?, String?, String?) -> Void

    private let onBack: () -> Void

    private var groupType: GroupTypeSelection = .work

    private var selectedAvatar: String?

    private let scrollView = UIScrollView()

    private let contentStack = UIStackView()

    private let groupNameField = UITextField()

    private let groupIDField = UITextField()

    private let groupTypeValueLabel = UILabel()

    private let groupAvatarThumbView = ChatAvatarView(
        cornerRadius: MetricsScheme.avatarRadius,
        fontSize: ConfigGroupInfoViewController.groupAvatarThumbFontSize
    )

    private let membersStack = UIStackView()

    private let createButton = UIButton(type: .custom)

    // MARK: - Init

    init(members: [UserPickerItem],
         onComplete: @escaping (String?, String?, String?) -> Void,
         onBack: @escaping () -> Void) {
        self.members = members
        self.onComplete = onComplete
        self.onBack = onBack
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        setupInitialData()
        // 默认群头像：从预设头像列表随机取一个
        if selectedAvatar == nil {
            selectedAvatar = avatarURLList.randomElement()
        }
        constructViewHierarchy()
        activateConstraints()
        setupNavigationBar()
        setupViewStyle()
        refreshGroupTypeDisplay()
        refreshGroupAvatar()
        refreshMembers()
        refreshCreateButtonState()
    }

    // MARK: - Create Group

    private func constructViewHierarchy() {
        view.addSubview(scrollView)
        view.addSubview(createButton)
        scrollView.addSubview(contentStack)

        contentStack.addArrangedSubview(makeSpacer(height: Self.listTopGap))
        contentStack.addArrangedSubview(makeEditableRow(title: LocalizedChatString("ConfigGroupNameLabel"),
                                                        field: groupNameField,
                                                        hint: ""))
        contentStack.addArrangedSubview(makeDivider())
        contentStack.addArrangedSubview(makeEditableRow(title: LocalizedChatString("ConfigGroupIDLabel"),
                                                        field: groupIDField,
                                                        hint: LocalizedChatString("ConfigGroupIDOptionalHint")))
        contentStack.addArrangedSubview(makeDivider())
        contentStack.addArrangedSubview(makeGroupAvatarRow())
        contentStack.addArrangedSubview(makeDivider())
        contentStack.addArrangedSubview(makeGroupTypeRow())
        contentStack.addArrangedSubview(makeSectionHeader(title: LocalizedChatString("CreateMemebers")))
        contentStack.addArrangedSubview(makeMembersSection())
    }

    private func activateConstraints() {
        createButton.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.bottom.equalTo(view.safeAreaLayoutGuide).offset(-Self.createButtonBottomPadding)
            make.width.equalTo(MetricsScheme.buttonW)
            make.height.equalTo(MetricsScheme.buttonH)
        }
        scrollView.snp.makeConstraints { make in
            make.top.equalTo(view.safeAreaLayoutGuide)
            make.leading.trailing.equalToSuperview()
            make.bottom.equalTo(createButton.snp.top).offset(-Self.createButtonTopPadding)
        }
        contentStack.snp.makeConstraints { make in
            make.edges.equalTo(scrollView.contentLayoutGuide)
            make.width.equalTo(scrollView.frameLayoutGuide)
        }
    }

    private func setupNavigationBar() {
        let colors = TUIChatKitTheme.colors
        title = LocalizedChatString("ChatsNewGroupText")
        applyGroupCreationNavigationAppearance()
        navigationItem.leftBarButtonItem = BackBarButtonFactory.makeBackBarButtonItem(
            target: self,
            action: #selector(handleCancel),
            tintColor: colors.textColorPrimary
        )
    }

    private func setupViewStyle() {
        let colors = TUIChatKitTheme.colors
        view.backgroundColor = colors.bgColorDefault
        contentStack.axis = .vertical
        contentStack.spacing = 0
        contentStack.alignment = .fill

        createButton.setTitle(LocalizedChatString("CreateFinish"), for: .normal)
        createButton.setTitleColor(colors.textColorButton, for: .normal)
        createButton.titleLabel?.font = FontScheme.fontNavTitle.withWeight(.semibold)
        createButton.layer.cornerRadius = MetricsScheme.buttonRadius
        createButton.layer.masksToBounds = true

        groupNameField.addTarget(self, action: #selector(handleGroupNameChanged), for: .editingChanged)
        createButton.addTarget(self, action: #selector(handleCreate), for: .touchUpInside)
        scrollView.keyboardDismissMode = .onDrag
        scrollView.alwaysBounceVertical = true
        let tapGesture = UITapGestureRecognizer(target: self, action: #selector(handleBackgroundTapped))
        tapGesture.cancelsTouchesInView = false
        scrollView.addGestureRecognizer(tapGesture)
    }

    @objc private func handleBackgroundTapped() {
        view.endEditing(true)
    }

    private func setupInitialData() {
        groupNameField.text = Self.makeDefaultGroupName(from: members)
    }

    private static func makeDefaultGroupName(from members: [UserPickerItem]) -> String {
        let names = members.map { $0.title.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let preview = names.prefix(Self.groupNamePreviewCount)
            .joined(separator: LocalizedChatString("ConfigGroupNameSeparator"))
        let remaining = names.count - Self.groupNamePreviewCount
        if remaining > 0 {
            return preview + String(format: LocalizedChatString("ConfigGroupNameSuffix"), remaining)
        }
        return preview
    }

    private func makeSpacer(height: CGFloat) -> UIView {
        let spacer = UIView()
        spacer.snp.makeConstraints { make in
            make.height.equalTo(height)
        }
        return spacer
    }

    private func makeRowTitleLabel(_ title: String) -> UILabel {
        let titleLabel = UILabel()
        titleLabel.text = title
        titleLabel.font = FontScheme.fontBody
        titleLabel.textColor = TUIChatKitTheme.colors.textColorPrimary
        titleLabel.setContentHuggingPriority(.required, for: .horizontal)
        titleLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        return titleLabel
    }

    private func makeArrowView() -> UIImageView {
        let arrowView = UIImageView()
        arrowView.image = AtomicXChatResources.image(named: "forward_entry_arrow")?
            .withRenderingMode(.alwaysTemplate).imageFlippedForRightToLeftLayoutDirection()
        arrowView.tintColor = TUIChatKitTheme.colors.textColorTertiary
        arrowView.contentMode = .scaleAspectFit
        return arrowView
    }

    private func makeEditableRow(title: String, field: UITextField, hint: String) -> UIView {
        let colors = TUIChatKitTheme.colors
        let row = UIView()
        row.backgroundColor = colors.listColorDefault

        let titleLabel = makeRowTitleLabel(title)

        field.font = FontScheme.fontSubBody
        field.textColor = colors.textColorPrimary
        field.textAlignment = LanguageHelper.isRTL ? .left : .right
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.returnKeyType = .done
        field.delegate = self
        field.attributedPlaceholder = hint.isEmpty ? nil : NSAttributedString(
            string: hint,
            attributes: [.foregroundColor: colors.textColorTertiary, .font: FontScheme.fontSubBody]
        )

        row.addSubview(titleLabel)
        row.addSubview(field)
        row.snp.makeConstraints { make in
            make.height.equalTo(Self.rowHeight)
        }
        titleLabel.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(Self.horizontalPadding)
            make.centerY.equalToSuperview()
        }
        field.snp.makeConstraints { make in
            make.leading.equalTo(titleLabel.snp.trailing).offset(Self.rowContentSpacing)
            make.trailing.equalToSuperview().offset(-Self.horizontalPadding)
            make.top.bottom.equalToSuperview()
        }
        return row
    }

    private func makeDivider() -> UIView {
        let colors = TUIChatKitTheme.colors
        let container = UIView()
        container.backgroundColor = colors.listColorDefault
        let line = UIView()
        line.backgroundColor = colors.strokeColorPrimary
        container.addSubview(line)
        container.snp.makeConstraints { make in
            make.height.equalTo(Self.dividerHeight)
        }
        line.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(Self.horizontalPadding)
            make.trailing.top.bottom.equalToSuperview()
        }
        return container
    }

    private func makeGroupAvatarRow() -> UIView {
        let row = UIControl()
        row.backgroundColor = TUIChatKitTheme.colors.listColorDefault
        row.addTarget(self, action: #selector(handleSelectGroupAvatar), for: .touchUpInside)

        let titleLabel = makeRowTitleLabel(LocalizedChatString("CreatGroupAvatar"))
        let arrowView = makeArrowView()
        groupAvatarThumbView.isUserInteractionEnabled = false

        row.addSubview(titleLabel)
        row.addSubview(groupAvatarThumbView)
        row.addSubview(arrowView)
        row.snp.makeConstraints { make in
            make.height.equalTo(Self.rowHeight)
        }
        titleLabel.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(Self.horizontalPadding)
            make.centerY.equalToSuperview()
        }
        arrowView.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-Self.horizontalPadding)
            make.centerY.equalToSuperview()
            make.width.height.equalTo(Self.arrowIconSize)
        }
        groupAvatarThumbView.snp.makeConstraints { make in
            make.trailing.equalTo(arrowView.snp.leading).offset(-Self.rowContentSpacing)
            make.centerY.equalToSuperview()
            make.width.height.equalTo(Self.groupAvatarThumbSize)
        }
        return row
    }

    private func makeGroupTypeRow() -> UIView {
        let colors = TUIChatKitTheme.colors
        let row = UIControl()
        row.backgroundColor = colors.listColorDefault
        row.addTarget(self, action: #selector(handleSelectGroupType), for: .touchUpInside)

        let titleLabel = makeRowTitleLabel(LocalizedChatString("CreatGroupType"))
        let arrowView = makeArrowView()

        groupTypeValueLabel.font = FontScheme.fontSubBody
        groupTypeValueLabel.textColor = colors.textColorSecondary
        groupTypeValueLabel.lineBreakMode = .byTruncatingTail
        groupTypeValueLabel.textAlignment = LanguageHelper.isRTL ? .left : .right

        row.addSubview(titleLabel)
        row.addSubview(groupTypeValueLabel)
        row.addSubview(arrowView)
        row.snp.makeConstraints { make in
            make.height.equalTo(Self.rowHeight)
        }
        titleLabel.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(Self.horizontalPadding)
            make.centerY.equalToSuperview()
        }
        arrowView.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-Self.horizontalPadding)
            make.centerY.equalToSuperview()
            make.width.height.equalTo(Self.arrowIconSize)
        }
        groupTypeValueLabel.snp.makeConstraints { make in
            make.leading.greaterThanOrEqualTo(titleLabel.snp.trailing).offset(Self.rowContentSpacing)
            make.trailing.equalTo(arrowView.snp.leading).offset(-Self.rowContentSpacing)
            make.centerY.equalToSuperview()
        }
        return row
    }

    private func makeSectionHeader(title: String) -> UIView {
        let container = UIView()
        let titleLabel = UILabel()
        titleLabel.text = title
        titleLabel.font = FontScheme.fontSummary
        titleLabel.textColor = TUIChatKitTheme.colors.textColorSecondary
        container.addSubview(titleLabel)
        container.snp.makeConstraints { make in
            make.height.equalTo(Self.sectionHeaderHeight)
        }
        titleLabel.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(Self.horizontalPadding)
            make.trailing.equalToSuperview().offset(-Self.horizontalPadding)
            make.bottom.equalToSuperview().offset(-Self.sectionHeaderBottomPadding)
        }
        return container
    }

    private func makeMembersSection() -> UIView {
        let container = UIView()
        container.backgroundColor = TUIChatKitTheme.colors.listColorDefault

        let membersScrollView = UIScrollView()
        membersScrollView.showsHorizontalScrollIndicator = false
        membersScrollView.alwaysBounceHorizontal = false

        membersStack.axis = .horizontal
        membersStack.spacing = Self.memberItemSpacing
        membersStack.alignment = .top

        container.addSubview(membersScrollView)
        membersScrollView.addSubview(membersStack)
        membersScrollView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        membersStack.snp.makeConstraints { make in
            make.edges.equalTo(membersScrollView.contentLayoutGuide).inset(UIEdgeInsets(
                top: Self.membersPadding, left: Self.membersPadding,
                bottom: Self.membersPadding, right: Self.membersPadding
            ))
            make.height.equalTo(membersScrollView.frameLayoutGuide).offset(-Self.membersPadding * 2)
        }
        return container
    }

    private func makeMemberItem(_ member: UserPickerItem) -> UIView {
        let item = UIView()
        let avatar = ChatAvatarView(cornerRadius: MetricsScheme.avatarRadius, fontSize: Self.memberAvatarFontSize)
        avatar.configure(avatarURL: member.avatarURL, fallbackName: member.title)
        let nameLabel = UILabel()
        nameLabel.text = member.title
        nameLabel.font = FontScheme.fontCaption
        nameLabel.textColor = TUIChatKitTheme.colors.textColorSecondary
        nameLabel.textAlignment = .center
        nameLabel.lineBreakMode = .byTruncatingTail

        item.addSubview(avatar)
        item.addSubview(nameLabel)
        item.snp.makeConstraints { make in
            make.width.equalTo(Self.memberAvatarSize)
        }
        avatar.snp.makeConstraints { make in
            make.top.leading.trailing.equalToSuperview()
            make.height.equalTo(Self.memberAvatarSize)
        }
        nameLabel.snp.makeConstraints { make in
            make.top.equalTo(avatar.snp.bottom).offset(Self.memberNameTopGap)
            make.leading.trailing.bottom.equalToSuperview()
        }
        return item
    }

    private func refreshGroupTypeDisplay() {
        groupTypeValueLabel.text = groupType.displayName
    }

    private var groupAvatarFallbackName: String {
        let currentGroupName = groupNameField.text ?? ""
        return currentGroupName.isEmpty ? LocalizedChatString("ConfigGroupNameLabel") : currentGroupName
    }

    private func refreshGroupAvatar() {
        groupAvatarThumbView.configure(avatarURL: selectedAvatar, fallbackName: groupAvatarFallbackName)
    }

    private func refreshMembers() {
        membersStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for member in members {
            membersStack.addArrangedSubview(makeMemberItem(member))
        }
    }

    private func refreshCreateButtonState() {
        let colors = TUIChatKitTheme.colors
        let nameEmpty = (groupNameField.text ?? "").isEmpty
        let enabled = !nameEmpty && !members.isEmpty
        createButton.isEnabled = enabled
        createButton.backgroundColor = enabled ? colors.buttonColorPrimaryDefault : colors.buttonColorPrimaryDisabled
    }

    @objc private func handleSelectGroupAvatar() {
        view.endEditing(true)
        let picker = AvatarPickerSheetController(
            title: LocalizedChatString("ChooseAvatar"),
            imageUrlList: avatarURLList,
            columnCount: Self.avatarPickerColumnCount,
            selectedImageUrl: selectedAvatar,
            onImageSelected: { [weak self] selectedImageUrl in
                self?.selectedAvatar = selectedImageUrl
                self?.refreshGroupAvatar()
            }
        )
        present(picker, animated: true)
    }

    @objc private func handleGroupNameChanged() {
        refreshCreateButtonState()
        if selectedAvatar == nil {
            refreshGroupAvatar()
        }
    }

    @objc private func handleSelectGroupType() {
        let selector = ChooseGroupTypeViewController(selected: groupType) { [weak self] type in
            self?.groupType = type
            self?.refreshGroupTypeDisplay()
        }
        navigationController?.pushViewController(selector, animated: true)
    }

    @objc private func handleCancel() {
        onBack()
    }

    @objc private func handleCreate() {
        let groupID = groupIDField.text ?? ""
        guard validateGroupID(groupID) else { return }

        var params = GroupCreateParams(groupName: groupNameField.text ?? "")
        params.groupType = groupType.coreType
        params.groupID = groupID.isEmpty ? nil : groupID
        params.avatarURL = selectedAvatar
        params.memberList = members.map { $0.userID }

        GroupStore.shared.createGroup(
            params: params,
            completion: CreateGroupHandler(
                onSuccess: { [weak self] createdGroupID in
                    DispatchQueue.main.async {
                        self?.handleCreateSuccess(createdGroupID)
                    }
                },
                onFailure: { [weak self] code, _ in
                    DispatchQueue.main.async {
                        guard let self = self else { return }
                        WindowToastManager.shared.show(Self.createGroupErrorText(code: code), type: .error, duration: Self.createErrorToastDuration, position: .bottom(Self.toastBottomOffset))
                    }
                }
            )
        )
    }

    private func validateGroupID(_ groupID: String) -> Bool {
        guard !groupID.isEmpty else { return true }
        let isCommunity = groupType == .community
        let hasCommunityPrefix = groupID.hasPrefix("@TGS#_")
        let hasGroupPrefix = groupID.hasPrefix("@TGS#")
        if isCommunity && !hasCommunityPrefix {
            WindowToastManager.shared.show(LocalizedChatString("TUICommunityCreateTipsMessageRuleError"), type: .error, duration: Self.validationErrorToastDuration, position: .bottom(Self.toastBottomOffset))
            return false
        }
        if !isCommunity && hasGroupPrefix {
            WindowToastManager.shared.show(LocalizedChatString("TUIGroupCreateTipsMessageRuleError"), type: .error, duration: Self.validationErrorToastDuration, position: .bottom(Self.toastBottomOffset))
            return false
        }
        return true
    }

    private static func createGroupErrorText(code: Int) -> String {
        switch code {
        case 10021, 10025:
            return LocalizedChatString("GroupCreateErrorGroupIDUsed")
        default:
            return LocalizedChatString("GroupCreateFailed")
        }
    }

    private func handleCreateSuccess(_ createdGroupID: String) {
        let groupName = groupNameField.text ?? ""
        let conversationId = createdGroupID.isEmpty ? nil : "group_\(createdGroupID)"
        onComplete(createdGroupID.isEmpty ? nil : createdGroupID, groupName.isEmpty ? nil : groupName, conversationId)
        dismiss(animated: true)
        let type = groupType.rawValue
        DispatchQueue.main.asyncAfter(deadline: .now() + groupCreateTipsMessageDelay) {
            Self.sendGroupCreateTipsMessage(groupID: createdGroupID, groupType: type)
        }
    }

    private static func sendGroupCreateTipsMessage(groupID: String, groupType: String) {
        guard !groupID.isEmpty else { return }
        let loginUserInfo = LoginStore.shared.state.value.loginUserInfo
        let showName = (loginUserInfo?.nickname?.isEmpty == false ? loginUserInfo?.nickname : nil) ?? loginUserInfo?.userID ?? ""
        let isCommunity = groupType == "Community"
        let content = isCommunity
            ? LocalizedChatString("TUICommunityCreateTipsMessage")
            : LocalizedChatString("TUIGroupCreateTipsMessage")
        let dic: [String: Any] = [
            "version": 1,
            "businessID": "group_create",
            "opUser": showName,
            "content": content,
            "cmd": isCommunity ? 1 : 0
        ]
        let customData = ChatUtil.dictionary2JsonData(dic)
            .flatMap { String(data: $0, encoding: .utf8) } ?? ""
        let payload = CustomSendMessagePayload(customData: customData)
        let messageInputState = MessageInputStore.create(conversationID: "group_\(groupID)")
        messageInputState.sendMessage(payload: .custom(payload), option: nil, completion: nil)
    }
}

extension ConfigGroupInfoViewController: UITextFieldDelegate {

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }
}

// MARK: - Group Type

private enum GroupTypeSelection: String, CaseIterable {
    case work = "Work"
    case publicGroup = "Public"
    case meeting = "Meeting"
    case community = "Community"

    var displayName: String {
        switch self {
        case .work: return LocalizedChatString("CreatGroupType_Work")
        case .publicGroup: return LocalizedChatString("CreatGroupType_Public")
        case .meeting: return LocalizedChatString("CreatGroupType_Meeting")
        case .community: return LocalizedChatString("CreatGroupType_Community")
        }
    }

    var typeDescription: String {
        switch self {
        case .work: return LocalizedChatString("CreatGroupType_Work_Desc")
        case .publicGroup: return LocalizedChatString("CreatGroupType_Public_Desc")
        case .meeting: return LocalizedChatString("CreatGroupType_Meeting_Desc")
        case .community: return LocalizedChatString("CreatGroupType_Community_Desc")
        }
    }

    var coreType: AtomicXCore.GroupType {
        switch self {
        case .work: return .work
        case .publicGroup: return .publicGroup
        case .meeting: return .meeting
        case .community: return .community
        }
    }
}

// MARK: - Choose Group Type

private final class ChooseGroupTypeViewController: UIViewController, SystemNavigationBarPage {
    private static let listTopGap: CGFloat = MetricsScheme.groupGap

    private static let rowPadding: CGFloat = MetricsScheme.screenPaddingH

    private static let rowContentSpacing: CGFloat = CGFloat(SpacingScheme.iconIconSpacing)

    private static let titleDescSpacing: CGFloat = 6

    private static let descLineHeight: CGFloat = 20

    private static let checkIconSize: CGFloat = 22

    private static let separatorHeight: CGFloat = MetricsScheme.hairline

    private var selected: GroupTypeSelection

    private let onSelect: (GroupTypeSelection) -> Void

    private let contentStack = UIStackView()

    init(selected: GroupTypeSelection, onSelect: @escaping (GroupTypeSelection) -> Void) {
        self.selected = selected
        self.onSelect = onSelect
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let colors = TUIChatKitTheme.colors
        view.backgroundColor = colors.bgColorDefault
        title = LocalizedChatString("ConfigSelectGroupTypeTitle")
        applyGroupCreationNavigationAppearance()
        navigationItem.leftBarButtonItem = BackBarButtonFactory.makeBackBarButtonItem(
            target: self,
            action: #selector(handleBack),
            tintColor: colors.textColorPrimary
        )

        let scrollView = UIScrollView()
        scrollView.alwaysBounceVertical = true
        view.addSubview(scrollView)
        scrollView.addSubview(contentStack)
        scrollView.snp.makeConstraints { make in
            make.top.equalTo(view.safeAreaLayoutGuide)
            make.leading.trailing.bottom.equalToSuperview()
        }
        contentStack.axis = .vertical
        contentStack.spacing = 0
        contentStack.backgroundColor = colors.listColorDefault
        contentStack.snp.makeConstraints { make in
            make.top.equalTo(scrollView.contentLayoutGuide).offset(Self.listTopGap)
            make.leading.trailing.equalTo(scrollView.frameLayoutGuide)
            make.bottom.equalTo(scrollView.contentLayoutGuide)
        }

        for (index, type) in GroupTypeSelection.allCases.enumerated() {
            contentStack.addArrangedSubview(makeOption(type, showsSeparator: index > 0))
        }
    }

    private func makeOption(_ type: GroupTypeSelection, showsSeparator: Bool) -> UIView {
        let colors = TUIChatKitTheme.colors
        let row = GroupTypeOptionControl(type: type) { [weak self] selectedType in
            self?.onSelect(selectedType)
            self?.navigationController?.popViewController(animated: true)
        }
        row.backgroundColor = colors.listColorDefault

        let titleLabel = UILabel()
        titleLabel.text = type.displayName
        titleLabel.font = FontScheme.fontBody
        titleLabel.textColor = colors.textColorPrimary
        titleLabel.numberOfLines = 0

        let descLabel = UILabel()
        descLabel.numberOfLines = 0
        let font = FontScheme.fontSummary
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.minimumLineHeight = Self.descLineHeight
        paragraphStyle.maximumLineHeight = Self.descLineHeight
        paragraphStyle.alignment = .natural
        descLabel.attributedText = NSAttributedString(
            string: type.typeDescription,
            attributes: [
                .font: font,
                .foregroundColor: colors.textColorSecondary,
                .paragraphStyle: paragraphStyle,
                .baselineOffset: (Self.descLineHeight - font.lineHeight) / 4
            ]
        )

        let checkView = UIImageView(image: AtomicXChatResources.image(named: "group_type_check")?.withRenderingMode(.alwaysTemplate))
        checkView.tintColor = colors.buttonColorPrimaryDefault
        checkView.contentMode = .scaleAspectFit
        checkView.isHidden = type != selected

        row.addSubview(titleLabel)
        row.addSubview(descLabel)
        row.addSubview(checkView)
        checkView.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-Self.rowPadding)
            make.centerY.equalToSuperview()
            make.width.height.equalTo(Self.checkIconSize)
        }
        titleLabel.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(Self.rowPadding)
            make.leading.equalToSuperview().offset(Self.rowPadding)
            make.trailing.equalTo(checkView.snp.leading).offset(-Self.rowContentSpacing)
        }
        descLabel.snp.makeConstraints { make in
            make.top.equalTo(titleLabel.snp.bottom).offset(Self.titleDescSpacing)
            make.leading.trailing.equalTo(titleLabel)
            make.bottom.equalToSuperview().offset(-Self.rowPadding)
        }

        if showsSeparator {
            let separator = UIView()
            separator.backgroundColor = colors.strokeColorSecondary
            separator.isUserInteractionEnabled = false
            row.addSubview(separator)
            separator.snp.makeConstraints { make in
                make.top.leading.trailing.equalToSuperview()
                make.height.equalTo(Self.separatorHeight)
            }
        }
        if type == selected {
            row.accessibilityTraits.insert(.selected)
        }
        return row
    }

    @objc private func handleBack() {
        navigationController?.popViewController(animated: true)
    }
}

private final class GroupTypeOptionControl: UIControl {
    private let type: GroupTypeSelection

    private let handler: (GroupTypeSelection) -> Void

    init(type: GroupTypeSelection, handler: @escaping (GroupTypeSelection) -> Void) {
        self.type = type
        self.handler = handler
        super.init(frame: .zero)
        addTarget(self, action: #selector(handleTap), for: .touchUpInside)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func handleTap() {
        handler(type)
    }
}

// MARK: - Navigation Appearance

private extension UIViewController {
    /// 01-09 / 01-10: navigation bar uses the page background (bgColorDefault) without a shadow line.
    func applyGroupCreationNavigationAppearance() {
        let colors = TUIChatKitTheme.colors
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = colors.bgColorDefault
        appearance.shadowColor = .clear
        appearance.titleTextAttributes = [
            .foregroundColor: colors.textColorPrimary,
            .font: FontScheme.fontNavTitle
        ]
        navigationItem.standardAppearance = appearance
        navigationItem.scrollEdgeAppearance = appearance
        navigationItem.compactAppearance = appearance
    }
}

// MARK: - Create Group Handler

private final class CreateGroupHandler: CreateGroupCompletionHandler {
    private let onSuccessBlock: (String) -> Void

    private let onFailureBlock: (Int, String) -> Void

    init(onSuccess: @escaping (String) -> Void, onFailure: @escaping (Int, String) -> Void) {
        self.onSuccessBlock = onSuccess
        self.onFailureBlock = onFailure
    }

    func onSuccess(groupID: String) {
        onSuccessBlock(groupID)
    }

    func onFailure(code: Int, desc: String) {
        onFailureBlock(code, desc)
    }
}