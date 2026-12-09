import AtomicXCore
import Combine
import SnapKit
import UIKit

final class CallIdentityOverlay: UIView {

    enum Mode {
        case calling
        case ringing
    }

    var onAccept: (() -> Void)?
    var onReject: (() -> Void)?

    private let mode: Mode
    private let identityGuide = UILayoutGuide()
    private let avatarImageView = UIImageView()
    private let avatarRingView = UIView()
    private let nameLabel = UILabel()
    private let statusLabel = UILabel()
    private let kickerLabel = UILabel()
    private let othersStack = UIStackView()
    private let othersColumn = UIStackView()
    private var actionColumns: [UIView] = []
    private let previewShadeGradient = CAGradientLayer()
    private var identityCenterY: Constraint?
    private var avatarSizeConstraint: Constraint?
    private var nameCenterYConstraint: Constraint?
    private var cancellables = Set<AnyCancellable>()
    private var hasConnected = false
    private var othersReloadToken = 0

    init(mode: Mode) {
        self.mode = mode
        super.init(frame: .zero)
        setupIdentity()
        if mode == .calling {
            setupCalling()
        } else {
            setupRinging()
            subscribeParticipants()
            startPulse()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        previewShadeGradient.frame = bounds
        avatarRingView.layer.cornerRadius = avatarRingView.bounds.width / 2
    }

    func setName(_ name: String?) {
        nameLabel.text = name
    }

    func setAvatar(_ image: UIImage?) {
        avatarImageView.image = image ?? CallKitResources.image(named: "callkit_default_avatar")
    }

    func enterMultiMode() {
        avatarImageView.layer.removeAnimation(forKey: "incoming.pulse")
        if mode == .calling {
            isHidden = true
        } else {
            [avatarRingView, avatarImageView, nameLabel].forEach { $0.isHidden = true }
        }
    }

    func transitionToConnected(audioOneToOne: Bool) {
        hasConnected = true
        avatarImageView.layer.removeAnimation(forKey: "incoming.pulse")
        guard audioOneToOne else {
            UIView.animate(withDuration: 0.25) {
                self.alpha = 0
            } completion: { _ in
                self.isHidden = true
                self.alpha = 1
            }
            return
        }

        layoutIfNeeded()
        identityCenterY?.deactivate()
        identityGuide.snp.makeConstraints { make in
            identityCenterY = make.centerY.equalTo(self).offset(-82).constraint
        }
        let chrome: [UIView] = mode == .calling ? [statusLabel] : [kickerLabel, othersColumn] + actionColumns
        UIView.animate(withDuration: 0.25) {
            chrome.forEach { $0.alpha = 0 }
            self.avatarSizeConstraint?.update(offset: 96)
            self.nameCenterYConstraint?.update(offset: 56)
            self.avatarImageView.layer.cornerRadius = 48
            self.avatarRingView.alpha = 1
            self.layoutIfNeeded()
        } completion: { _ in
            chrome.forEach { $0.isHidden = true; $0.alpha = 1 }
        }
    }

    func reload() {
        guard mode == .ringing, !hasConnected else { return }
        let state = CallStore.shared.state.value
        let call = state.activeCall
        let inviterID = call.inviterId
        guard !inviterID.isEmpty else { return }
        let base = CallKitResources.text(call.mediaType == .video ? "callkit.incoming.video" : "callkit.incoming.audio")
        kickerLabel.text = CallKitConfig.shared.enableMuteMode
            ? base + CallKitResources.text("callkit.incoming.muted_suffix")
            : base

        let selfID = state.selfInfo.id
        let others = state.allParticipants.map(\.id).filter { $0 != selfID && $0 != inviterID }
        let isMulti = !call.chatGroupId.isEmpty || call.inviteeIds.count > 1
        let showOthers = isMulti && !others.isEmpty
        kickerLabel.isHidden = showOthers
        othersColumn.isHidden = !showOthers
        if showOthers {
            loadOthers(userIDs: others)
        }
    }

    private func setupIdentity() {
        nameLabel.font = .systemFont(ofSize: 20, weight: .semibold)
        nameLabel.textColor = .white
        nameLabel.textAlignment = .center
        nameLabel.lineBreakMode = .byTruncatingTail

        avatarImageView.contentMode = .scaleAspectFill
        avatarImageView.clipsToBounds = true
        avatarImageView.layer.cornerRadius = 16
        avatarImageView.image = CallKitResources.image(named: "callkit_default_avatar")

        avatarRingView.backgroundColor = UIColor.white.withAlphaComponent(0.04)
        avatarRingView.alpha = 0
    }

    private func installIdentity(avatarSize: CGFloat, nameOffset: CGFloat) {
        addLayoutGuide(identityGuide)
        [avatarRingView, avatarImageView, nameLabel].forEach { addSubview($0) }
        identityGuide.snp.makeConstraints { make in
            make.centerX.equalTo(self)
            make.width.lessThanOrEqualTo(self).offset(-48)
        }
        avatarImageView.snp.makeConstraints { make in
            make.centerX.equalTo(identityGuide)
            make.centerY.equalTo(identityGuide).offset(-18)
            avatarSizeConstraint = make.size.equalTo(avatarSize).constraint
        }
        avatarRingView.snp.makeConstraints { make in
            make.center.equalTo(avatarImageView)
            make.size.equalTo(avatarImageView).offset(20)
        }
        nameLabel.snp.makeConstraints { make in
            make.leading.trailing.equalTo(identityGuide)
            nameCenterYConstraint = make.centerY.equalTo(identityGuide).offset(nameOffset).constraint
        }
    }

    private func setupCalling() {
        statusLabel.font = .systemFont(ofSize: 12)
        statusLabel.textColor = CallKitTheme.audioStateText
        statusLabel.textAlignment = .center
        statusLabel.text = CallKitResources.text("callkit.call.calling")

        installIdentity(avatarSize: 100, nameOffset: 56)
        addSubview(statusLabel)
        identityGuide.snp.makeConstraints { make in
            identityCenterY = make.centerY.equalTo(self).offset(-82).constraint
        }
        statusLabel.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.top.equalTo(nameLabel.snp.bottom).offset(12)
        }
    }

