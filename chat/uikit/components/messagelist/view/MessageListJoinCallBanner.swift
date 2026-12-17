import Foundation
import UIKit
import SnapKit
import AtomicXCore
import ImSDK_Plus

private let joinCallGroupAttributeKey = "inner_attr_kit_info"

private let joinCallAvatarSize: CGFloat = 52
private let joinCallAvatarSpacing: CGFloat = 14
private let joinCallMaxVisibleAvatarCount = 4
private let joinCallCardCornerRadius: CGFloat = 12
private let joinCallExpandDuration: TimeInterval = 0.22

// MARK: - State（对齐 Android MessageListJoinCallBannerState）

struct JoinCallBannerUser {
    let id: String
    var displayName: String
    var avatarURL: String?
}

struct JoinCallBannerState {
    let callID: String
    let mediaType: String
    var users: [JoinCallBannerUser]
    let isCurrentUserJoined: Bool

    var shouldShowJoinButton: Bool { !isCurrentUserJoined }
}

// MARK: - Parser（对齐 Android MessageListJoinCallBannerStateParser）

enum JoinCallBannerStateParser {
    internal static func hasOngoingGroupCall(raw: String?) -> Bool {
        parse(raw: raw, currentUserID: nil) != nil
    }

    internal static func checkGroupCall(groupID: String, completion: @escaping (Bool?, String?) -> Void) {
        V2TIMManager.sharedInstance().getGroupAttributes(groupID, keys: [joinCallGroupAttributeKey], succ: { attributes in
            let raw = (attributes as? [String: String])?[joinCallGroupAttributeKey]
            let active = hasOngoingGroupCall(raw: raw)
            DispatchQueue.main.async { completion(active, nil) }
        }, fail: { _, description in
            DispatchQueue.main.async { completion(nil, description) }
        })
    }

    private static let keyBusinessType = "business_type"
    private static let keyCallID = "call_id"
    private static let keyCallMediaType = "call_media_type"
    private static let keyUserList = "user_list"
    private static let keyUserID = "userid"
    private static let keyUserIDAlt = "userID"
    private static let keyNickname = "nickname"
    private static let keyName = "name"
    private static let keyAvatarURL = "avatar_url"
    private static let keyFaceURL = "faceUrl"
    private static let valueBusinessType = "callkit"

    static func parse(raw: String?, currentUserID: String?) -> JoinCallBannerState? {
        guard let raw = raw, !raw.isEmpty,
              let data = raw.data(using: .utf8),
              let map = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        let businessType = map[keyBusinessType] as? String
        let callID = map[keyCallID] as? String
        let mediaType = map[keyCallMediaType] as? String
        let users = parseUsers(map[keyUserList])
        guard businessType == valueBusinessType,
              let callID = callID, !callID.isEmpty,
              let mediaType = mediaType, !mediaType.isEmpty,
              users.count > 1 else {
            return nil
        }

        let isCurrentUserJoined = currentUserID != nil && users.contains { $0.id == currentUserID }
        return JoinCallBannerState(
            callID: callID,
            mediaType: mediaType,
            users: users,
            isCurrentUserJoined: isCurrentUserJoined
        )
    }

    private static func parseUsers(_ value: Any?) -> [JoinCallBannerUser] {
        guard let list = value as? [Any] else { return [] }
        return list.compactMap { item in
            guard let userMap = item as? [String: Any] else { return nil }
            let userID = (userMap[keyUserID] as? String) ?? (userMap[keyUserIDAlt] as? String)
            guard let id = userID, !id.isEmpty else { return nil }
            let displayName = (userMap[keyNickname] as? String) ?? (userMap[keyName] as? String) ?? id
            let avatarURL = (userMap[keyAvatarURL] as? String) ?? (userMap[keyFaceURL] as? String)
            return JoinCallBannerUser(id: id, displayName: displayName, avatarURL: avatarURL)
        }
    }
}

// MARK: - Controller（对齐 Android MessageListJoinCallBannerController）

