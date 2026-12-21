import AtomicXCore
import SnapKit
import UIKit

/// 魔音卡送出特效（设计稿 4 / 7）：全屏不拦截触摸，居中卡面 + 两行说明。
///
/// - 立即生效：光晕 + 向外扩散的圆环；主播看到「你的声音变成」，其他人看到「主播的声音变成」；
/// - 排队：同一套圆环与光晕，只把配色换成金色，文案为「排队中」与预计等待时间；
/// - 配色按角色会员档位：免费角色（撒娇女）紫色，会员角色（男主播、霸道总裁等）金色。
/// 新的送出会直接替换正在播放的特效。
final class VoiceLoungeCardEffectView: UIView {
    private static let cardSize = CGSize(width: 150, height: 200)
    private static let gold = [
        UIColor(red: 1, green: 0.886, blue: 0.631, alpha: 1), UIColor(red: 0.941, green: 0.749, blue: 0.416, alpha: 1),
    ]
    private static let purple = UIColor(red: 0.61, green: 0.42, blue: 1, alpha: 1)
    private static let goldMain = UIColor(red: 1, green: 0.82, blue: 0.36, alpha: 1)

    private let glowLayer = CAGradientLayer()
    private var ringLayers: [CAShapeLayer] = []

    private let column = UIView()
    private let senderPill = UIView()
    private let senderInitial = UILabel()
    private let senderLabel = UILabel()
    private let cardView = UIView()
    private let portrait = UIImageView()
    private let scrim = CAGradientLayer()
    private let tagPill = CardTagPill()
    private let nameLabel = UILabel()
    private let perLabel = UILabel()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()

    private var hideWorkItem: DispatchWorkItem?
    private var revision = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isHidden = true
        setupViews()
        setupConstraints()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func setupViews() {
        glowLayer.type = .radial
        glowLayer.startPoint = CGPoint(x: 0.5, y: 0.5)
        glowLayer.endPoint = CGPoint(x: 1, y: 1)
        glowLayer.locations = [0, 0.45, 1]
        layer.addSublayer(glowLayer)

        for _ in 0..<3 {
            let ring = CAShapeLayer()
            ring.fillColor = UIColor.clear.cgColor
            ring.lineWidth = 1.5
            layer.addSublayer(ring)
            ringLayers.append(ring)
        }

        addSubview(column)

        senderPill.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        senderPill.layer.cornerRadius = 14
        column.addSubview(senderPill)
        senderInitial.font = .boldSystemFont(ofSize: 11)
        senderInitial.textColor = .white
        senderInitial.textAlignment = .center
        senderInitial.backgroundColor = UIColor(red: 0.96, green: 0.65, blue: 0.35, alpha: 1)
        senderInitial.layer.cornerRadius = 10
        senderInitial.clipsToBounds = true
        senderPill.addSubview(senderInitial)
        senderLabel.font = .boldSystemFont(ofSize: 12)
        senderLabel.textColor = .white
        senderPill.addSubview(senderLabel)

        cardView.layer.cornerRadius = 16
        cardView.clipsToBounds = true
        cardView.layer.borderWidth = 2.5
        column.addSubview(cardView)
        portrait.contentMode = .scaleAspectFill
        portrait.clipsToBounds = true
        cardView.addSubview(portrait)
        scrim.colors = [UIColor.clear.cgColor, UIColor.black.withAlphaComponent(0.75).cgColor]
        cardView.layer.addSublayer(scrim)

        cardView.addSubview(tagPill)

        nameLabel.font = .boldSystemFont(ofSize: 22)
        nameLabel.textColor = .white
        cardView.addSubview(nameLabel)
        perLabel.font = .systemFont(ofSize: 10)
        perLabel.textColor = UIColor.white.withAlphaComponent(0.8)
        cardView.addSubview(perLabel)

        titleLabel.font = .boldSystemFont(ofSize: 17)
        titleLabel.textAlignment = .center
        column.addSubview(titleLabel)
        subtitleLabel.font = .systemFont(ofSize: 12)
        subtitleLabel.textColor = UIColor.white.withAlphaComponent(0.7)
        subtitleLabel.textAlignment = .center
        column.addSubview(subtitleLabel)
    }

