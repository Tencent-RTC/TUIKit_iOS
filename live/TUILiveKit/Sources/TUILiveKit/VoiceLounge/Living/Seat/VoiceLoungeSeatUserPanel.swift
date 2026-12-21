import AtomicXCore
import Combine
import Kingfisher
import SnapKit
import UIKit

final class VoiceLoungeSeatUserPanel: BottomSheetView {
    var onConfirm:
        ((_ title: String, _ message: String, _ confirmTitle: String, _ action: @escaping () -> Void) -> () -> Void)?

    private let store: VoiceLoungeSeatStore
    private var liveID: String { store.liveID }
    private var coGuest: VoiceLoungeCoGuestStore { store.coGuest }

    private let profileCard = UIView()
    private let avatarView = UIImageView()
    private let nameLabel = LiveText.voiceLounge(.action, tone: .primary)
    private let badgeStack = UIStackView()
    private let adminBadge = BadgeLabel()
    private let mutedBadge = BadgeLabel()
    private let subtitleLabel = LiveText.voiceLounge(.caption, tone: .tertiary)

    private let cardStack = UIStackView()
    private let togglesCard = UIView()
    private let muteRow = ToggleRow(icon: .micOnIcon, title: .muteMic)
    private let rowDivider = UIView()
    private let adminRow = ToggleRow(icon: .adminIcon, title: .adminSet)
    private let featuredHostDivider = UIView()
    private let featuredHostRow = ToggleRow(icon: .featuredHostIcon, title: .featuredHostSet)
    private let leaveCard = UIView()
    private let leaveRow = ActionRow(icon: .kickIcon, tint: PanelStyle.destructiveTint)

    private var currentUserID = ""
    private var currentSeat: VoiceLoungeSeat?
    private var isMuteRequestInFlight = false
    private var pendingAdmin: Bool?
    private var togglesHeight: Constraint?
    private var cancellables = Set<AnyCancellable>()
    private var replaceConfirmCancellable: AnyCancellable?

    override var sheetHeight: CGFloat {
        let cards = visibleCards.map { cardHeight($0) }
        let content = cards.reduce(0) { $0 + PanelStyle.cardSpacing + $1 }
        return PanelStyle.profileTop + PanelStyle.profileHeight + content + PanelStyle.bottomPadding
            + safeAreaInsets.bottom
    }

