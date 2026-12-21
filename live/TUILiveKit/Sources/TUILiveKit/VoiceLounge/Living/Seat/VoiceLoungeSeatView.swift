import Kingfisher
import SnapKit
import UIKit

final class VoiceLoungeSeatView: UIControl {
    var onTap: ((Int) -> Void)?

    static func height(avatarSize: CGFloat, nameGap: CGFloat = defaultNameGap) -> CGFloat {
        avatarSize + 8 + nameGap + nameHeight
    }
    static let defaultNameGap: CGFloat = 2
    private static let nameHeight: CGFloat = 17

    var avatarAnchor: ConstraintItem { avatarContainer.snp.center }

    private let ringView = UIView()
    private let waveRings = [CAShapeLayer(), CAShapeLayer()]
    private let avatarContainer = UIView()
    private let avatarImageView = UIImageView()
    private let emptyRing = UIView()
    private let dashLayer = CAShapeLayer()
    private let micIconView = UIImageView()
    private let lockIconView = UIImageView()
    private let nameLabel = LiveText.voiceLounge(.control, tone: .secondary, alignment: .center)
    private let adminBadge = SeatBadgeLabel()
    /// 变声玩法：主播自己座位名字下方的「变声名」胶囊（粉紫渐变）。
    private let voiceNamePill = VoiceNamePill()

    private let avatarSize: CGFloat
    private let emptyTitle: String
    private let showsName: Bool
    private let nameGap: CGFloat
    private let showsWave: Bool
    private var index = 0
    private var appliedAvatarURL: String?
    private var avatarOverride: UIImage?
    private var lastSeat: VoiceLoungeSeat?
    private let voiceOverrideRing = CAShapeLayer()
    private var voiceOverrideRingColor: UIColor?

    func setVoiceOverrideRingColor(_ color: UIColor) {
        guard voiceOverrideRingColor != color else { return }
        voiceOverrideRingColor = color
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        voiceOverrideRing.strokeColor = color.withAlphaComponent(0.95).cgColor
        voiceOverrideRing.shadowColor = color.cgColor
        CATransaction.commit()
    }

    /// 变声玩法：用角色立绘覆盖头像（nil 恢复真实头像）。
    func setAvatarOverride(_ image: UIImage?) {
        if image == nil, avatarOverride == nil { return }
        avatarOverride = image
        updateVoiceOverrideRing()
        guard lastSeat?.state == .occupied else { return }
        if let image {
            avatarContainer.isHidden = false
            avatarImageView.isHidden = false
            applyAvatarOverride(image)
        } else {
            appliedAvatarURL = nil
            avatarImageView.image = nil
            if let seat = lastSeat { configure(seat: seat) }
        }
    }

    private func applyAvatarOverride(_ image: UIImage) {
        avatarImageView.kf.cancelDownloadTask()
        avatarContainer.backgroundColor = VoiceLoungeSeatStyle.seatBackground
        avatarImageView.image = image
        appliedAvatarURL = nil
    }

    private func updateVoiceOverrideRing() {
        voiceOverrideRing.isHidden = avatarOverride == nil || lastSeat?.state != .occupied
    }

    init(
        avatarSize: CGFloat, emptyTitle: String, showsName: Bool = true, nameGap: CGFloat = defaultNameGap,
        showsWave: Bool = true
    ) {
        self.avatarSize = avatarSize
        self.emptyTitle = emptyTitle
        self.showsName = showsName
        self.nameGap = nameGap
        self.showsWave = showsWave
        super.init(frame: .zero)
        setupViews()
        setupConstraints()
        setupStyles()
        setupBindings()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func setupViews() {
        addSubview(ringView)
        addSubview(emptyRing)
        emptyRing.layer.addSublayer(dashLayer)
        addSubview(avatarContainer)
        avatarContainer.addSubview(avatarImageView)
        emptyRing.addSubview(micIconView)
        emptyRing.addSubview(lockIconView)
        addSubview(nameLabel)
        addSubview(adminBadge)
        addSubview(voiceNamePill)
    }

    private func setupConstraints() {
        ringView.snp.makeConstraints { make in
            make.top.centerX.equalToSuperview()
            make.size.equalTo(avatarSize + 8)
        }
        emptyRing.snp.makeConstraints { make in
            make.center.equalTo(ringView)
            make.size.equalTo(avatarSize)
        }
        avatarContainer.snp.makeConstraints { make in
            make.center.equalTo(ringView)
            make.size.equalTo(avatarSize)
        }
        avatarImageView.snp.makeConstraints { make in make.edges.equalToSuperview() }
        if showsName {
            nameLabel.snp.makeConstraints { make in
                make.top.equalTo(ringView.snp.bottom).offset(nameGap)
                make.leading.trailing.equalToSuperview()
                make.height.equalTo(Self.nameHeight)
                make.bottom.equalToSuperview()
            }
        } else {
            ringView.snp.makeConstraints { $0.bottom.equalToSuperview() }
        }
        adminBadge.snp.makeConstraints { make in
            make.centerX.equalTo(avatarContainer)
            make.centerY.equalTo(avatarContainer.snp.bottom).offset(-1)
            make.height.equalTo(showsName ? 16 : 12)
            make.width.greaterThanOrEqualTo(showsName ? 30 : 24)
        }
        // 变声名胶囊：浮在名字正下方、水平居中；不参与座位高度约束，避免影响麦位排布。
        voiceNamePill.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.top.equalTo((showsName ? nameLabel.snp.bottom : ringView.snp.bottom)).offset(2)
            make.height.equalTo(16)
            make.width.lessThanOrEqualToSuperview()
        }
    }

