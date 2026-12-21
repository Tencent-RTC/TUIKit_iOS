import AtomicXCore
import Combine
import Kingfisher
import SnapKit
import UIKit

final class VoiceLoungeApplicationPanel: BottomSheetView {
    var onConfirm: ((Int) -> Void)?
    var onCancelApplication: (() -> Void)?
    var isShowingCancellation: Bool { isPresented && seatIndex == nil }
    private var seatIndex: Int?
    private let avatars = UIView()
    private let hostAvatar = UIImageView()
    private let selfAvatar = UIImageView()
    private let button = UIButton(type: .custom)
    private let gradient = CAGradientLayer()

    override var sheetHeight: CGFloat {
        Style.top + Style.avatarSize + Style.buttonSpacing + Style.buttonHeight + Style.bottom + safeAreaInsets.bottom
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityViewIsModal = true
        contentView.addSubview(avatars)
        avatars.addSubview(hostAvatar)
        avatars.addSubview(selfAvatar)
        contentView.addSubview(button)
        avatars.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(Style.top)
            make.centerX.equalToSuperview()
            make.size.equalTo(CGSize(width: 2 * Style.avatarSize - Style.overlap, height: Style.avatarSize))
        }
        hostAvatar.snp.makeConstraints { make in
            make.left.top.bottom.equalToSuperview()
            make.width.equalTo(Style.avatarSize)
        }
        selfAvatar.snp.makeConstraints { make in
            make.right.top.bottom.equalToSuperview()
            make.width.equalTo(Style.avatarSize)
        }
        button.snp.makeConstraints { make in
            make.top.equalTo(avatars.snp.bottom).offset(Style.buttonSpacing)
            make.leading.trailing.equalTo(safeAreaLayoutGuide).inset(Style.inset)
            make.height.equalTo(Style.buttonHeight)
        }
        for avatar in [hostAvatar, selfAvatar] {
            avatar.contentMode = .scaleAspectFill
            avatar.backgroundColor = LiveTheme.Color.canvasBackground
            avatar.clipsToBounds = true
            avatar.layer.cornerRadius = Style.avatarSize / 2
            avatar.layer.borderWidth = Style.avatarBorderWidth
        }
        button.layer.cornerRadius = Style.buttonHeight / 2
        button.clipsToBounds = true
        button.titleLabel?.font = LiveText.voiceLounge(.action).font
        button.setTitleColor(.white, for: .normal)
        gradient.startPoint = CGPoint(x: 0, y: 0.5)
        gradient.endPoint = CGPoint(x: 1, y: 0.5)
        button.layer.insertSublayer(gradient, at: 0)
        button.addTarget(self, action: #selector(confirm), for: .touchUpInside)
    }

    func show(seatIndex: Int?, hostAvatarURL: String, selfAvatarURL: String, skin: VoiceLoungeSkin) {
        guard !isPresented else { return }
        self.seatIndex = seatIndex
        let isCancellation = seatIndex == nil
        let titleKey =
            isCancellation ? "tuilivekit.voiceroom.comic.cancel_apply" : "tuilivekit.voiceroom.comic.voice_apply"
        button.setTitle(LiveKitResources.localizedString(titleKey), for: .normal)
        button.setTitleColor(isCancellation ? LiveTheme.Color.text(.secondary) : .white, for: .normal)
        button.layer.borderWidth = isCancellation ? 1 : 0
        button.layer.borderColor = UIColor.white.withAlphaComponent(0.16).cgColor
        gradient.colors = skin.applicationGradientColors.map(\.cgColor)
        gradient.isHidden = isCancellation
        for avatar in [hostAvatar, selfAvatar] { avatar.layer.borderColor = skin.mid.cgColor }
        let placeholder = LiveKitResources.image(named: "livekit_livelist_default_avatar")
        hostAvatar.kf.setImage(with: URL(string: hostAvatarURL), placeholder: placeholder)
        selfAvatar.kf.setImage(with: URL(string: selfAvatarURL), placeholder: placeholder)
        present()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.frame = button.bounds
        CATransaction.commit()
    }