final class MessageListJoinCallBannerContainerView: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}

final class MessageListJoinCallBannerController: NSObject {
    private let container: UIView
    private let onCollapsedHeightChanged: ((CGFloat) -> Void)?
    private var containerHeightConstraint: Constraint?

    private var currentGroupID: String?
    private var currentCallID: String?
    private var bannerView: MessageListJoinCallBannerView?
    private var renderGeneration = 0
    private var lastReportedCollapsedHeight: CGFloat = 0

    init(container: UIView, onCollapsedHeightChanged: ((CGFloat) -> Void)? = nil) {
        self.container = container
        self.onCollapsedHeightChanged = onCollapsedHeightChanged
        super.init()
        container.isHidden = true
        container.clipsToBounds = false
        container.backgroundColor = .clear
        container.snp.makeConstraints { make in
            containerHeightConstraint = make.height.equalTo(0).constraint
        }
    }

    func bind(conversationID: String) {
        let groupID = Self.groupID(from: conversationID)
        if groupID == currentGroupID { return }
        release()
        guard let groupID = groupID else {
            hide()
            return
        }
        currentGroupID = groupID
        V2TIMManager.sharedInstance().addGroupListener(listener: self)
        let generation = renderGeneration
        V2TIMManager.sharedInstance().getGroupAttributes(groupID, keys: [joinCallGroupAttributeKey], succ: { [weak self] attributes in
            DispatchQueue.main.async {
                guard let self, groupID == self.currentGroupID, self.renderGeneration == generation else { return }
                self.render(attributes: attributes as? [String: String])
            }
        }, fail: { [weak self] _, _ in
            DispatchQueue.main.async {
                guard let self, groupID == self.currentGroupID, self.renderGeneration == generation else { return }
                self.hide()
            }
        })
    }

    func release() {
        renderGeneration += 1
        V2TIMManager.sharedInstance().removeGroupListener(listener: self)
        currentGroupID = nil
        hide()
    }

    // MARK: - Private

    private static func groupID(from conversationID: String) -> String? {
        let prefix = "group_"
        guard conversationID.hasPrefix(prefix) else { return nil }
        let groupID = String(conversationID.dropFirst(prefix.count))
        return groupID.isEmpty ? nil : groupID
    }

    private func render(attributes: [String: String]?) {
        renderGeneration += 1
        let currentUserID = LoginStore.shared.state.value.loginUserInfo?.userID
        let state = JoinCallBannerStateParser.parse(raw: attributes?[joinCallGroupAttributeKey], currentUserID: currentUserID)
        guard let state = state, !state.callID.isEmpty else {
            hide()
            return
        }
        currentCallID = state.callID
        let view = bannerView ?? MessageListJoinCallBannerView()
        if bannerView == nil {
            bannerView = view
            view.onCollapsedHeightChanged = { [weak self] height in
                guard let self, !self.container.isHidden else { return }
                self.reportCollapsedHeight(height)
            }
            container.addSubview(view)
            view.snp.makeConstraints { make in
                make.top.leading.trailing.equalToSuperview()
                make.bottom.equalToSuperview().priority(.high)
            }
        }
        view.bind(state: state)
        show()
        fetchUserProfiles(state: state, view: view)
    }

    private func show() {
        if container.isHidden {
            container.isHidden = false
            containerHeightConstraint?.deactivate()
            container.superview?.layoutIfNeeded()
        }
        reportCollapsedHeight(bannerView?.collapsedHeight ?? 0)
    }

    private func hide() {
        guard !container.isHidden || currentCallID != nil else { return }
        currentCallID = nil
        container.isHidden = true
        containerHeightConstraint?.activate()
        bannerView?.bind(state: nil)
        reportCollapsedHeight(0)
        container.superview?.layoutIfNeeded()
    }

    private func reportCollapsedHeight(_ height: CGFloat) {
        let normalized = height.isFinite ? max(0, height) : 0
        guard abs(normalized - lastReportedCollapsedHeight) > 0.5 || (normalized == 0 && lastReportedCollapsedHeight != 0) else {
            return
        }
        lastReportedCollapsedHeight = normalized
        onCollapsedHeightChanged?(normalized)
    }