    private func setupStyles() {
        ringView.isUserInteractionEnabled = false
        waveRings.forEach { ring in
            VoiceLoungeSeatStyle.styleWaveRing(ring)
            ringView.layer.addSublayer(ring)
        }
        // 变声描边：柔光蓝色外圈，贴着头像外沿一圈。初始隐藏。
        voiceOverrideRing.fillColor = UIColor.clear.cgColor
        voiceOverrideRing.lineWidth = 2
        voiceOverrideRing.shadowOpacity = 0.85
        voiceOverrideRing.shadowRadius = 6
        voiceOverrideRing.shadowOffset = .zero
        voiceOverrideRing.isHidden = true
        // avatarContainer 会裁圆角，把 ring 挂在本 view 的 layer 上，避免阴影被裁掉。
        layer.addSublayer(voiceOverrideRing)
        emptyRing.isUserInteractionEnabled = false
        emptyRing.backgroundColor = VoiceLoungeSeatStyle.emptyFill
        dashLayer.fillColor = UIColor.clear.cgColor
        dashLayer.strokeColor = VoiceLoungeSeatStyle.emptyStroke.cgColor
        dashLayer.lineWidth = 1
        dashLayer.lineDashPattern = [3, 3]
        avatarContainer.backgroundColor = VoiceLoungeSeatStyle.seatBackground
        avatarContainer.clipsToBounds = true
        avatarContainer.isUserInteractionEnabled = false
        avatarImageView.contentMode = .scaleAspectFill
        avatarImageView.clipsToBounds = true
        micIconView.image = LiveKitResources.image(named: "livekit_coguest_seat_mic")?.withRenderingMode(
            .alwaysTemplate)
        micIconView.tintColor = VoiceLoungeSeatStyle.emptyStroke
        micIconView.contentMode = .scaleAspectFit
        lockIconView.image = LiveKitResources.image(named: "livekit_voicelounge_empty_seat_lock")?.withRenderingMode(
            .alwaysTemplate)
        lockIconView.tintColor = VoiceLoungeSeatStyle.emptyStroke
        lockIconView.contentMode = .scaleAspectFit
        lockIconView.isHidden = true
        nameLabel.numberOfLines = 1
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.isUserInteractionEnabled = false
        nameLabel.isHidden = !showsName
        adminBadge.insets = UIEdgeInsets(top: 0, left: 6, bottom: 0, right: 6)
        adminBadge.text = .adminBadge
        adminBadge.font = .systemFont(ofSize: showsName ? 10 : 8, weight: .bold)
        adminBadge.textColor = .white
        adminBadge.textAlignment = .center
        adminBadge.backgroundColor = VoiceLoungeSeatStyle.adminBadge
        adminBadge.layer.cornerRadius = showsName ? 7 : 6
        adminBadge.layer.masksToBounds = true
        adminBadge.layer.borderWidth = 1
        adminBadge.layer.borderColor = UIColor.black.withAlphaComponent(0.25).cgColor
        adminBadge.isUserInteractionEnabled = false
        adminBadge.isHidden = true
        voiceNamePill.isUserInteractionEnabled = false
        voiceNamePill.isHidden = true
    }

    /// 变声玩法：设置主播自己座位名字下方的变声名（nil / 空 表示未变声，隐藏胶囊）。
    func setVoiceName(_ name: String?) {
        if let name, !name.isEmpty, lastSeat?.state == .occupied {
            voiceNamePill.setText(name)
            voiceNamePill.isHidden = false
        } else {
            voiceNamePill.isHidden = true
        }
    }