    override func sheetWillDismiss() {
        seatIndex = nil
        hostAvatar.kf.cancelDownloadTask()
        selfAvatar.kf.cancelDownloadTask()
    }

    override func accessibilityPerformEscape() -> Bool {
        guard isPresented else { return false }
        dismiss()
        return true
    }

    @objc private func confirm() {
        guard isPresented else { return }
        let selectedSeatIndex = seatIndex
        dismiss()
        if let selectedSeatIndex { onConfirm?(selectedSeatIndex) } else { onCancelApplication?() }
    }

    private enum Style {
        static let avatarSize: CGFloat = 60
        static let avatarBorderWidth: CGFloat = 1.5
        static let overlap: CGFloat = 13
        static let top: CGFloat = 34
        static let buttonSpacing: CGFloat = 22
        static let buttonHeight: CGFloat = 48
        static let inset: CGFloat = 18
        static let bottom: CGFloat = 12
    }
}

final class VoiceLoungeCoGuestManagePanel: BottomSheetView {
    private enum Section: Int, CaseIterable { case connected, applicants }

    private let store: VoiceLoungeSeatStore
    private let tableView = UITableView(frame: .zero, style: .plain)
    private var cancellables = Set<AnyCancellable>()

    private var liveID: String { store.liveID }
    private var coGuest: VoiceLoungeCoGuestStore { store.coGuest }
    private var coGuestState: CoGuestState { CoGuestStore.create(liveID: liveID).state.value }
    private var connected: [SeatUserInfo] {
        let selfID = LoginStore.shared.state.value.loginUserInfo?.userID ?? ""
        return coGuestState.connected.filter { $0.userID != selfID }
    }
    private var hostReceivedApplications: [LiveUserInfo] { coGuestState.applicants }
    private var isSeatFull: Bool { store.hasNoFreeGuestSeat }
    private var skin: VoiceLoungeSkin { store.skin }

    private static let tableTop: CGFloat = 66
    private static let tableBottomInset: CGFloat = 12
    private static let sheetContentHeight: CGFloat = 560

    override var sheetHeight: CGFloat { Self.sheetContentHeight + (window?.safeAreaInsets.bottom ?? 0) }

    init(store: VoiceLoungeSeatStore) {
        self.store = store
        super.init(frame: .zero)
        setupViews()
        setupConstraints()
        setupStyles()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show() { present() }

    override func sheetWillPresent() {
        cancellables.removeAll()
        coGuest.changes.sink { [weak self] in self?.render() }.store(in: &cancellables)
        store.changes.sink { [weak self] in self?.render() }.store(in: &cancellables)
        render()
    }

    override func sheetDidDismiss() { cancellables.removeAll() }

    private func setupViews() { contentView.addSubview(tableView) }

    private func setupConstraints() {
        tableView.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview()
            make.top.equalToSuperview().offset(Self.tableTop)
            make.bottom.equalTo(contentView.safeAreaLayoutGuide.snp.bottom)
        }
    }

    private func setupStyles() {
        sheetTitle = .settingsTitle
        tableView.backgroundColor = .clear
        tableView.separatorStyle = .none
        tableView.showsVerticalScrollIndicator = false
        tableView.alwaysBounceVertical = true
        tableView.contentInset = UIEdgeInsets(top: 4, left: 0, bottom: Self.tableBottomInset, right: 0)
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(MicUserCell.self, forCellReuseIdentifier: MicUserCell.reuseIdentifier)
        tableView.register(MicEmptyCell.self, forCellReuseIdentifier: MicEmptyCell.reuseIdentifier)
        tableView.register(MicSectionHeader.self, forHeaderFooterViewReuseIdentifier: MicSectionHeader.reuseIdentifier)
        if #available(iOS 15.0, *) { tableView.sectionHeaderTopPadding = 0 }
    }

    private func kickUserOffSeat(userID: String) {
        LiveSeatStore.create(liveID: liveID).kickUserOutOfSeat(userID: userID) { result in
            Task { @MainActor in
                if case .failure(let error) = result { LiveToast.show(VoiceLoungeErrorText.coGuest(error)) }
            }
        }
    }