    private func fetchUserProfiles(state: JoinCallBannerState, view: MessageListJoinCallBannerView) {
        let generation = renderGeneration
        let userIDs = state.users.map { $0.id }.filter { !$0.isEmpty }
        guard !userIDs.isEmpty else { return }
        V2TIMManager.sharedInstance().getUsersInfo(userIDs, succ: { [weak self] profiles in
            guard let self = self else { return }
            DispatchQueue.main.async {
                guard self.renderGeneration == generation,
                      self.currentCallID == state.callID,
                      !self.container.isHidden,
                      self.bannerView === view,
                      let profiles = profiles else { return }
                var profileByUserID: [String: V2TIMUserFullInfo] = [:]
                for profile in profiles {
                    if let userID = profile.userID {
                        profileByUserID[userID] = profile
                    }
                }
                guard !profileByUserID.isEmpty else { return }
                var enriched = state
                enriched.users = state.users.map { user in
                    guard let profile = profileByUserID[user.id] else { return user }
                    var updated = user
                    if let nickName = profile.nickName, !nickName.isEmpty {
                        updated.displayName = nickName
                    }
                    if let faceURL = profile.faceURL, !faceURL.isEmpty {
                        updated.avatarURL = faceURL
                    }
                    return updated
                }
                view.bind(state: enriched)
            }
        }, fail: nil)
    }
}

// MARK: - V2TIMGroupListener

extension MessageListJoinCallBannerController: V2TIMGroupListener {
    func onGroupAttributeChanged(_ groupID: String!, attributes: NSMutableDictionary!) {
        guard let groupID, !groupID.isEmpty,
              let updatedAttributes = attributes as? [String: String] else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, groupID == self.currentGroupID else { return }
            self.render(attributes: updatedAttributes)
        }
    }
}

// MARK: - View（对齐 Android MessageListJoinCallBannerView）

private final class MessageListJoinCallBannerView: UIView {
    private static let cardTopMargin: CGFloat = 6
    private static let cardBottomMargin: CGFloat = 8
    private static let defaultHeaderHeight: CGFloat = 46
    private static let avatarTopSpacing: CGFloat = 18
    private static let avatarBottomSpacing: CGFloat = 30
    private static let joinButtonHeight: CGFloat = 48
    private static let dividerHeight: CGFloat = 1.0 / UIScreen.main.scale

    var onCollapsedHeightChanged: ((CGFloat) -> Void)?

    var collapsedHeight: CGFloat {
        let headerHeight = headerRow.bounds.height > 0 ? headerRow.bounds.height : Self.defaultHeaderHeight
        return Self.cardTopMargin + headerHeight + Self.cardBottomMargin
    }

    private let card = UIView()
    private let cardContent = UIView()
    private let headerRow = UIView()
    private let callIconImageView = UIImageView()
    private let hintLabel = UILabel()
    private let chevronView = JoinCallChevronView()
    private let expandedContent = UIView()
    private let avatarScrollView = UIScrollView()
    private let avatarStackView = UIStackView()
    private let divider = UIView()
    private let joinButton = UIButton(type: .system)

    private var expandedHeightConstraint: Constraint?
    private var joinButtonHeightConstraint: Constraint?
    private var dividerHeightConstraint: Constraint?
    private var boundCallID: String?
    private var isExpanded = false
    private var showsJoinButton = true
    private var avatarUserIDs: [String] = []
    private var avatarViews: [String: ChatAvatarView] = [:]
    private var lastReportedCollapsedHeight: CGFloat = 0