    private func setupBindings() { addTarget(self, action: #selector(handleTap), for: .touchUpInside) }

    override func layoutSubviews() {
        super.layoutSubviews()
        avatarContainer.layer.cornerRadius = avatarSize / 2
        emptyRing.layer.cornerRadius = avatarSize / 2
        // 变声描边：以 avatarContainer 为中心，半径略向外扩 1pt 贴在外沿。
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let overrideRingSide = avatarSize + 2
        let center = avatarContainer.center
        voiceOverrideRing.frame = CGRect(
            x: center.x - overrideRingSide / 2, y: center.y - overrideRingSide / 2, width: overrideRingSide,
            height: overrideRingSide)
        voiceOverrideRing.path = UIBezierPath(ovalIn: voiceOverrideRing.bounds).cgPath
        CATransaction.commit()
        let ringSide = avatarSize + VoiceLoungeSeatStyle.waveRingOffset * 2
        let ringFrame = CGRect(
            x: (ringView.bounds.width - ringSide) / 2, y: (ringView.bounds.height - ringSide) / 2, width: ringSide,
            height: ringSide)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        waveRings.forEach { ring in
            ring.frame = ringFrame
            ring.path = UIBezierPath(ovalIn: ring.bounds).cgPath
        }
        CATransaction.commit()
        dashLayer.frame = emptyRing.bounds
        dashLayer.path = UIBezierPath(ovalIn: emptyRing.bounds.insetBy(dx: 0.5, dy: 0.5)).cgPath
        let box = emptyRing.bounds
        let micSide = avatarSize * 0.5
        micIconView.frame = CGRect(
            x: box.midX - micSide / 2, y: box.midY - micSide / 2, width: micSide, height: micSide)
        lockIconView.frame = box
    }

    func configure(seat: VoiceLoungeSeat) {
        index = seat.index
        lastSeat = seat
        let occupied = seat.state == .occupied
        updateVoiceOverrideRing()
        if !occupied { voiceNamePill.isHidden = true }
        let locked = seat.state == .locked

        avatarContainer.isHidden = !occupied
        emptyRing.isHidden = occupied
        avatarImageView.isHidden = !occupied
        adminBadge.isHidden = !(occupied && seat.isAdmin)
        if let accent = seat.accentColor { adminBadge.backgroundColor = accent }
        micIconView.isHidden = occupied || locked
        lockIconView.isHidden = !locked

        if occupied {
            setName(seat.name, muted: seat.isMuted)
            if let override = avatarOverride { applyAvatarOverride(override) } else { bindAvatar(seat: seat) }
        } else {
            nameLabel.text = locked ? "" : emptyTitle
            avatarImageView.kf.cancelDownloadTask()
            avatarImageView.kf.setImage(with: Optional<URL>.none)
            appliedAvatarURL = nil
        }

        updateRing(showsWave && occupied && !seat.isMuted && seat.isSpeaking ? .speaking : .idle)
    }

    private func bindAvatar(seat: VoiceLoungeSeat) {
        let url = seat.avatarURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard appliedAvatarURL != url else { return }
        appliedAvatarURL = url
        avatarContainer.backgroundColor = VoiceLoungeSeatStyle.seatBackground
        avatarImageView.kf.cancelDownloadTask()
        avatarImageView.kf.setImage(
            with: url.isEmpty ? nil : URL(string: url),
            placeholder: LiveKitResources.image(named: "livekit_livelist_default_avatar"))
    }

    private func setName(_ name: String, muted: Bool) {
        guard muted, let icon = Self.muteIcon, let font = nameLabel.font else {
            nameLabel.text = name
            return
        }
        let side = font.pointSize
        let attachment = NSTextAttachment()
        attachment.image = icon
        attachment.bounds = CGRect(x: 0, y: (font.capHeight - side) / 2, width: side, height: side)
        let text = NSMutableAttributedString(attachment: attachment)
        text.append(NSAttributedString(string: " " + name))
        text.addAttributes(
            [.font: font, .foregroundColor: nameLabel.textColor ?? .white],
            range: NSRange(location: 0, length: text.length))
        nameLabel.attributedText = text
    }

    private static let muteIcon = LiveKitResources.image(named: "livekit_coguest_seat_muted")?.withTintColor(
        UIColor.white.withAlphaComponent(0.7), renderingMode: .alwaysOriginal)

    private enum RingState { case idle, speaking }
    private var ringState: RingState = .idle

    private func updateRing(_ state: RingState) {
        guard state != ringState else { return }
        ringState = state
        if state == .speaking {
            VoiceLoungeSeatStyle.startWave(on: waveRings)
        } else {
            VoiceLoungeSeatStyle.stopWave(on: waveRings)
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, ringState == .speaking else { return }
        let state = ringState
        ringState = .idle
        updateRing(state)
    }

}

extension VoiceLoungeSeatView { @objc private func handleTap() { onTap?(index) } }

enum VoiceLoungeSeatStyle {
    static let seatBackground = VoiceLoungeColor.overlaySoft
    static let emptyStroke = UIColor.white.withAlphaComponent(0.4)
    static let emptyFill = UIColor.white.withAlphaComponent(0.04)
    static let waveRing = UIColor.white.withAlphaComponent(0.8)

    static let waveRingWidth: CGFloat = 2
    static let waveRingOffset: CGFloat = 2
    static let waveMaximumScale: CGFloat = 1.38
    static let waveDuration: CFTimeInterval = 1.4
    static let waveStaticOpacity: CGFloat = 0.58
    static let waveAnimationKey = "VoiceLoungeSpeakingWave"
    static let focusAvatar: CGFloat = 64
    static let guestAvatar: CGFloat = 52
    static let adminBadge = UIColor(red: 0.27, green: 0.55, blue: 1.0, alpha: 0.95)

    static func styleWaveRing(_ ring: CAShapeLayer) {
        ring.fillColor = UIColor.clear.cgColor
        ring.strokeColor = waveRing.cgColor
        ring.lineWidth = waveRingWidth
        ring.opacity = 0
    }

    static func startWave(on rings: [CAShapeLayer]) {
        rings.forEach { ring in
            ring.removeAnimation(forKey: waveAnimationKey)
            ring.opacity = 0
        }
        if UIAccessibility.isReduceMotionEnabled {
            rings.first?.opacity = Float(waveStaticOpacity)
            return
        }
        rings.enumerated().forEach { index, ring in
            let offset = waveDuration / Double(rings.count) * Double(index)
            ring.add(waveAnimation(timeOffset: offset), forKey: waveAnimationKey)
        }
    }

    static func stopWave(on rings: [CAShapeLayer]) {
        rings.forEach { ring in
            ring.removeAnimation(forKey: waveAnimationKey)
            ring.opacity = 0
        }
    }

    private static func waveAnimation(timeOffset: CFTimeInterval) -> CAAnimation {
        let opacity = CAKeyframeAnimation(keyPath: "opacity")
        opacity.values = [0, 0.62, 0.22, 0]
        opacity.keyTimes = [0, 0.14, 0.7, 1]
        let scale = CABasicAnimation(keyPath: "transform.scale")
        scale.fromValue = 1
        scale.toValue = waveMaximumScale
        let group = CAAnimationGroup()
        group.animations = [opacity, scale]
        group.duration = waveDuration
        group.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 0.5, 0.4, 1)
        group.repeatCount = .infinity
        group.timeOffset = timeOffset
        return group
    }
}

private final class SeatBadgeLabel: UILabel {
    var insets = UIEdgeInsets(top: 0, left: 8, bottom: 0, right: 8)

    override func drawText(in rect: CGRect) { super.drawText(in: rect.inset(by: insets)) }

    override func textRect(forBounds bounds: CGRect, limitedToNumberOfLines numberOfLines: Int) -> CGRect {
        super.textRect(forBounds: bounds.inset(by: insets), limitedToNumberOfLines: numberOfLines)
    }

    override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(width: size.width + insets.left + insets.right, height: size.height)
    }
}

/// 变声名胶囊：粉紫渐变底 + 居中白字，宽度自适应文字。
private final class VoiceNamePill: UIView {
    private let gradient = CAGradientLayer()
    private let label = UILabel()
    private let hPadding: CGFloat = 8