    private func setupRinging() {
        let isVideo = CallStore.shared.state.value.isVideoCall
        if isVideo {
            previewShadeGradient.colors = [
                UIColor.black.withAlphaComponent(0.42).cgColor,
                UIColor.black.withAlphaComponent(0.18).cgColor,
                UIColor.black.withAlphaComponent(0.80).cgColor,
            ]
            previewShadeGradient.locations = [0, 0.42, 1]
            layer.insertSublayer(previewShadeGradient, at: 0)
        }

        let othersTitleLabel = UILabel()
        [kickerLabel, othersTitleLabel].forEach {
            $0.font = .systemFont(ofSize: 13)
            $0.textColor = CallKitTheme.textOnDarkSecondary
        }
        kickerLabel.textAlignment = .center
        othersTitleLabel.text = CallKitResources.text("callkit.incoming.others_title")

        othersStack.spacing = 8
        othersStack.alignment = .center

        othersColumn.addArrangedSubview(othersTitleLabel)
        othersColumn.addArrangedSubview(othersStack)
        othersColumn.axis = .vertical
        othersColumn.spacing = 12
        othersColumn.alignment = .center
        othersColumn.isHidden = true

        let identitySlot = UIView()
        let centerColumn = UIStackView(arrangedSubviews: [identitySlot, kickerLabel, othersColumn])
        centerColumn.axis = .vertical
        centerColumn.spacing = 12
        centerColumn.alignment = .center
        centerColumn.setCustomSpacing(14, after: kickerLabel)
        addSubview(centerColumn)
        centerColumn.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.centerY.equalToSuperview().multipliedBy(0.84)
            make.leading.greaterThanOrEqualToSuperview().offset(28)
            make.trailing.lessThanOrEqualToSuperview().offset(-28)
        }

        installIdentity(avatarSize: 96, nameOffset: 54)
        identitySlot.snp.makeConstraints { make in
            make.size.equalTo(CGSize(width: 96, height: 132))
        }
        identityGuide.snp.makeConstraints { make in
            identityCenterY = make.centerY.equalTo(identitySlot).constraint
        }