    private var expandedHeight: CGFloat {
        Self.avatarTopSpacing + joinCallAvatarSize + Self.avatarBottomSpacing
            + (showsJoinButton ? Self.dividerHeight + Self.joinButtonHeight : 0)
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        constructViewHierarchy()
        activateConstraints()
        setupViewStyle()
        bindInteraction()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard headerRow.bounds.height > 0 else { return }
        let measured = collapsedHeight
        if abs(measured - lastReportedCollapsedHeight) > 0.5 {
            lastReportedCollapsedHeight = measured
            onCollapsedHeightChanged?(measured)
        }
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        return card.frame.contains(point)
    }

    private func constructViewHierarchy() {
        addSubview(card)
        card.addSubview(cardContent)
        cardContent.addSubview(headerRow)
        headerRow.addSubview(callIconImageView)
        headerRow.addSubview(hintLabel)
        headerRow.addSubview(chevronView)
        cardContent.addSubview(expandedContent)
        expandedContent.addSubview(avatarScrollView)
        avatarScrollView.addSubview(avatarStackView)
        expandedContent.addSubview(divider)
        expandedContent.addSubview(joinButton)
    }

    private func activateConstraints() {
        // 对齐 Android：卡片外边距 10/6/10/8
        card.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(Self.cardTopMargin)
            make.leading.equalToSuperview().offset(10)
            make.trailing.equalToSuperview().offset(-10)
            make.bottom.equalToSuperview().offset(-Self.cardBottomMargin)
        }
        cardContent.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        headerRow.snp.makeConstraints { make in
            make.top.leading.trailing.equalToSuperview()
        }
        callIconImageView.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(14)
            make.top.equalToSuperview().offset(12)
            make.bottom.equalToSuperview().offset(-12)
            make.width.height.equalTo(22)
        }
        hintLabel.snp.makeConstraints { make in
            make.leading.equalTo(callIconImageView.snp.trailing).offset(12)
            make.centerY.equalTo(callIconImageView)
        }
        chevronView.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-14)
            make.centerY.equalTo(callIconImageView)
            make.width.height.equalTo(20)
            make.leading.greaterThanOrEqualTo(hintLabel.snp.trailing).offset(12)
        }
        expandedContent.snp.makeConstraints { make in
            make.top.equalTo(headerRow.snp.bottom)
            make.leading.trailing.bottom.equalToSuperview()
            expandedHeightConstraint = make.height.equalTo(0).constraint
        }

        let avatarViewportWidth = joinCallAvatarSize * CGFloat(joinCallMaxVisibleAvatarCount)
            + joinCallAvatarSpacing * CGFloat(joinCallMaxVisibleAvatarCount - 1)
        avatarScrollView.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(Self.avatarTopSpacing)
            make.centerX.equalToSuperview()
            make.leading.greaterThanOrEqualToSuperview()
            make.trailing.lessThanOrEqualToSuperview()
            // 对齐 Android MaxWidthRecyclerView：宽度由内容撑开，上限为 4 个头像的视口宽
            make.width.equalTo(avatarStackView).priority(.high)
            make.width.lessThanOrEqualTo(avatarViewportWidth)
            make.height.equalTo(joinCallAvatarSize)
        }
        avatarStackView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
            make.height.equalTo(joinCallAvatarSize)
        }
        divider.snp.makeConstraints { make in
            make.top.equalTo(avatarScrollView.snp.bottom).offset(Self.avatarBottomSpacing)
            make.leading.trailing.equalToSuperview()
            dividerHeightConstraint = make.height.equalTo(Self.dividerHeight).constraint
        }
        joinButton.snp.makeConstraints { make in
            make.top.equalTo(divider.snp.bottom)
            make.leading.trailing.equalToSuperview()
            joinButtonHeightConstraint = make.height.equalTo(Self.joinButtonHeight).constraint
        }
    }

    private func setupViewStyle() {
        // 对齐 Android CardView：elevation 4dp 阴影 + 12 圆角
        // card 负责阴影（masksToBounds = false），cardContent 负责圆角裁剪内容
        card.backgroundColor = TUIChatKitTheme.colors.bgColorOperate
        card.layer.cornerRadius = joinCallCardCornerRadius
        card.layer.masksToBounds = false
        card.layer.shadowColor = UIColor.black.cgColor
        card.layer.shadowOpacity = 0.12
        card.layer.shadowRadius = 4
        card.layer.shadowOffset = CGSize(width: 0, height: 2)

        cardContent.layer.cornerRadius = joinCallCardCornerRadius
        cardContent.layer.masksToBounds = true

        callIconImageView.contentMode = .scaleAspectFit
        callIconImageView.tintColor = TUIChatKitTheme.colors.buttonColorPrimaryDefault

        hintLabel.font = .systemFont(ofSize: 15)
        hintLabel.textColor = TUIChatKitTheme.colors.textColorPrimary

        chevronView.strokeColor = TUIChatKitTheme.colors.textColorSecondary

        expandedContent.clipsToBounds = true

        avatarScrollView.showsHorizontalScrollIndicator = false
        avatarScrollView.alwaysBounceHorizontal = false
        avatarStackView.axis = .horizontal
        avatarStackView.spacing = joinCallAvatarSpacing
        avatarStackView.alignment = .center

        divider.backgroundColor = TUIChatKitTheme.colors.strokeColorSecondary

        joinButton.setTitleColor(TUIChatKitTheme.colors.textColorPrimary, for: .normal)
        joinButton.titleLabel?.font = .systemFont(ofSize: 16)
    }

    private func bindInteraction() {
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleHeaderTap))
        headerRow.addGestureRecognizer(tap)
        joinButton.addTarget(self, action: #selector(handleJoinTap), for: .touchUpInside)
    }

    // MARK: - Bind

    func bind(state: JoinCallBannerState?) {
        guard let state = state else {
            boundCallID = nil
            setExpanded(false, animated: false)
            updateAvatars(users: [])
            currentJoinCallID = nil
            return
        }
        let isNewCall = state.callID != boundCallID
        if isNewCall {
            boundCallID = state.callID
            setExpanded(false, animated: false)
        }

        callIconImageView.image = callIcon(for: state.mediaType)
        hintLabel.text = String(format: LocalizedChatString("MessageListJoinGroupCallUsers"), state.users.count)
        updateAvatars(users: state.users)

        joinButton.setTitle(LocalizedChatString("MessageListJoinGroupCall"), for: .normal)
        showsJoinButton = state.shouldShowJoinButton
        joinButton.isHidden = !showsJoinButton
        divider.isHidden = !showsJoinButton
        joinButtonHeightConstraint?.update(offset: showsJoinButton ? Self.joinButtonHeight : 0)
        dividerHeightConstraint?.update(offset: showsJoinButton ? Self.dividerHeight : 0)
        expandedHeightConstraint?.update(offset: isExpanded ? expandedHeight : 0)
        currentJoinCallID = state.callID
    }

    private var currentJoinCallID: String?

    private func callIcon(for mediaType: String) -> UIImage? {
        let lowercased = mediaType.lowercased()
        let iconName = (lowercased.contains("audio") || lowercased.contains("voice"))
            ? "message_call_audio"
            : "message_call_video"
        return AtomicXChatResources.image(named: iconName)?.withRenderingMode(.alwaysTemplate)
    }

    private func updateAvatars(users: [JoinCallBannerUser]) {
        let userIDs = users.map { $0.id }
        if avatarUserIDs != userIDs {
            avatarStackView.arrangedSubviews.forEach { $0.removeFromSuperview() }
            let previousViews = avatarViews
            avatarViews = [:]
            for user in users {
                let avatar: ChatAvatarView
                if let existing = previousViews[user.id] {
                    avatar = existing
                } else {
                    avatar = ChatAvatarView(cornerRadius: MetricsScheme.avatarRadius, fontSize: 20)
                    avatar.snp.makeConstraints { $0.width.height.equalTo(joinCallAvatarSize) }
                }
                avatarViews[user.id] = avatar
                avatarStackView.addArrangedSubview(avatar)
            }
            avatarUserIDs = userIDs
        }
        for user in users {
            avatarViews[user.id]?.configure(avatarURL: user.avatarURL, fallbackName: user.displayName)
        }
    }

    // MARK: - Actions

    @objc private func handleHeaderTap() {
        setExpanded(!isExpanded, animated: true)
    }

    @objc private func handleJoinTap() {
        guard let callID = currentJoinCallID, !callID.isEmpty else { return }
        window?.endEditing(true)
        ChatCallEventPublisher.publishStartJoin(callID: callID)
    }

    // MARK: - Expand / Collapse

    private func setExpanded(_ expanded: Bool, animated: Bool) {
        guard isExpanded != expanded || !animated else { return }
        let layoutHost = superview?.superview ?? superview ?? self
        layoutHost.layoutIfNeeded()
        isExpanded = expanded
        expandedHeightConstraint?.update(offset: expanded ? expandedHeight : 0)
        let applyState = {
            self.expandedContent.alpha = expanded ? 1 : 0
            self.chevronView.setExpanded(expanded, animated: false)
            layoutHost.layoutIfNeeded()
        }
        guard animated, window != nil else {
            UIView.performWithoutAnimation(applyState)
            return
        }
        UIView.animate(withDuration: joinCallExpandDuration, delay: 0,
                       options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction], animations: applyState)
    }
}