    override init(frame: CGRect) {
        super.init(frame: frame)
        // 三段亮粉 → 亮紫，渐变对比更明显、整体更亮。
        gradient.colors = [
            UIColor(red: 1.0, green: 0.62, blue: 0.90, alpha: 1).cgColor,
            UIColor(red: 0.93, green: 0.42, blue: 0.96, alpha: 1).cgColor,
            UIColor(red: 0.46, green: 0.36, blue: 1.0, alpha: 1).cgColor,
        ]
        gradient.locations = [0, 0.5, 1]
        gradient.startPoint = CGPoint(x: 0, y: 0.5)
        gradient.endPoint = CGPoint(x: 1, y: 0.5)
        layer.addSublayer(gradient)
        label.textColor = .white
        label.font = VoiceLoungeFont.scaled(.systemFont(ofSize: 11, weight: .semibold))
        label.textAlignment = .center
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.8
        addSubview(label)
        label.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(hPadding)
            make.top.bottom.equalToSuperview()
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setText(_ text: String) {
        label.text = text
        invalidateIntrinsicContentSize()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        gradient.frame = bounds
        gradient.cornerRadius = bounds.height / 2
    }

    override var intrinsicContentSize: CGSize {
        let size = label.intrinsicContentSize
        return CGSize(width: ceil(size.width) + hPadding * 2, height: 16)
    }
}

private extension String {
    static var adminBadge: String { LiveKitResources.localizedString("tuilivekit.voiceroom.seat.admin_badge") }
}