        let reject = makeActionColumn(
            title: "callkit.incoming.reject",
            color: CallKitTheme.callRed,
            icon: CallKitResources.image(named: "callkit_icon_reject"),
            iconInset: 0
        ) { [weak self] in self?.onReject?() }
        let accept = makeActionColumn(
            title: "callkit.incoming.accept",
            color: CallKitTheme.callGreen,
            icon: isVideo
                ? CallKitResources.image(named: "callkit_icon_video_glyph")?.withRenderingMode(.alwaysTemplate)
                : CallKitResources.image(named: "callkit_icon_accept"),
            iconInset: isVideo ? 18 : 0
        ) { [weak self] in self?.onAccept?() }
        actionColumns = [reject, accept]
        for (column, offset) in [(reject, -88), (accept, 88)] {
            addSubview(column)
            column.snp.makeConstraints { make in
                make.centerX.equalToSuperview().offset(offset)
                make.bottom.equalTo(safeAreaLayoutGuide.snp.bottom).offset(-28)
            }
        }
    }

    private func makeActionColumn(
        title: String,
        color: UIColor,
        icon: UIImage?,
        iconInset: CGFloat,
        action: @escaping () -> Void
    ) -> UIStackView {
        let button = UIButton(type: .custom)
        button.backgroundColor = color
        button.layer.cornerRadius = 30
        button.clipsToBounds = true
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        let iconView = UIImageView(image: icon)
        iconView.contentMode = .scaleAspectFit
        iconView.tintColor = .white
        button.addSubview(iconView)
        iconView.snp.makeConstraints { make in make.edges.equalToSuperview().inset(iconInset) }
        button.snp.makeConstraints { make in make.size.equalTo(60) }

        let label = UILabel()
        label.text = CallKitResources.text(title)
        label.font = .systemFont(ofSize: 12)
        label.textColor = CallKitTheme.incomingActionText

        let column = UIStackView(arrangedSubviews: [button, label])
        column.axis = .vertical
        column.spacing = 8
        column.alignment = .center
        return column
    }

    private func startPulse() {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        let pulse = CABasicAnimation(keyPath: "transform.scale")
        pulse.fromValue = 1
        pulse.toValue = 1.05
        pulse.duration = 0.9
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        avatarImageView.layer.add(pulse, forKey: "incoming.pulse")
    }

    private func subscribeParticipants() {
        CallStore.shared.state.subscribe(StatePublisherSelector(keyPath: \.allParticipants))
            .map { $0.map(\.id) }
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.reload() }
            .store(in: &cancellables)
        CallStore.shared.state.subscribe(StatePublisherSelector { $0.activeCall.inviteeIds })
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.reload() }
            .store(in: &cancellables)
    }

    private func loadOthers(userIDs: [String]) {
        othersReloadToken += 1
        let token = othersReloadToken
        othersStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let placeholder = CallKitResources.image(named: "callkit_default_avatar")
        for _ in userIDs {
            let imageView = UIImageView(image: placeholder)
            imageView.contentMode = .scaleAspectFill
            imageView.clipsToBounds = true
            imageView.layer.cornerRadius = 10

            let container = UIView()
            container.layer.shadowColor = UIColor.black.cgColor
            container.layer.shadowOffset = CGSize(width: 0, height: 2)
            container.layer.shadowRadius = 5
            container.layer.shadowOpacity = 0.35
            container.addSubview(imageView)
            imageView.snp.makeConstraints { make in make.edges.equalToSuperview() }
            container.snp.makeConstraints { make in make.size.equalTo(36) }
            othersStack.addArrangedSubview(container)
        }
        CallKitContactLoader.load(userIDs: userIDs) { [weak self] userID, _, image in
            guard let self, self.othersReloadToken == token, let image else { return }
            guard let index = userIDs.firstIndex(of: userID),
                  index < self.othersStack.arrangedSubviews.count,
                  let imageView = self.othersStack.arrangedSubviews[index].subviews.first as? UIImageView else { return }
            imageView.image = image
        }
    }
}