    private func render() { tableView.reloadData() }

    private func bind(_ header: MicSectionHeader, for section: Section) {
        switch section {
        case .connected: header.bind(title: .connectedTitle, showsDivider: !connected.isEmpty)
        case .applicants: header.bind(title: .appliedTitle("\(hostReceivedApplications.count)"), showsDivider: true)
        }
    }

    private func isEmpty(_ section: Section) -> Bool {
        switch section {
        case .connected: return connected.isEmpty
        case .applicants: return hostReceivedApplications.isEmpty
        }
    }

    private func rowCount(_ section: Section) -> Int {
        switch section {
        case .connected: return max(1, connected.count)
        case .applicants: return max(1, hostReceivedApplications.count)
        }
    }
}

extension VoiceLoungeCoGuestManagePanel: UITableViewDataSource, UITableViewDelegate {
    func numberOfSections(in tableView: UITableView) -> Int { Section.allCases.count }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        guard let section = Section(rawValue: section) else { return 0 }
        return rowCount(section)
    }

    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        guard let section = Section(rawValue: indexPath.section) else { return 0 }
        return isEmpty(section) ? MicEmptyCell.height : MicUserCell.height
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        MicSectionHeader.height + (section == 0 ? 0 : MicSectionHeader.cardSpacing)
    }

    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        guard let section = Section(rawValue: section),
            let header = tableView.dequeueReusableHeaderFooterView(withIdentifier: MicSectionHeader.reuseIdentifier)
                as? MicSectionHeader
        else { return nil }
        bind(header, for: section)
        return header
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard let section = Section(rawValue: indexPath.section) else { return UITableViewCell() }
        if isEmpty(section) {
            let cell = tableView.dequeueReusableCell(withIdentifier: MicEmptyCell.reuseIdentifier, for: indexPath)
            (cell as? MicEmptyCell)?.bind(text: section == .connected ? .connectedEmpty : .applicantsEmpty)
            return cell
        }
        let cell = tableView.dequeueReusableCell(withIdentifier: MicUserCell.reuseIdentifier, for: indexPath)
        guard let cell = cell as? MicUserCell else { return cell }
        let isLast = indexPath.row == rowCount(section) - 1
        switch section {
        case .connected:
            let user = connected[indexPath.row]
            let userID = user.userID
            cell.bind(
                name: user.userName.isEmpty ? userID : user.userName, avatarURL: user.avatarURL,
                actions: [.init(title: .hangUp, showsMic: false, style: .destructive, isEnabled: true)], isLast: isLast,
                skin: skin)
            cell.onAction = { [weak self] _ in self?.kickUserOffSeat(userID: userID) }
        case .applicants:
            let user = hostReceivedApplications[indexPath.row]
            let userID = user.userID
            let isHostActionInFlight = coGuest.isHostActionInFlight(userID: userID)
            let accept = MicUserCell.ButtonSpec(
                title: isSeatFull ? .full : .connect, showsMic: !isSeatFull, style: isSeatFull ? .disabled : .tinted,
                isEnabled: !isSeatFull && !isHostActionInFlight)
            let reject = MicUserCell.ButtonSpec(
                title: .rejectApply, showsMic: false, style: .destructive, isEnabled: !isHostActionInFlight)
            cell.bind(
                name: user.userName.isEmpty ? userID : user.userName, avatarURL: user.avatarURL,
                actions: [accept, reject], isLast: isLast, skin: skin)
            cell.onAction = { [weak self] index in
                guard let self else { return }
                if index == 0 {
                    self.coGuest.acceptApplication(userID: userID)
                } else {
                    self.coGuest.rejectApplication(userID: userID)
                }
            }
        }
        return cell
    }
}

private enum MicCardStyle {
    static let inset: CGFloat = 16
    static let corner: CGFloat = 18
    static let hangUp = VoiceLoungeColor.rose
    static let topCorners: CACornerMask = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
    static let bottomCorners: CACornerMask = [.layerMinXMaxYCorner, .layerMaxXMaxYCorner]

