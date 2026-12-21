import AtomicXCore
import Combine
import SnapKit
import UIKit

final class VoiceLoungeBottomBar: UIView {
    var onComment: (() -> Void)?
    var onGift: (() -> Void)?
    var onAudioEffects: (() -> Void)?
    var onBackgroundMusic: (() -> Void)?
    var onVoiceChanger: (() -> Void)?
    var onGiftSettings: (() -> Void)?
    var onApplication: ((Int) -> Void)?
    var onAudienceMore: (() -> Void)?

    static let giftIconName = "livekit_voiceroom_gift"
    /// 观众下麦：宿主据此收起变声面板。
    var onAudienceLeftSeat: (() -> Void)?

    let role: VoiceLoungeRole
    private let liveID: String
    private let seatStore: VoiceLoungeSeatStore
    private let livingActions: VoiceLoungeLivingActions
    private var cancellables = Set<AnyCancellable>()
    private lazy var coGuestManagePanel = VoiceLoungeCoGuestManagePanel(store: seatStore)
    private lazy var morePanel: VoiceLoungeLivingMorePanel = {
        let panel = VoiceLoungeLivingMorePanel(settings: seatStore.settings, livingActions: livingActions)
        panel.onComment = { [weak self] in self?.onComment?() }
        panel.onBackgroundMusic = { [weak self] in self?.onBackgroundMusic?() }
        panel.onAudioEffects = { [weak self] in self?.onAudioEffects?() }
        panel.onGiftSettings = { [weak self] in
            guard let self else { return }
            self.onGiftSettings?()
        }
        return panel
    }()

    private let hostCoMicButton: BottomBarButton
    private let hostMuteButton = BottomBarActionButton(
        imageName: .micOn, iconSize: 26, iconCenterOffset: -0.5, title: .mute, renderingMode: .alwaysOriginal)
    private let hostVoiceButton = VoiceChangerBarButton(title: .voiceChanger)
    private let hostMoreButton = BottomBarActionButton(imageName: "livekit_living_more", iconSize: 27, title: .more)
    private var hostActionButtons: [UIView] { [hostMuteButton, hostVoiceButton, hostMoreButton] }

    private let inputPill = UIControl()
    private let inputPlaceholder = LiveText.voiceLounge(.body, tone: .tertiary)
    private let audienceActions = UIStackView()
    private let audienceVoiceButton = BottomBarCircleButton(icon: .voiceChanger)
    private let audienceCoMicButton = BottomBarCircleButton(icon: .coMic)
    private let audienceGiftButton = BottomBarCircleButton(icon: .gift)
    private let audienceMoreButton = BottomBarCircleButton(icon: .more)
    private var audienceWasOnSeat = false
    private var isCardActive = false