// MARK: - Chevron（对齐 Android ChevronView）

private final class JoinCallChevronView: UIView {
    var strokeColor: UIColor = .gray {
        didSet { shapeLayer.strokeColor = strokeColor.cgColor }
    }

    private let shapeLayer = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        shapeLayer.fillColor = UIColor.clear.cgColor
        shapeLayer.lineWidth = 2
        shapeLayer.lineCap = .round
        shapeLayer.lineJoin = .round
        layer.addSublayer(shapeLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        let height = bounds.height
        let path = UIBezierPath()
        path.move(to: CGPoint(x: width * 0.25, y: height * 0.38))
        path.addLine(to: CGPoint(x: width * 0.5, y: height * 0.62))
        path.addLine(to: CGPoint(x: width * 0.75, y: height * 0.38))
        shapeLayer.path = path.cgPath
        shapeLayer.frame = bounds
    }

    func setExpanded(_ expanded: Bool, animated: Bool) {
        let rotation: CGFloat = expanded ? .pi : 0
        if animated {
            UIView.animate(withDuration: 0.18, delay: 0, options: .curveEaseOut) {
                self.transform = CGAffineTransform(rotationAngle: rotation)
            }
        } else {
            transform = CGAffineTransform(rotationAngle: rotation)
        }
    }
}