    static func style(_ view: UIView, corners: CACornerMask) {
        view.backgroundColor = VoiceLoungeColor.card
        view.layer.cornerRadius = corners.isEmpty ? 0 : corner
        view.layer.maskedCorners = corners
    }
}

private final class MicSectionHeader: UITableViewHeaderFooterView {
    static let reuseIdentifier = "VoiceLoungeMicSectionHeader"
    static let height: CGFloat = 56
    static let cardSpacing: CGFloat = 14

    private let card = UIView()
    private let titleLabel = UILabel()
    private let divider = UIView()

    override init(reuseIdentifier: String?) {
        super.init(reuseIdentifier: reuseIdentifier)
        backgroundView = UIView()
        MicCardStyle.style(card, corners: MicCardStyle.topCorners)
        contentView.addSubview(card)
        titleLabel.font = .systemFont(ofSize: 16, weight: .semibold)
        titleLabel.textColor = UIColor.white.withAlphaComponent(0.85)
        card.addSubview(titleLabel)
        divider.backgroundColor = VoiceLoungeColor.overlaySoft
        card.addSubview(divider)

        card.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(MicCardStyle.inset)
            make.bottom.equalToSuperview()
            make.height.equalTo(Self.height)
        }
        titleLabel.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(16)
            make.top.equalToSuperview().offset(18)
        }
        divider.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(16)
            make.bottom.equalToSuperview().inset(4)
            make.height.equalTo(1)
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func bind(title: String, showsDivider: Bool) {
        titleLabel.text = title
        divider.isHidden = !showsDivider
    }
}

private final class MicEmptyCell: UITableViewCell {
    static let reuseIdentifier = "VoiceLoungeMicEmptyCell"
    static let height: CGFloat = 118

    private let card = UIView()
    private let label = LiveText.voiceLounge(.body, tone: .tertiary, alignment: .center)

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .none
        MicCardStyle.style(card, corners: MicCardStyle.bottomCorners)
        contentView.addSubview(card)
        card.addSubview(label)
        card.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(MicCardStyle.inset)
            make.top.bottom.equalToSuperview()
        }
        label.snp.makeConstraints { $0.center.equalToSuperview() }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func bind(text: String) { label.text = text }
}

private final class MicUserCell: UITableViewCell {
    struct ButtonSpec {
        enum Style { case tinted, destructive, disabled }
        let title: String
        let showsMic: Bool
        let style: Style
        let isEnabled: Bool
    }

    static let reuseIdentifier = "VoiceLoungeMicUserCell"
    static let height: CGFloat = 72

    var onAction: ((Int) -> Void)?

    private let card = UIView()
    private let avatarView = UIImageView()
    private let nameLabel = UILabel()
    private let buttonStack = UIStackView()
    private let primaryButton = MicActionButton()
    private let secondaryButton = MicActionButton()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .none
        contentView.addSubview(card)

        avatarView.contentMode = .scaleAspectFill
        avatarView.clipsToBounds = true
        avatarView.layer.cornerRadius = 22
        avatarView.backgroundColor = VoiceLoungeColor.overlayBase
        card.addSubview(avatarView)

        nameLabel.font = .systemFont(ofSize: 17)
        nameLabel.textColor = LiveTheme.Color.text(.secondary)
        nameLabel.numberOfLines = 1
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        card.addSubview(nameLabel)

        buttonStack.axis = .horizontal
        buttonStack.spacing = 8
        buttonStack.alignment = .center
        [primaryButton, secondaryButton].enumerated().forEach { index, button in
            button.onTap = { [weak self] in self?.onAction?(index) }
            buttonStack.addArrangedSubview(button)
        }
        card.addSubview(buttonStack)