    init(store: VoiceLoungeSeatStore) {
        self.store = store
        super.init(frame: .zero)
        setupViews()
        setupConstraints()
        setupStyles()
        setupBindings()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show(seat: VoiceLoungeSeat) {
        guard !seat.userID.isEmpty, seat.state == .occupied else { return }
        currentUserID = seat.userID
        isMuteRequestInFlight = false
        pendingAdmin = nil
        guard render() else { return }
        avatarView.kf.cancelDownloadTask()
        avatarView.kf.setImage(
            with: URL(string: seat.avatarURL),
            placeholder: LiveKitResources.image(named: "livekit_livelist_default_avatar"))
        present()
    }

    override func sheetWillPresent() {
        featuredHostRow.setSwitchHidden(false)
        cancellables.removeAll()
        store.changes.sink { [weak self] in self?.render() }.store(in: &cancellables)
    }

    override func sheetWillDismiss() { featuredHostRow.setSwitchHidden(true) }

    override func sheetDidDismiss() {
        cancellables.removeAll()
        currentSeat = nil
        currentUserID = ""
    }

    private var visibleCards: [UIView] { cardStack.arrangedSubviews.filter { !$0.isHidden } }

    private func cardHeight(_ card: UIView) -> CGFloat {
        card === togglesCard ? PanelStyle.rowHeight * CGFloat(toggleRowCount) : PanelStyle.rowHeight
    }

    private var toggleRowCount: Int { featuredHostRow.isHidden ? 2 : 3 }

    private func setupViews() {
        contentView.addSubview(profileCard)
        profileCard.addSubview(avatarView)
        profileCard.addSubview(nameLabel)
        profileCard.addSubview(badgeStack)
        badgeStack.addArrangedSubview(mutedBadge)
        badgeStack.addArrangedSubview(adminBadge)
        profileCard.addSubview(subtitleLabel)

        contentView.addSubview(cardStack)
        [togglesCard, leaveCard].forEach(cardStack.addArrangedSubview)
        [muteRow, rowDivider, adminRow, featuredHostDivider, featuredHostRow].forEach(togglesCard.addSubview)
        leaveCard.addSubview(leaveRow)
    }

    private func setupConstraints() {
        profileCard.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(PanelStyle.horizontalInset)
            make.top.equalToSuperview().offset(PanelStyle.profileTop)
            make.height.equalTo(PanelStyle.profileHeight)
        }
        avatarView.snp.makeConstraints { make in
            make.leading.equalToSuperview().inset(16)
            make.centerY.equalToSuperview()
            make.size.equalTo(PanelStyle.avatarSize)
        }
        badgeStack.snp.makeConstraints { make in
            make.trailing.equalToSuperview().inset(16)
            make.centerY.equalToSuperview()
        }
        badgeStack.setContentCompressionResistancePriority(.required, for: .horizontal)
        badgeStack.setContentHuggingPriority(.required, for: .horizontal)
        nameLabel.snp.makeConstraints { make in
            make.leading.equalTo(avatarView.snp.trailing).offset(14)
            make.top.equalToSuperview().offset(16)
            make.trailing.lessThanOrEqualTo(badgeStack.snp.leading).offset(-8)
        }
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        subtitleLabel.snp.makeConstraints { make in
            make.leading.equalTo(nameLabel)
            make.top.equalTo(nameLabel.snp.bottom).offset(4)
            make.trailing.lessThanOrEqualTo(badgeStack.snp.leading).offset(-8)
        }
        subtitleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        cardStack.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(PanelStyle.horizontalInset)
            make.top.equalTo(profileCard.snp.bottom).offset(PanelStyle.cardSpacing)
        }
        togglesCard.snp.makeConstraints { make in
            togglesHeight = make.height.equalTo(PanelStyle.rowHeight * 2).constraint
        }
        muteRow.snp.makeConstraints { make in
            make.leading.trailing.top.equalToSuperview()
            make.height.equalTo(PanelStyle.rowHeight)
        }
        rowDivider.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(PanelStyle.rowInset)
            make.top.equalTo(muteRow.snp.bottom)
            make.height.equalTo(0.5)
        }
        adminRow.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview()
            make.top.equalTo(muteRow.snp.bottom)
            make.height.equalTo(PanelStyle.rowHeight)
        }
        featuredHostDivider.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(PanelStyle.rowInset)
            make.top.equalTo(adminRow.snp.bottom)
            make.height.equalTo(0.5)
        }
        featuredHostRow.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview()
            make.top.equalTo(adminRow.snp.bottom)
            make.height.equalTo(PanelStyle.rowHeight)
        }
        leaveCard.snp.makeConstraints { make in make.height.equalTo(PanelStyle.rowHeight) }
        leaveRow.snp.makeConstraints { make in make.edges.equalToSuperview() }
    }

    private func setupStyles() {
        sheetTitle = LiveKitResources.localizedString("tuilivekit.voiceroom.seat.sheet_title")
        profileCard.backgroundColor = VoiceLoungeColor.overlayHair
        profileCard.layer.cornerRadius = PanelStyle.cardRadius
        avatarView.contentMode = .scaleAspectFill
        avatarView.clipsToBounds = true
        avatarView.layer.cornerRadius = PanelStyle.avatarSize / 2
        avatarView.backgroundColor = VoiceLoungeColor.overlaySoft
        badgeStack.axis = .horizontal
        badgeStack.spacing = 6
        badgeStack.alignment = .center
        adminBadge.text = .adminBadge
        mutedBadge.text = .mutedBadge
        mutedBadge.apply(tint: PanelStyle.destructiveTint)
        cardStack.axis = .vertical
        cardStack.spacing = PanelStyle.cardSpacing
        [togglesCard, leaveCard].forEach { card in
            card.backgroundColor = VoiceLoungeColor.overlayHair
            card.layer.cornerRadius = PanelStyle.cardRadius
            card.clipsToBounds = true
        }
        [rowDivider, featuredHostDivider].forEach { $0.backgroundColor = UIColor.white.withAlphaComponent(0.08) }
    }

    private func setupBindings() {
        muteRow.onToggle = { [weak self] isOn in self?.handleMuteToggle(isOn) }
        adminRow.onToggle = { [weak self] isOn in self?.handleAdmin(isOn) }
        featuredHostRow.onToggle = { [weak self] isOn in self?.handleFeaturedHost(isOn) }
        featuredHostRow.onLockedTap = { LiveToast.show(.featuredHostLocked) }
        leaveRow.onTap = { [weak self] in self?.handleKick() }
    }

    @discardableResult private func render() -> Bool {
        let userID = currentUserID
        guard !userID.isEmpty, let seat = store.seats.first(where: { $0.userID == userID && $0.state == .occupied })
        else {
            if !isHidden { dismiss() }
            return false
        }
        currentSeat = seat
        nameLabel.text = seat.name
        adminBadge.apply(tint: store.skin.mid)
        subtitleLabel.text = .seatMeta(seat.index, .statusOnMic)
        adminBadge.isHidden = !seat.isAdmin
        mutedBadge.isHidden = !seat.isMuted
        muteRow.title = seat.isMuted ? .unmuteMic : .muteMic
        muteRow.setIcon(named: seat.isMuted ? .micOffIcon : .micOnIcon)
        if !isMuteRequestInFlight { muteRow.setOn(seat.isMuted) }
        if pendingAdmin == seat.isAdmin { pendingAdmin = nil }
        adminRow.setOn(pendingAdmin ?? seat.isAdmin)
        featuredHostRow.setOn(seat.role == .featuredHost)
        featuredHostRow.isLocked = store.seats.first { $0.index == PanelStyle.featuredHostIndex }?.state == .locked
        togglesCard.isHidden = false
        featuredHostRow.isHidden = store.layout != .twoV8
        featuredHostDivider.isHidden = featuredHostRow.isHidden
        togglesHeight?.update(offset: PanelStyle.rowHeight * CGFloat(toggleRowCount))
        leaveCard.isHidden = false
        leaveRow.title = .kickOffSeat
        badgeStack.isHidden = adminBadge.isHidden && mutedBadge.isHidden
        updateSheetHeight(animated: !isHidden)
        return true
    }

    private func handleMuteToggle(_ isOn: Bool) {
        let userID = currentUserID
        guard !userID.isEmpty, !isMuteRequestInFlight,
            let user = LiveSeatStore.create(liveID: liveID).state.value.seatList.first(where: {
                $0.userInfo.userID == userID
            })?.userInfo
        else {
            muteRow.setOn(!isOn, animated: true)
            return
        }
        guard user.allowOpenMicrophone else {
            performSeatAction(
                action: { $0.openRemoteMicrophone(userID: userID, policy: .unlockOnly, completion: $1) },
                onSuccess: { [weak self] in self?.coGuest.requestOpenMicrophone(userID: userID) })
            return
        }
        guard user.microphoneStatus == .on else {
            muteRow.setOn(!isOn, animated: true)
            LiveToast.show(.micManualOpen)
            return
        }
        performSeatAction(action: { $0.closeRemoteMicrophone(userID: userID, completion: $1) })
    }

    private func handleAdmin(_ isOn: Bool) {
        guard let seat = currentSeat else { return }
        let userID = seat.userID
        let audienceStore = LiveAudienceStore.create(liveID: liveID)
        pendingAdmin = isOn
        let completion = Self.completion { [weak self] result in
            guard let self, self.currentUserID == userID else { return }
            if case .failure = result { self.pendingAdmin = nil }
            self.render()
        }
        if isOn {
            audienceStore.setAdministrator(userID: userID, completion: completion)
        } else {
            audienceStore.revokeAdministrator(userID: userID, completion: completion)
        }
    }

    private func handleFeaturedHost(_ isOn: Bool) {
        guard let seat = currentSeat, store.layout == .twoV8 else { return }
        let userID = seat.userID
        let seatList = LiveSeatStore.create(liveID: liveID).state.value.seatList
        dismiss()
        if !isOn {
            let freeIndex = seatList.filter { $0.index >= PanelStyle.firstGuestIndex && $0.userInfo.userID.isEmpty }
                .filter { !$0.isLocked }.map(\.index).min()
            guard let freeIndex else {
                LiveSeatStore.create(liveID: liveID).kickUserOutOfSeat(userID: userID, completion: Self.completion())
                return
            }
            moveUser(userID, to: freeIndex, policy: .abortWhenOccupied)
            return
        }
        let featuredHostIndex = PanelStyle.featuredHostIndex
        let occupantID = seatList.first { $0.index == featuredHostIndex }?.userInfo.userID ?? ""
        guard !occupantID.isEmpty, occupantID != userID else {
            moveUser(userID, to: featuredHostIndex, policy: .abortWhenOccupied)
            return
        }
        let occupantName = store.seats.first { $0.index == featuredHostIndex }?.name ?? occupantID
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) { [weak self] in
            guard let self else { return }
            self.replaceConfirmCancellable = nil
            let dismissConfirm = self.onConfirm?(
                .featuredHostReplaceTitle, .featuredHostReplaceMessage(occupantName), .featuredHostReplaceConfirm
            ) { [weak self] in
                self?.replaceConfirmCancellable = nil
                self?.moveUser(userID, to: featuredHostIndex, policy: .swapPosition)
            }
            guard let dismissConfirm else { return }
            self.replaceConfirmCancellable = self.store.changes.sink { [weak self] in
                guard let self, self.store.seats.first(where: { $0.index == featuredHostIndex })?.userID != occupantID
                else { return }
                self.replaceConfirmCancellable = nil
                dismissConfirm()
            }
        }
    }

    private func moveUser(_ userID: String, to index: Int, policy: MoveSeatPolicy) {
        LiveSeatStore.create(liveID: liveID).moveUserToSeat(
            userID: userID, targetIndex: index, policy: policy, completion: Self.completion())
    }

    private func handleKick() {
        let userID = currentUserID
        guard !userID.isEmpty else { return }
        dismiss()
        let store = LiveSeatStore.create(liveID: liveID)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
            store.kickUserOutOfSeat(userID: userID, completion: Self.completion())
        }
    }

    private func performSeatAction(
        action: (LiveSeatStore, @escaping CompletionClosure) -> Void, onSuccess: @escaping () -> Void = {}
    ) {
        isMuteRequestInFlight = true
        let completion = Self.completion { [weak self] result in
            self?.isMuteRequestInFlight = false
            if case .success = result { onSuccess() }
            self?.render()
        }
        action(LiveSeatStore.create(liveID: liveID), completion)
    }

    private static func completion(onFinish: ((Result<Void, ErrorInfo>) -> Void)? = nil) -> CompletionClosure {
        { result in
            Task { @MainActor in
                if case .failure(let error) = result { LiveToast.show(VoiceLoungeErrorText.coGuest(error)) }
                onFinish?(result)
            }
        }
    }
}