    private func setupConstraints() {
        column.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(24)
            make.centerY.equalToSuperview()
        }
        senderPill.snp.makeConstraints { make in
            make.top.centerX.equalToSuperview()
            make.height.equalTo(28)
        }
        senderInitial.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(4)
            make.centerY.equalToSuperview()
            make.size.equalTo(20)
        }
        senderLabel.snp.makeConstraints { make in
            make.leading.equalTo(senderInitial.snp.trailing).offset(6)
            make.trailing.equalToSuperview().offset(-12)
            make.centerY.equalToSuperview()
        }
        cardView.snp.makeConstraints { make in
            make.top.equalTo(senderPill.snp.bottom).offset(14)
            make.centerX.equalToSuperview()
            make.size.equalTo(Self.cardSize)
        }
        portrait.snp.makeConstraints { $0.edges.equalToSuperview() }
        tagPill.snp.makeConstraints { make in make.leading.top.equalToSuperview().offset(10) }
        perLabel.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(12)
            make.bottom.equalToSuperview().offset(-10)
        }
        nameLabel.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(12)
            make.trailing.lessThanOrEqualToSuperview().offset(-12)
            make.bottom.equalTo(perLabel.snp.top).offset(-4)
        }
        titleLabel.snp.makeConstraints { make in
            make.top.equalTo(cardView.snp.bottom).offset(14)
            make.leading.trailing.equalToSuperview()
        }
        subtitleLabel.snp.makeConstraints { make in
            make.top.equalTo(titleLabel.snp.bottom).offset(6)
            make.leading.trailing.bottom.equalToSuperview()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let center = cardCenter()
        let reach = max(bounds.width, bounds.height) * 0.62
        let square = CGRect(x: center.x - reach, y: center.y - reach, width: reach * 2, height: reach * 2)
        glowLayer.frame = square
        let base = Self.cardSize.height * 0.62
        for ring in ringLayers {
            ring.bounds = CGRect(x: 0, y: 0, width: base * 2, height: base * 2)
            ring.position = center
            ring.path = UIBezierPath(ovalIn: ring.bounds).cgPath
        }
        scrim.frame = CGRect(x: 0, y: Self.cardSize.height - 90, width: Self.cardSize.width, height: 90)
        CATransaction.commit()
    }

    /// 卡面中心：发送人胶囊 28 + 间距 14 + 半张卡，避免在布局过程中读取子视图未定的 frame。
    private func cardCenter() -> CGPoint {
        CGPoint(x: column.frame.midX, y: column.frame.minY + 28 + 14 + Self.cardSize.height / 2)
    }

    /// 播放一次特效。`isHost` 决定「你的声音」还是「主播的声音」，`isSelfSender` 决定「你 送出了」还是「X 送出」。
    func show(_ event: VoiceLoungeCardStore.Event, isHost: Bool, isSelfSender: Bool) {
        guard let sender = event.sender, AIVoice.catalog.indices.contains(event.card.roleIndex) else { return }
        let voice = AIVoice.catalog[event.card.roleIndex]
        let queued = event.queued
        let tagText = LiveKitResources.localizedString(
            event.card.premium ? "tuilivekit.voicelounge.card.tag_premium" : "tuilivekit.voicelounge.card.tag")
        let senderName = sender.userName.isEmpty ? sender.userID : sender.userName
        senderInitial.text = String(senderName.prefix(1))
        senderLabel.text =
            isSelfSender
            ? LiveKitResources.localizedFormat("tuilivekit.voicelounge.card.effect_sender_self", tagText)
            : LiveKitResources.localizedFormat("tuilivekit.voicelounge.card.effect_sender", senderName, tagText)
        tagPill.set(text: tagText, premium: event.card.premium)
        portrait.image = LiveKitResources.image(named: voice.coverName)
        nameLabel.text = voice.name
        perLabel.text = voice.timbre
        cardView.layer.borderColor = (voice.access == .member ? Self.goldMain : UIColor.white).cgColor
        if queued {
            titleLabel.text = LiveKitResources.localizedFormat("tuilivekit.voicelounge.card.queue", voice.name)
            titleLabel.textColor = voice.access == .member ? Self.gold[0] : Self.purple
            subtitleLabel.text = LiveKitResources.localizedFormat(
                isHost ? "tuilivekit.voicelounge.card.queue_self" : "tuilivekit.voicelounge.card.queue_others",
                event.position, event.waitSeconds)
        } else {
            titleLabel.text = LiveKitResources.localizedFormat(
                isHost ? "tuilivekit.voicelounge.card.effect_self" : "tuilivekit.voicelounge.card.effect_others",
                voice.name)
            titleLabel.textColor = .white
            subtitleLabel.text = LiveKitResources.localizedFormat(
                isHost
                    ? "tuilivekit.voicelounge.card.effect_tip_self" : "tuilivekit.voicelounge.card.effect_tip_others",
                AIVoice.cardSeconds)
        }
        let main = voice.access == .member ? Self.goldMain : Self.purple
        glowLayer.colors = [
            main.withAlphaComponent(0.75).cgColor, main.withAlphaComponent(0.32).cgColor, UIColor.clear.cgColor,
        ]
        ringLayers.forEach { $0.strokeColor = main.withAlphaComponent(0.55).cgColor }
        play()
    }

    func hide() {
        revision += 1
        hideWorkItem?.cancel()
        hideWorkItem = nil
        layer.removeAllAnimations()
        ringLayers.forEach { $0.removeAllAnimations() }
        cardView.layer.removeAllAnimations()
        alpha = 1
        isHidden = true
    }

    private func play() {
        hide()
        revision += 1
        let revision = self.revision
        isHidden = false
        alpha = 0
        setNeedsLayout()
        layoutIfNeeded()
        UIView.animate(withDuration: 0.26) { self.alpha = 1 }
        cardView.transform = CGAffineTransform(scaleX: 0.7, y: 0.7)
        UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.6, initialSpringVelocity: 0, options: [])
        { self.cardView.transform = .identity }

        for (index, ring) in ringLayers.enumerated() {
            let scale = CABasicAnimation(keyPath: "transform.scale")
            scale.fromValue = 1
            scale.toValue = 1.9
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 1
            fade.toValue = 0
            let group = CAAnimationGroup()
            group.animations = [scale, fade]
            group.duration = 2.4
            group.repeatCount = .infinity
            group.timeOffset = 2.4 * Double(index) / 3
            ring.add(group, forKey: "pulse")
        }

        let work = DispatchWorkItem { [weak self] in
            guard let self, self.revision == revision else { return }
            UIView.animate(withDuration: 0.26, animations: { self.alpha = 0 }) { _ in
                guard self.revision == revision else { return }
                self.hide()
            }
        }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.8, execute: work)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { hide() }
    }
}