        card.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(MicCardStyle.inset)
            make.top.bottom.equalToSuperview()
        }
        avatarView.snp.makeConstraints { make in
            make.leading.equalToSuperview().inset(16)
            make.centerY.equalToSuperview()
            make.size.equalTo(44)
        }
        buttonStack.snp.makeConstraints { make in
            make.trailing.equalToSuperview().inset(16)
            make.centerY.equalToSuperview()
        }
        nameLabel.snp.makeConstraints { make in
            make.leading.equalTo(avatarView.snp.trailing).offset(16)
            make.trailing.lessThanOrEqualTo(buttonStack.snp.leading).offset(-12)
            make.centerY.equalToSuperview()
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func bind(name: String, avatarURL: String, actions: [ButtonSpec], isLast: Bool, skin: VoiceLoungeSkin) {
        MicCardStyle.style(card, corners: isLast ? MicCardStyle.bottomCorners : [])
        avatarView.kf.cancelDownloadTask()
        avatarView.kf.setImage(
            with: URL(string: avatarURL), placeholder: LiveKitResources.image(named: "livekit_livelist_default_avatar"))
        nameLabel.text = name
        UIView.performWithoutAnimation {
            for (index, button) in [primaryButton, secondaryButton].enumerated() {
                if index < actions.count {
                    button.configure(actions[index], skin: skin)
                } else {
                    button.isHidden = true
                }
            }
            buttonStack.layoutIfNeeded()
        }
    }
}

private final class MicActionButton: UIControl {
    var onTap: (() -> Void)?

    private let micView = UIImageView(image: LiveKitResources.image(named: "livekit_coguest_mic"))
    private let titleLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.cornerRadius = 10
        layer.borderWidth = 1
        let content = UIStackView(arrangedSubviews: [micView, titleLabel])
        content.axis = .horizontal
        content.spacing = 4
        content.alignment = .center
        content.isUserInteractionEnabled = false
        micView.contentMode = .scaleAspectFit
        titleLabel.font = .systemFont(ofSize: 15, weight: .medium)
        titleLabel.setContentHuggingPriority(.required, for: .horizontal)
        titleLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        addSubview(content)
        micView.snp.makeConstraints { $0.size.equalTo(14) }
        content.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(12)
            make.centerY.equalToSuperview()
        }
        snp.makeConstraints { $0.height.equalTo(32) }
        addAction(UIAction { [weak self] _ in self?.onTap?() }, for: .touchUpInside)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(_ spec: MicUserCell.ButtonSpec, skin: VoiceLoungeSkin) {
        isHidden = false
        switch spec.style {
        case .tinted:
            backgroundColor = skin.deep.withAlphaComponent(0.55)
            layer.borderColor = skin.mid.withAlphaComponent(0.8).cgColor
        case .destructive:
            backgroundColor = MicCardStyle.hangUp.withAlphaComponent(0.55)
            layer.borderColor = MicCardStyle.hangUp.withAlphaComponent(0.8).cgColor
        case .disabled:
            backgroundColor = UIColor.white.withAlphaComponent(0.06)
            layer.borderColor = UIColor.white.withAlphaComponent(0.06).cgColor
        }
        micView.isHidden = !spec.showsMic
        titleLabel.text = spec.title
        titleLabel.textColor = spec.style == .disabled ? UIColor.white.withAlphaComponent(0.4) : .white
        isEnabled = spec.isEnabled
        alpha = spec.isEnabled || spec.style == .disabled ? 1 : 0.5
    }
}

private extension String {
    static func appliedTitle(_ args: CVarArg...) -> String {
        LiveKitResources.localizedFormat("tuilivekit.voiceroom.comic.applied_title", args)
    }
    static var connectedEmpty: String { LiveKitResources.localizedString("tuilivekit.voiceroom.comic.connected_empty") }
    static var applicantsEmpty: String {
        LiveKitResources.localizedString("tuilivekit.voiceroom.comic.applicants_empty")
    }
    static var connect: String { LiveKitResources.localizedString("tuilivekit.voiceroom.comic.connect") }
    static var full: String { LiveKitResources.localizedString("tuilivekit.voiceroom.comic.seat_full") }
    static var rejectApply: String { LiveKitResources.localizedString("tuilivekit.voiceroom.comic.reject_apply") }
    static var connectedTitle: String { LiveKitResources.localizedString("tuilivekit.voiceroom.comic.connected_title") }
    static var hangUp: String { LiveKitResources.localizedString("tuilivekit.voiceroom.comic.hang_up") }
    static var settingsTitle: String { LiveKitResources.localizedString("tuilivekit.voiceroom.comic.settings_title") }
}