final class VoiceLoungeSelfSeatPanel: BottomSheetView {
    private let store: VoiceLoungeSeatStore
    private let muteItem = MoreItemButton(
        iconName: Style.micOnIcon, title: "", compact: true, iconPlateSize: Style.iconPlateSize)
    private let leaveItem = MoreItemButton(
        iconName: "livekit_player_connected_disconnect",
        title: LiveKitResources.localizedString("tuilivekit.player.coguest.control.end_connection"), compact: true,
        iconPlateSize: Style.iconPlateSize, accent: PanelStyle.destructiveTint)
    private var stateCancellable: AnyCancellable?

    override var sheetHeight: CGFloat { Style.contentHeight + safeAreaInsets.bottom }

    private var microphoneMuted: Bool? {
        guard store.coGuest.isOnSeat, store.selfSeat != nil else { return nil }
        return store.isSelfMicOff
    }

    init(store: VoiceLoungeSeatStore) {
        self.store = store
        super.init(frame: .zero)
        accessibilityViewIsModal = true

        let actions = UIStackView(arrangedSubviews: [muteItem, leaveItem])
        actions.axis = .horizontal
        actions.distribution = .fillEqually
        contentView.addSubview(actions)
        actions.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(Style.topInset)
            make.leading.trailing.equalTo(safeAreaLayoutGuide).inset(Style.horizontalInset)
        }
        for item in [muteItem, leaveItem] {
            item.isAccessibilityElement = true
            item.accessibilityTraits = .button
        }
        muteItem.addTarget(self, action: #selector(toggleMute), for: .touchUpInside)
        leaveItem.addTarget(self, action: #selector(leaveSeat), for: .touchUpInside)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func show() {
        guard microphoneMuted != nil else { return }
        present()
    }

    override func sheetWillPresent() {
        render(muted: microphoneMuted)
        stateCancellable = store.changes.merge(with: store.coGuest.changes).receive(on: DispatchQueue.main).map {
            [weak self] _ in self?.microphoneMuted
        }.removeDuplicates().sink { [weak self] muted in
            guard let self else { return }
            self.render(muted: muted)
        }
    }

    override func sheetWillDismiss() { stateCancellable = nil }

    override func accessibilityPerformEscape() -> Bool {
        guard isPresented else { return false }
        dismiss()
        return true
    }

    @objc private func toggleMute() {
        guard isPresented, let muted = microphoneMuted else { return }
        store.setSelfMicrophoneMuted(!muted)
    }

    @objc private func leaveSeat() {
        guard isPresented, microphoneMuted != nil else { return }
        dismiss()
        store.coGuest.leaveSeat()
    }

    private func render(muted: Bool?) {
        guard let muted else {
            dismiss()
            return
        }
        let title = LiveKitResources.localizedString(
            muted ? "tuilivekit.voiceroom.living.unmute" : "tuilivekit.voiceroom.living.mute")
        muteItem.update(iconName: muted ? Style.micOffIcon : Style.micOnIcon, title: title, tint: .white)
    }

    private enum Style {
        static let topInset: CGFloat = 32
        static let horizontalInset: CGFloat = 18
        static let iconPlateSize: CGFloat = 48
        static let contentHeight: CGFloat = 132
        static let micOnIcon = "livekit_voicelounge_bar_mic"
        static let micOffIcon = "livekit_voicelounge_bar_muted"
    }
}

private enum PanelStyle {
    static let horizontalInset: CGFloat = 16
    static let profileTop: CGFloat = 62
    static let profileHeight: CGFloat = 80
    static let cardSpacing: CGFloat = 12
    static let cardRadius: CGFloat = 16
    static let avatarSize: CGFloat = 48
    static let rowHeight: CGFloat = 56
    static let rowInset: CGFloat = 16
    static let iconSize: CGFloat = 22
    static let bottomPadding: CGFloat = 24
    static let featuredHostIndex = 1
    static let firstGuestIndex = 2
    static let lockedAlpha: CGFloat = 0.4
    static let destructiveTint = UIColor(red: 1.0, green: 0.36, blue: 0.42, alpha: 1)
}

private final class BadgeLabel: UILabel {
    private static let insets = UIEdgeInsets(top: 2, left: 6, bottom: 2, right: 6)