/// 卡面左上角的档位胶囊：魔音卡为金橙渐变；至尊卡换浅金渐变并在文字前加皇冠（交互原型 `.vm-fxtag`）。
/// 渐变层放在独立的容器视图里并随容器自身布局：UILabel 的子图层会盖住文字，外层布局时胶囊尺寸也尚未确定。
private final class CardTagPill: UIView {
    private static let standard = [
        UIColor(red: 1, green: 0.878, blue: 0.541, alpha: 1), UIColor(red: 0.961, green: 0.647, blue: 0.141, alpha: 1),
    ]
    private static let premium = [
        UIColor(red: 1, green: 0.945, blue: 0.788, alpha: 1), UIColor(red: 0.961, green: 0.757, blue: 0.353, alpha: 1),
    ]

    private let gradient = CAGradientLayer()
    private let crown = UIImageView(
        image: VoiceChangerStyle.crownImage(pointSize: 14, color: VoiceChangerStyle.crownInk))
    private let label = UILabel()
    private let stack = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        gradient.startPoint = CGPoint(x: 0, y: 0.5)
        gradient.endPoint = CGPoint(x: 1, y: 0.5)
        layer.addSublayer(gradient)
        layer.cornerRadius = 9
        layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMaxXMaxYCorner]
        clipsToBounds = true
        crown.contentMode = .scaleAspectFit
        label.textColor = UIColor(red: 0.29, green: 0.16, blue: 0, alpha: 1)
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 3
        stack.addArrangedSubview(crown)
        stack.addArrangedSubview(label)
        addSubview(stack)
        crown.snp.makeConstraints { make in make.size.equalTo(14) }
        stack.snp.makeConstraints { make in
            make.top.bottom.equalToSuperview().inset(2)
            make.leading.trailing.equalToSuperview().inset(8)
        }
        set(text: "", premium: false)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func set(text: String, premium: Bool) {
        label.text = text
        label.font = .systemFont(ofSize: premium ? 11 : 10, weight: .heavy)
        crown.isHidden = !premium
        gradient.colors = (premium ? Self.premium : Self.standard).map(\.cgColor)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        gradient.frame = bounds
        CATransaction.commit()
    }
}