    init(liveID: String, seatStore: VoiceLoungeSeatStore, livingActions: VoiceLoungeLivingActions) {
        self.role = seatStore.role
        self.liveID = liveID
        self.seatStore = seatStore
        self.livingActions = livingActions
        hostCoMicButton = BottomBarButton(icon: .coMic, titleKey: "tuilivekit.voiceroom.room.comic")
        super.init(frame: .zero)
        setupViews()
        setupConstraints()
        setupStyles()
        setupBindings()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func setupViews() {
        switch role {
        case .host:
            addSubview(hostCoMicButton)
            hostActionButtons.forEach(addSubview)
        case .audience:
            addSubview(inputPill)
            inputPill.addSubview(inputPlaceholder)
            addSubview(audienceActions)
            audienceActions.axis = .horizontal
            audienceActions.spacing = BottomBarStyle.buttonSpacing
            audienceActions.distribution = .fillEqually
            [audienceVoiceButton, audienceCoMicButton, audienceGiftButton, audienceMoreButton].forEach(
                audienceActions.addArrangedSubview)
        }
    }

    private func setupConstraints() {
        switch role {
        case .host:
            hostCoMicButton.snp.makeConstraints { make in
                make.leading.equalToSuperview().offset(12)
                make.centerY.equalToSuperview()
                make.top.greaterThanOrEqualToSuperview()
                make.bottom.lessThanOrEqualToSuperview()
            }
            let titles: [String] = [.mute, .unmute, .voiceChanger, .more]
            let slotWidth = min(52, titles.map(BottomBarActionButton.fittingWidth(for:)).max() ?? 34)
            hostMoreButton.snp.makeConstraints { make in
                make.trailing.equalToSuperview().inset(12)
                make.centerY.equalTo(hostCoMicButton)
                make.width.lessThanOrEqualTo(slotWidth)
                make.width.equalTo(slotWidth).priority(.high)
            }
            hostVoiceButton.snp.makeConstraints { make in
                make.trailing.equalTo(hostMoreButton.snp.leading).offset(-12)
                make.centerY.equalTo(hostMoreButton)
            }
            hostMuteButton.snp.makeConstraints { make in
                make.trailing.equalTo(hostVoiceButton.snp.leading).offset(-12)
                make.leading.greaterThanOrEqualTo(hostCoMicButton.snp.trailing).offset(12)
                make.centerY.equalTo(hostMoreButton)
            }
            hostActionButtons.dropLast().forEach { button in
                button.snp.makeConstraints { make in make.width.equalTo(hostMoreButton) }
            }
        case .audience:
            audienceActions.snp.makeConstraints { make in
                make.trailing.equalToSuperview().inset(BottomBarStyle.horizontalInset)
                make.centerY.equalToSuperview()
                make.height.equalTo(BottomBarStyle.buttonSize)
            }
            audienceGiftButton.snp.makeConstraints { make in make.width.equalTo(BottomBarStyle.buttonSize) }
            inputPill.snp.makeConstraints { make in
                make.leading.equalToSuperview().inset(BottomBarStyle.horizontalInset)
                make.trailing.equalTo(audienceActions.snp.leading).offset(-BottomBarStyle.inputGap)
                make.centerY.height.equalTo(audienceActions)
            }
            inputPlaceholder.snp.makeConstraints { make in
                make.leading.trailing.equalToSuperview().inset(14)
                make.centerY.equalToSuperview()
            }
        }
    }

    private func setupStyles() {
        let unsupported = VoiceChangerAIEngine.unsupported
        hostVoiceButton.setVoiceUnsupported(unsupported)
        audienceVoiceButton.alpha = unsupported ? 0.45 : 1
        guard role == .audience else { return }
        inputPill.backgroundColor = UIColor.black.withAlphaComponent(0.3)
        inputPill.layer.cornerRadius = 18
        inputPlaceholder.text = .inputPlaceholder
        inputPlaceholder.isUserInteractionEnabled = false
    }

    private func setupBindings() {
        switch role {
        case .host:
            hostCoMicButton.onTap = { [weak self] in self?.showCoMic() }
            hostMuteButton.onTap = { [weak self] in
                guard let self else { return }
                self.livingActions.toggleMute()
                self.syncMuteIcon()
            }
            hostVoiceButton.onTap = { [weak self] in
                guard let self else { return }
                self.tapVoiceChanger()
            }
            hostMoreButton.onTap = { [weak self] in self?.showHostTools() }
            seatStore.coGuest.changes.sink { [weak self] in
                guard let self else { return }
                self.hostCoMicButton.setBadgeVisible(
                    !CoGuestStore.create(liveID: self.liveID).state.value.applicants.isEmpty)
            }.store(in: &cancellables)
            seatStore.changes.sink { [weak self] in self?.syncMuteIcon() }.store(in: &cancellables)
            syncMuteIcon()
        case .audience:
            inputPill.addTarget(self, action: #selector(tapInput), for: .touchUpInside)
            audienceVoiceButton.onTap = { [weak self] in self?.onVoiceChanger?() }
            audienceCoMicButton.onTap = { [weak self] in self?.showCoMic() }
            audienceGiftButton.onTap = { [weak self] in self?.onGift?() }
            audienceMoreButton.onTap = { [weak self] in
                guard let self else { return }
                self.onAudienceMore?()
            }
            seatStore.coGuest.changes.map { [weak seatStore] in seatStore?.coGuest.isOnSeat == true }.removeDuplicates()
                .sink { [weak self] _ in
                    guard let self else { return }
                    self.syncAudienceCoMic()
                }.store(in: &cancellables)
            syncAudienceCoMic()
        }

        let voiceStore = VoiceChangerStore.shared
        voiceStore.changes.map { [weak voiceStore] in voiceStore?.applied ?? .original }.prepend(voiceStore.applied)
            .removeDuplicates().sink { [weak self] applied in
                guard let self else { return }
                self.syncVoiceButton(applied)
            }.store(in: &cancellables)
    }

    private func syncVoiceButton(_ applied: AppliedVoice) {
        switch role {
        case .host:
            if applied.isOriginal {
                hostVoiceButton.showDefault()
            } else {
                hostVoiceButton.showVoice(
                    image: voiceChangerThumbImage(for: applied), tint: voiceChangerTint(for: applied))
            }
        case .audience:
            audienceVoiceButton.setVoice(
                applied.isOriginal ? nil : voiceChangerThumbImage(for: applied), tint: voiceChangerTint(for: applied))
        }
    }

    private func syncMuteIcon() {
        guard role == .host else { return }
        let muted = livingActions.isMuted()
        hostMuteButton.setImage(named: muted ? .micOff : .micOn)
        hostMuteButton.setTitle(muted ? .unmute : .mute)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard let window else {
            panels.forEach { $0.removeFromSuperview() }
            return
        }
        panels.forEach { panel in
            panel.inheritRoomTheme(from: self)
            guard panel.superview !== window else { return }
            panel.removeFromSuperview()
            window.addSubview(panel)
            panel.snp.remakeConstraints { make in make.edges.equalToSuperview() }
        }
    }

    private var panels: [BottomSheetView] { role == .host ? [coGuestManagePanel, morePanel] : [] }

    func setCommentBanned(_ banned: Bool) { inputPill.alpha = banned ? 0.5 : 1 }

    /// 魔音卡倒计时：主播变声按钮外圈显示剩余进度，生效期间不打开变声面板。
    func setCardCountdown(left: Int, total: Int) {
        guard role == .host else { return }
        isCardActive = left > 0
        hostVoiceButton.setCardCountdown(left: left, total: total)
    }

    private func tapVoiceChanger() {
        guard !isCardActive || VoiceChangerAIEngine.unsupported else {
            LiveToast.show(
                LiveKitResources.localizedString("tuilivekit.voicelounge.card.voice_change_blocked"), duration: 3,
                in: window?.windowScene)
            return
        }
        hostVoiceButton.setBadgeVisible(false)
        onVoiceChanger?()
    }

    private func showCoMic() {
        switch role {
        case .host: coGuestManagePanel.show()
        case .audience: onApplication?(-1)
        }
    }

    private func syncAudienceCoMic() {
        guard role == .audience else { return }
        let onSeat = seatStore.coGuest.isOnSeat
        audienceCoMicButton.setLeaveBadgeVisible(onSeat)
        audienceVoiceButton.isHidden = !onSeat
        let leftSeat = audienceWasOnSeat && !onSeat
        audienceWasOnSeat = onSeat
        if leftSeat {
            // 下麦：收起面板并恢复原声，避免下次上麦带着旧变声推流。
            onAudienceLeftSeat?()
            VoiceLoungeVoiceTuner.shared.clearCustom()
            VoiceChangerStore.shared.endVoiceSession()
        }
    }

    private func showHostTools() { morePanel.show() }
}

extension VoiceLoungeBottomBar { @objc private func tapInput() { onComment?() } }

private final class BottomBarButton: UIControl {
    enum Icon { case coMic }

    var onTap: (() -> Void)?

    private let iconImageView = UIImageView()
    private let titleLabel = LiveText(.control, tone: .secondary, alignment: .center)
    private let badgeView = UIView()

    init(icon: Icon, titleKey: String) {
        super.init(frame: .zero)

        iconImageView.contentMode = .scaleAspectFit
        iconImageView.isUserInteractionEnabled = false
        addSubview(iconImageView)

        badgeView.backgroundColor = VoiceLoungeColor.rose
        badgeView.layer.cornerRadius = 4
        badgeView.isHidden = true
        badgeView.isUserInteractionEnabled = false
        addSubview(badgeView)

        iconImageView.image = LiveKitResources.image(named: .coMicIcon)

        titleLabel.text = LiveKitResources.localizedString(titleKey)
        titleLabel.applyBottomBarShadow()
        titleLabel.isUserInteractionEnabled = false
        addSubview(titleLabel)

        snp.makeConstraints { make in
            make.width.equalTo(46)
            make.height.equalTo(46)
        }
        iconImageView.snp.makeConstraints { make in
            make.centerY.equalTo(snp.top).offset(13.5)
            make.centerX.equalToSuperview()
            make.size.equalTo(28)
        }
        titleLabel.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview()
            make.top.equalToSuperview().offset(30)
            make.height.equalTo(16)
        }
        badgeView.snp.makeConstraints { make in
            make.size.equalTo(8)
            make.centerX.equalTo(iconImageView.snp.trailing).offset(-2)
            make.centerY.equalTo(iconImageView.snp.top).offset(5)
        }
        addTarget(self, action: #selector(tap), for: .touchUpInside)
    }

    func setBadgeVisible(_ visible: Bool) { badgeView.isHidden = !visible }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    @objc private func tap() { onTap?() }
}

private final class BottomBarCircleButton: UIControl {
    enum Icon { case voiceChanger, coMic, gift, more }

    var onTap: (() -> Void)?

    private static let voiceIconSize: CGFloat = 22

    private let icon: Icon
    private let iconView = UIImageView()
    private let waveGlyph = GradientGlyphView(path: GradientGlyphView.soundWavePath, lineWidth: 2.2)
    private let voiceAvatar = UIImageView()
    private lazy var leaveBadge = UIImageView(
        image: LiveKitResources.image(named: "livekit_voicelounge_audience_co_mic_badge"))
    private lazy var moreGlyph = GradientImageView(imageName: "livekit_living_more")

    init(icon: Icon) {
        self.icon = icon
        super.init(frame: .zero)
        setupViews()
        setupConstraints()
        setupStyles()
        setupBindings()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setLeaveBadgeVisible(_ visible: Bool) { leaveBadge.isHidden = !visible }

    /// 变声按钮：已应用声音时显示其圆形头像，原声时显示渐变声波。
    func setVoice(_ image: UIImage?, tint: UIColor) {
        guard icon == .voiceChanger else { return }
        voiceAvatar.image = image
        voiceAvatar.backgroundColor = tint.withAlphaComponent(0.4)
        voiceAvatar.layer.borderColor = tint.cgColor
        voiceAvatar.isHidden = image == nil
        waveGlyph.isHidden = image != nil
    }

    private var glyph: (view: UIView, size: CGFloat) {
        switch icon {
        case .voiceChanger: return (waveGlyph, Self.voiceIconSize)
        case .coMic: return (iconView, 24)
        case .gift: return (iconView, 30)
        case .more: return (moreGlyph, 27)
        }
    }

    private func setupViews() {
        addSubview(glyph.view)
        if icon == .voiceChanger { addSubview(voiceAvatar) }
        if icon == .coMic { addSubview(leaveBadge) }
    }

    private func setupConstraints() {
        let glyph = self.glyph
        glyph.view.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.size.equalTo(glyph.size)
        }
        if icon == .voiceChanger { voiceAvatar.snp.makeConstraints { $0.edges.equalToSuperview() } }
        if icon == .coMic { leaveBadge.snp.makeConstraints { $0.edges.equalTo(iconView) } }
    }

    private func setupStyles() {
        backgroundColor = BottomBarStyle.circleBackground
        layer.borderWidth = 1
        layer.borderColor = BottomBarStyle.circleBorder.cgColor
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.28
        layer.shadowOffset = CGSize(width: 0, height: 8)
        layer.shadowRadius = 12
        clipsToBounds = false
        iconView.contentMode = .scaleAspectFit
        iconView.isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityTraits = .button
        switch icon {
        case .voiceChanger:
            accessibilityLabel = .voiceChanger
            voiceAvatar.contentMode = .scaleAspectFill
            voiceAvatar.clipsToBounds = true
            voiceAvatar.layer.borderWidth = 1.4
            voiceAvatar.isHidden = true
            voiceAvatar.isUserInteractionEnabled = false
        case .coMic:
            accessibilityLabel = LiveKitResources.localizedString("tuilivekit.voiceroom.room.comic")
            iconView.image = LiveKitResources.image(named: "livekit_voicelounge_audience_co_mic")
            leaveBadge.isUserInteractionEnabled = false
            setLeaveBadgeVisible(false)
        case .gift:
            accessibilityLabel = LiveKitResources.localizedString("tuilivekit.voiceroom.room.gift")
            iconView.image = LiveKitResources.image(named: VoiceLoungeBottomBar.giftIconName)
            iconView.layer.shadowColor = BottomBarStyle.giftGlow.cgColor
            iconView.layer.shadowOpacity = 0.42
            iconView.layer.shadowOffset = CGSize(width: 0, height: 3)
            iconView.layer.shadowRadius = 3
        case .more: accessibilityLabel = .more
        }
    }

    private func setupBindings() { addTarget(self, action: #selector(tap), for: .touchUpInside) }

    override var isHighlighted: Bool {
        didSet { transform = isHighlighted ? CGAffineTransform(scaleX: 0.92, y: 0.92) : .identity }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.width / 2
        voiceAvatar.layer.cornerRadius = bounds.width / 2
    }

    @objc private func tap() { onTap?() }
}

private final class BottomBarActionButton: UIControl {
    var onTap: (() -> Void)?

    private static let iconCenterY: CGFloat = 13.5
    private let iconView = UIImageView()
    private let titleLabel = LiveText(.control, tone: .secondary, alignment: .center)
    private let renderingMode: UIImage.RenderingMode?

    static func fittingWidth(for title: String) -> CGFloat {
        let label = LiveText(.control, tone: .secondary, alignment: .center)
        label.text = title
        return max(34, ceil(label.intrinsicContentSize.width))
    }

    init(
        imageName: String, iconSize: CGFloat, iconCenterOffset: CGFloat = 0, title: String,
        renderingMode: UIImage.RenderingMode? = nil
    ) {
        self.renderingMode = renderingMode
        super.init(frame: .zero)
        iconView.contentMode = .scaleAspectFit
        iconView.isUserInteractionEnabled = false
        addSubview(iconView)

        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.67
        titleLabel.applyBottomBarShadow()
        titleLabel.isUserInteractionEnabled = false
        addSubview(titleLabel)

        snp.makeConstraints { make in
            make.width.greaterThanOrEqualTo(34)
            make.height.equalTo(46)
        }
        iconView.snp.makeConstraints { make in
            make.centerY.equalTo(snp.top).offset(Self.iconCenterY + iconCenterOffset)
            make.centerX.equalToSuperview()
            make.size.equalTo(iconSize)
        }
        titleLabel.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview()
            make.top.equalToSuperview().offset(30)
            make.height.equalTo(16)
        }
        isAccessibilityElement = true
        accessibilityTraits = .button
        setImage(named: imageName)
        setTitle(title)
        addTarget(self, action: #selector(tap), for: .touchUpInside)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setImage(named name: String) {
        let image = LiveKitResources.image(named: name)
        iconView.image = renderingMode.flatMap { image?.withRenderingMode($0) } ?? image
    }

    func setTitle(_ title: String) {
        titleLabel.text = title
        accessibilityLabel = title
    }

    @objc private func tap() { onTap?() }
}

/// Host "变声" entry: a gradient sound-wave glyph with a "new" red dot.
/// Matches `BottomBarActionButton` metrics so it aligns in the host action row.
private final class VoiceChangerBarButton: UIControl {
    var onTap: (() -> Void)?

    private static let iconCenterY: CGFloat = 13.5
    private let glyph = GradientGlyphView(path: GradientGlyphView.soundWavePath, lineWidth: 2.2)
    private let avatarView = UIImageView()
    private let titleLabel = LiveText(.control, tone: .secondary, alignment: .center)
    private let badge = UIView()
    private let cardTrack = CAShapeLayer()
    private let cardArc = CAShapeLayer()

    init(title: String) {
        super.init(frame: .zero)
        addSubview(glyph)

        avatarView.contentMode = .scaleAspectFill
        avatarView.clipsToBounds = true
        avatarView.layer.cornerRadius = 13
        avatarView.layer.borderWidth = 1.4
        avatarView.isHidden = true
        avatarView.isUserInteractionEnabled = false
        addSubview(avatarView)

        for ring in [cardTrack, cardArc] {
            ring.fillColor = UIColor.clear.cgColor
            ring.lineWidth = 2
            ring.lineCap = .round
            ring.isHidden = true
            layer.addSublayer(ring)
        }
        cardTrack.strokeColor = UIColor(red: 1, green: 0.84, blue: 0.44, alpha: 0.22).cgColor
        cardArc.strokeColor = UIColor(red: 1, green: 0.84, blue: 0.44, alpha: 1).cgColor
        cardArc.shadowColor = UIColor(red: 1, green: 0.75, blue: 0.31, alpha: 1).cgColor
        cardArc.shadowOpacity = 0.6
        cardArc.shadowRadius = 3
        cardArc.shadowOffset = .zero

        badge.backgroundColor = VoiceLoungeColor.rose
        badge.layer.cornerRadius = 3.5
        badge.isUserInteractionEnabled = false
        addSubview(badge)

        titleLabel.text = title
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.67
        titleLabel.applyBottomBarShadow()
        titleLabel.isUserInteractionEnabled = false
        addSubview(titleLabel)

        snp.makeConstraints { make in
            make.width.greaterThanOrEqualTo(34)
            make.height.equalTo(46)
        }
        glyph.snp.makeConstraints { make in
            make.centerY.equalTo(snp.top).offset(Self.iconCenterY)
            make.centerX.equalToSuperview()
            make.size.equalTo(26)
        }
        avatarView.snp.makeConstraints { make in
            make.center.equalTo(glyph)
            make.size.equalTo(26)
        }
        badge.snp.makeConstraints { make in
            make.size.equalTo(7)
            make.centerX.equalTo(glyph.snp.trailing).offset(-2)
            make.centerY.equalTo(glyph.snp.top).offset(3)
        }
        titleLabel.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview()
            make.top.equalToSuperview().offset(30)
            make.height.equalTo(16)
        }
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = title
        addTarget(self, action: #selector(tap), for: .touchUpInside)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setBadgeVisible(_ visible: Bool) { badge.isHidden = !visible }

    /// Applied a voice → swap the sound-wave glyph for the voice's round avatar.
    func showVoice(image: UIImage?, tint: UIColor) {
        avatarView.image = image
        avatarView.backgroundColor = tint.withAlphaComponent(0.4)
        avatarView.layer.borderColor = tint.cgColor
        avatarView.isHidden = false
        glyph.isHidden = true
        applyVoiceBorder()
        setBadgeVisible(false)
    }

    private var cardActive = false
    private var cardLeft = -1
    private var cardTotal = -1

    /// 魔音卡倒计时期间只保留金色外圈，头像自身的变声描边先收起。
    private func applyVoiceBorder() { avatarView.layer.borderWidth = cardActive ? 0 : 1.4 }

    /// 魔音卡进度外圈：按剩余秒数连续转动，0 时隐藏。
    func setCardCountdown(left: Int, total: Int) {
        guard left != cardLeft || total != cardTotal else { return }
        cardLeft = left
        cardTotal = total
        cardActive = total > 0 && left > 0
        cardTrack.isHidden = !cardActive
        cardArc.isHidden = !cardActive
        cardArc.animateCardCountdown(left: left, total: total)
        applyVoiceBorder()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let center = CGPoint(x: bounds.midX, y: Self.iconCenterY)
        let path = UIBezierPath(
            arcCenter: center, radius: 16, startAngle: -.pi / 2, endAngle: .pi * 1.5, clockwise: true)
        cardTrack.path = path.cgPath
        cardArc.path = path.cgPath
    }

    /// Restored to original → show the default gradient sound-wave glyph.
    func showDefault() {
        avatarView.isHidden = true
        avatarView.image = nil
        glyph.isHidden = false
    }

    private var normalAlpha: CGFloat = 1

    func setVoiceUnsupported(_ unsupported: Bool) {
        normalAlpha = unsupported ? 0.45 : 1
        alpha = normalAlpha
    }

    override var isHighlighted: Bool { didSet { alpha = isHighlighted ? normalAlpha * 0.65 : normalAlpha } }

    @objc private func tap() { onTap?() }
}

private extension UILabel {
    func applyBottomBarShadow() {
        layer.shadowColor = UIColor.black.withAlphaComponent(0.35).cgColor
        layer.shadowOffset = CGSize(width: 0, height: 1)
        layer.shadowRadius = 2
        layer.shadowOpacity = 1
    }
}

final class GradientGlyphView: UIView {
    private let path: UIBezierPath
    private let lineWidth: CGFloat
    private let gradientLayer = CAGradientLayer()
    private let maskLayer = CAShapeLayer()

    init(path: UIBezierPath, lineWidth: CGFloat) {
        self.path = path
        self.lineWidth = lineWidth
        super.init(frame: .zero)
        setupViews()
        setupStyles()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func setupViews() {
        gradientLayer.mask = maskLayer
        layer.addSublayer(gradientLayer)
    }

    private func setupStyles() {
        isUserInteractionEnabled = false
        gradientLayer.colors = BottomBarStyle.glyphGradient.map(\.cgColor)
        gradientLayer.locations = [0, 0.48, 1]
        gradientLayer.startPoint = .zero
        gradientLayer.endPoint = CGPoint(x: 1, y: 1)
        maskLayer.fillColor = UIColor.clear.cgColor
        maskLayer.strokeColor = UIColor.black.cgColor
        maskLayer.lineCap = .round
        maskLayer.lineJoin = .round
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = bounds.width / 24
        let scaled = path.copy() as? UIBezierPath ?? UIBezierPath()
        scaled.apply(CGAffineTransform(scaleX: scale, y: scale))
        gradientLayer.frame = bounds
        maskLayer.frame = bounds
        maskLayer.lineWidth = lineWidth * scale
        maskLayer.path = scaled.cgPath
    }

    func setColors(_ colors: [UIColor]) { gradientLayer.colors = colors.map(\.cgColor) }

    static var soundWavePath: UIBezierPath {
        let path = UIBezierPath()
        let bars: [(x: CGFloat, half: CGFloat)] = [(4, 3.5), (8, 6.5), (12, 9.5), (16, 6.5), (20, 3.5)]
        bars.forEach { bar in
            path.move(to: CGPoint(x: bar.x, y: 12 - bar.half))
            path.addLine(to: CGPoint(x: bar.x, y: 12 + bar.half))
        }
        return path
    }
}

private final class GradientImageView: UIView {
    private let gradientLayer = CAGradientLayer()
    private let maskLayer = CALayer()

    init(imageName: String) {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        gradientLayer.colors = BottomBarStyle.glyphGradient.map(\.cgColor)
        gradientLayer.locations = [0, 0.48, 1]
        gradientLayer.startPoint = .zero
        gradientLayer.endPoint = CGPoint(x: 1, y: 1)
        maskLayer.contentsGravity = .resizeAspect
        gradientLayer.mask = maskLayer
        layer.addSublayer(gradientLayer)
        setImage(named: imageName)
    }

    func setImage(named imageName: String) { maskLayer.contents = LiveKitResources.image(named: imageName)?.cgImage }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        gradientLayer.frame = bounds
        maskLayer.frame = bounds
    }
}

private enum BottomBarStyle {
    static let horizontalInset: CGFloat = 12
    static let buttonSize: CGFloat = 36
    static let buttonSpacing: CGFloat = 8
    static let inputGap: CGFloat = 10
    static let circleBackground = UIColor(red: 10 / 255, green: 10 / 255, blue: 15 / 255, alpha: 0.34)
    static let circleBorder = UIColor.white.withAlphaComponent(0.08)
    static let giftGlow = UIColor(red: 1, green: 20 / 255, blue: 139 / 255, alpha: 1)
    static let glyphGradient: [UIColor] = [
        UIColor(red: 1, green: 122 / 255, blue: 198 / 255, alpha: 1),
        UIColor(red: 192 / 255, green: 101 / 255, blue: 240 / 255, alpha: 1),
        UIColor(red: 77 / 255, green: 212 / 255, blue: 243 / 255, alpha: 1),
    ]
}

private extension String {
    static let coMicIcon = "livekit_voiceroom_comic"
    static let micOn = "livekit_voicelounge_bar_mic"
    static let micOff = "livekit_voicelounge_bar_muted"

    static var mute: String { LiveKitResources.localizedString("tuilivekit.voiceroom.living.mute") }
    static var unmute: String { LiveKitResources.localizedString("tuilivekit.voiceroom.living.unmute") }
    static var voiceChanger: String { LiveKitResources.localizedString("tuilivekit.voiceroom.voice.title") }
    static var more: String { LiveKitResources.localizedString("tuilivekit.voiceroom.room.more") }

    static var inputPlaceholder: String {
        LiveKitResources.localizedString("tuilivekit.voiceroom.room.input_placeholder")
    }
}