    override init(frame: CGRect) {
        super.init(frame: frame)
        font = .systemFont(ofSize: 11, weight: .medium)
        layer.cornerRadius = 4
        layer.borderWidth = 0.5
        clipsToBounds = true
        setContentHuggingPriority(.required, for: .horizontal)
        setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func apply(tint: UIColor) {
        textColor = tint
        backgroundColor = tint.withAlphaComponent(0.16)
        layer.borderColor = tint.withAlphaComponent(0.5).cgColor
    }

    override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(
            width: size.width + Self.insets.left + Self.insets.right,
            height: size.height + Self.insets.top + Self.insets.bottom)
    }

    override func drawText(in rect: CGRect) { super.drawText(in: rect.inset(by: Self.insets)) }
}

private final class ActionRow: UIControl {
    var onTap: (() -> Void)?
    var title: String? {
        get { titleLabel.text }
        set { titleLabel.text = newValue }
    }

    private let iconView = UIImageView()
    private let titleLabel = UILabel()

    init(icon: String, tint: UIColor = UIColor.white.withAlphaComponent(0.85)) {
        super.init(frame: .zero)
        iconView.contentMode = .scaleAspectFit
        iconView.tintColor = tint
        iconView.image = LiveKitResources.image(named: icon)?.withRenderingMode(.alwaysTemplate)
        addSubview(iconView)
        titleLabel.font = .systemFont(ofSize: 16, weight: tint == PanelStyle.destructiveTint ? .medium : .regular)
        titleLabel.textColor = tint
        titleLabel.isUserInteractionEnabled = false
        addSubview(titleLabel)
        iconView.snp.makeConstraints { make in
            make.leading.equalToSuperview().inset(PanelStyle.rowInset)
            make.centerY.equalToSuperview()
            make.size.equalTo(PanelStyle.iconSize)
        }
        titleLabel.snp.makeConstraints { make in
            make.leading.equalTo(iconView.snp.trailing).offset(14)
            make.centerY.equalToSuperview()
            make.trailing.lessThanOrEqualToSuperview().inset(PanelStyle.rowInset)
        }
        addTarget(self, action: #selector(handleTap), for: .touchUpInside)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool { didSet { alpha = isHighlighted ? 0.6 : 1 } }

    @objc private func handleTap() { onTap?() }
}

private final class ToggleRow: UIView {
    var onToggle: ((Bool) -> Void)?
    var onLockedTap: (() -> Void)?
    var isLocked = false {
        didSet {
            guard isLocked != oldValue else { return }
            toggleSwitch.isEnabled = !isLocked
            toggleSwitch.isUserInteractionEnabled = !isLocked
            lockedTap.isEnabled = isLocked
            let alpha = isLocked ? PanelStyle.lockedAlpha : 1
            [iconView, titleLabel, toggleSwitch].forEach { $0.alpha = alpha }
        }
    }
    var title: String? {
        get { titleLabel.text }
        set { titleLabel.text = newValue }
    }

    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let toggleSwitch = UISwitch()
    private lazy var lockedTap = UITapGestureRecognizer(target: self, action: #selector(handleLockedTap))

    init(icon: String, title: String) {
        super.init(frame: .zero)
        iconView.contentMode = .scaleAspectFit
        iconView.tintColor = UIColor.white.withAlphaComponent(0.85)
        setIcon(named: icon)
        addSubview(iconView)
        titleLabel.text = title
        titleLabel.font = .systemFont(ofSize: 16)
        titleLabel.textColor = UIColor.white.withAlphaComponent(0.85)
        addSubview(titleLabel)
        toggleSwitch.onTintColor = UIColor(red: 0.46, green: 0.78, blue: 1, alpha: 1)
        addSubview(toggleSwitch)

        iconView.snp.makeConstraints { make in
            make.leading.equalToSuperview().inset(16)
            make.centerY.equalToSuperview()
            make.size.equalTo(PanelStyle.iconSize)
        }
        titleLabel.snp.makeConstraints { make in
            make.leading.equalTo(iconView.snp.trailing).offset(14)
            make.centerY.equalToSuperview()
            make.trailing.lessThanOrEqualTo(toggleSwitch.snp.leading).offset(-10)
        }
        toggleSwitch.snp.makeConstraints { make in
            make.trailing.equalToSuperview().inset(16)
            make.centerY.equalToSuperview()
        }
        toggleSwitch.addTarget(self, action: #selector(handleChange), for: .valueChanged)
        lockedTap.isEnabled = false
        addGestureRecognizer(lockedTap)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    func setOn(_ isOn: Bool, animated: Bool = false) {
        guard toggleSwitch.isOn != isOn else { return }
        toggleSwitch.setOn(isOn, animated: animated)
    }

    func setSwitchHidden(_ isHidden: Bool) { toggleSwitch.isHidden = isHidden }

    func setIcon(named name: String) {
        iconView.image = LiveKitResources.image(named: name)?.withRenderingMode(.alwaysTemplate)
    }

    @objc private func handleChange() { onToggle?(toggleSwitch.isOn) }

    @objc private func handleLockedTap() { onLockedTap?() }
}

private extension String {
    static let micOnIcon = "livekit_voicelounge_seat_mic"
    static let micOffIcon = "livekit_voicelounge_seat_muted"
    static let adminIcon = "livekit_voicelounge_seat_admin"
    static let featuredHostIcon = "livekit_voicelounge_seat_featured_host"
    static let kickIcon = "livekit_voicelounge_seat_kick"
    static var muteMic: String { LiveKitResources.localizedString("tuilivekit.voiceroom.seat.mute_mic") }
    static var unmuteMic: String { LiveKitResources.localizedString("tuilivekit.voiceroom.seat.unmute_mic") }
    static var micManualOpen: String { LiveKitResources.localizedString("tuilivekit.voiceroom.seat.mic_manual_open") }
    static var adminSet: String { LiveKitResources.localizedString("tuilivekit.voiceroom.admin.set") }
    static var featuredHostSet: String { LiveKitResources.localizedString("tuilivekit.voiceroom.featured_host.set") }
    static var featuredHostReplaceTitle: String {
        LiveKitResources.localizedString("tuilivekit.voiceroom.featured_host.replace_title")
    }
    static func featuredHostReplaceMessage(_ args: CVarArg...) -> String {
        LiveKitResources.localizedFormat("tuilivekit.voiceroom.featured_host.replace_message", args)
    }
    static var featuredHostReplaceConfirm: String {
        LiveKitResources.localizedString("tuilivekit.voiceroom.featured_host.replace_confirm")
    }
    static var featuredHostLocked: String {
        LiveKitResources.localizedString("tuilivekit.voiceroom.featured_host.locked")
    }
    static var adminBadge: String { LiveKitResources.localizedString("tuilivekit.voiceroom.seat.badge_admin") }
    static var mutedBadge: String { LiveKitResources.localizedString("tuilivekit.voiceroom.seat.badge_muted") }
    static var statusOnMic: String { LiveKitResources.localizedString("tuilivekit.voiceroom.seat.status_on_mic") }
    static func seatMeta(_ index: Int, _ status: String) -> String {
        LiveKitResources.localizedFormat("tuilivekit.voiceroom.seat.seat_meta", index, status)
    }
    static var kickOffSeat: String { LiveKitResources.localizedString("tuilivekit.voiceroom.comic.kick") }
}