internal final class GroupCallStatusObserver: NSObject, V2TIMGroupListener {
    private let groupID: String
    private let onChanged: (Bool) -> Void
    private var isInvalidated = false

    init(groupID: String, onChanged: @escaping (Bool) -> Void) {
        self.groupID = groupID
        self.onChanged = onChanged
        super.init()
        guard !groupID.isEmpty else { return }
        V2TIMManager.sharedInstance().addGroupListener(listener: self)
        refresh()
    }

    func invalidate() {
        guard !isInvalidated else { return }
        isInvalidated = true
        if !groupID.isEmpty {
            V2TIMManager.sharedInstance().removeGroupListener(listener: self)
        }
    }

    func refresh() {
        guard !isInvalidated, !groupID.isEmpty else { return }
        let targetGroupID = groupID
        JoinCallBannerStateParser.checkGroupCall(groupID: targetGroupID) { [weak self] active, _ in
            guard let self, !self.isInvalidated, self.groupID == targetGroupID, let active else { return }
            self.onChanged(active)
        }
    }

    func onGroupAttributeChanged(_ groupID: String!, attributes: NSMutableDictionary!) {
        guard !isInvalidated, let groupID, groupID == self.groupID else { return }
        let raw = (attributes as? [String: String])?[joinCallGroupAttributeKey]
        let active = JoinCallBannerStateParser.hasOngoingGroupCall(raw: raw)
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.isInvalidated else { return }
            self.onChanged(active)
        }
    }
}
