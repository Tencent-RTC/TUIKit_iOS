import SnapKit
import UIKit

/// 魔音卡主播浮窗（设计稿 5 / 6）：左侧角色头像，「你现在是「X」」与送礼人，
/// 右侧紫色数字倒计时环（最后 10 秒转橙）和 ×；有排队卡时显示「下一位」，最底部灰色提示。
/// × 将浮窗收起为当前角色和剩余秒数的胶囊，点击胶囊恢复。
final class VoiceLoungeCardOverlay: UIView {
    private let card = UIView()
    private let compactButton = UIButton(type: .custom)
    private let compactAvatar = UIImageView()
    private let compactLabel = UILabel()
    private let avatarView = UIImageView()
    private let titleLabel = UILabel()
    private let fromLabel = UILabel()
    private let countdown = CardCountdownRing()
    private let closeButton = UIButton(type: .custom)
    private let nextRow = UIStackView()
    private let nextAvatar = UIImageView()
    private let nextLabel = UILabel()
    private let hintLabel = UILabel()

    /// 隐藏的 nextRow 仍参与约束，提示行按有无排队卡切换锚点，避免留出空行。
    private var hintBelowHeader: Constraint?
    private var hintBelowNext: Constraint?

    /// 拖动范围（纵向位移），由宿主按头部与底栏位置给出；不设置时不限制。
    var dragRange: (() -> ClosedRange<CGFloat>)?
    private var dragOffset: CGFloat = 0
    private var dragStartOffset: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isHidden = true
        setupViews()
        setupConstraints()
        // 像点赞按钮一样可拖；浮窗是整宽卡片，只开放上下拖动。轻点 × 不触发拖动。
        addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:))))
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func setupViews() {
        card.backgroundColor = UIColor(red: 0.08, green: 0.07, blue: 0.11, alpha: 0.95)
        card.layer.cornerRadius = 18
        card.layer.borderWidth = 1
        card.layer.borderColor = UIColor.white.withAlphaComponent(0.2).cgColor
        addSubview(card)

        compactButton.isHidden = true
        compactButton.backgroundColor = card.backgroundColor
        compactButton.layer.cornerRadius = 16
        compactButton.layer.borderWidth = card.layer.borderWidth
        compactButton.layer.borderColor = card.layer.borderColor
        compactButton.addTarget(self, action: #selector(tapExpand), for: .touchUpInside)
        addSubview(compactButton)
        compactAvatar.contentMode = .scaleAspectFill
        compactAvatar.clipsToBounds = true
        compactAvatar.layer.cornerRadius = 11
        compactLabel.font = .systemFont(ofSize: 12)
        compactLabel.textColor = .white
        compactButton.addSubview(compactAvatar)
        compactButton.addSubview(compactLabel)

        avatarView.contentMode = .scaleAspectFill
        avatarView.clipsToBounds = true
        avatarView.layer.cornerRadius = 18
        avatarView.backgroundColor = UIColor(red: 0.1, green: 0.08, blue: 0.13, alpha: 1)
        card.addSubview(avatarView)

        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.textColor = .white
        card.addSubview(titleLabel)

        fromLabel.font = .systemFont(ofSize: 12)
        fromLabel.textColor = UIColor.white.withAlphaComponent(0.6)
        card.addSubview(fromLabel)

        card.addSubview(countdown)

        closeButton.setTitle("×", for: .normal)
        closeButton.setTitleColor(UIColor.white.withAlphaComponent(0.55), for: .normal)
        closeButton.titleLabel?.font = .systemFont(ofSize: 20)
        closeButton.addTarget(self, action: #selector(tapClose), for: .touchUpInside)
        card.addSubview(closeButton)

        nextRow.axis = .horizontal
        nextRow.spacing = 6
        nextRow.alignment = .center
        nextAvatar.contentMode = .scaleAspectFill
        nextAvatar.clipsToBounds = true
        nextAvatar.layer.cornerRadius = 9
        nextLabel.font = .systemFont(ofSize: 12)
        nextLabel.textColor = UIColor.white.withAlphaComponent(0.6)
        nextRow.addArrangedSubview(nextAvatar)
        nextRow.addArrangedSubview(nextLabel)
        card.addSubview(nextRow)

        hintLabel.font = .systemFont(ofSize: 12)
        hintLabel.textColor = UIColor.white.withAlphaComponent(0.45)
        hintLabel.numberOfLines = 2
        card.addSubview(hintLabel)
    }

    private func setupConstraints() {
        card.snp.makeConstraints { $0.edges.equalToSuperview() }
        compactButton.snp.makeConstraints { make in
            make.top.right.equalToSuperview()
            make.height.equalTo(32)
        }
        compactAvatar.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(6)
            make.centerY.equalToSuperview()
            make.size.equalTo(22)
        }
        compactLabel.snp.makeConstraints { make in
            make.leading.equalTo(compactAvatar.snp.trailing).offset(6)
            make.trailing.equalToSuperview().offset(-10)
            make.centerY.equalToSuperview()
        }
        avatarView.snp.makeConstraints { make in
            make.leading.top.equalToSuperview().offset(12)
            make.size.equalTo(36)
        }
        closeButton.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-8)
            make.centerY.equalTo(avatarView)
            make.size.equalTo(24)
        }
        countdown.snp.makeConstraints { make in
            make.trailing.equalTo(closeButton.snp.leading).offset(-6)
            make.centerY.equalTo(avatarView)
            make.size.equalTo(44)
        }
        titleLabel.snp.makeConstraints { make in
            make.leading.equalTo(avatarView.snp.trailing).offset(10)
            make.trailing.lessThanOrEqualTo(countdown.snp.leading).offset(-8)
            make.bottom.equalTo(avatarView.snp.centerY).offset(-1)
        }
        fromLabel.snp.makeConstraints { make in
            make.leading.equalTo(titleLabel)
            make.trailing.lessThanOrEqualTo(countdown.snp.leading).offset(-8)
            make.top.equalTo(avatarView.snp.centerY).offset(2)
        }
        nextAvatar.snp.makeConstraints { $0.size.equalTo(18) }
        nextRow.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(12)
            make.trailing.lessThanOrEqualToSuperview().offset(-12)
            make.top.equalTo(countdown.snp.bottom).offset(8)
        }
        hintLabel.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(12)
            hintBelowHeader = make.top.equalTo(countdown.snp.bottom).offset(6).constraint
            hintBelowNext = make.top.equalTo(nextRow.snp.bottom).offset(6).constraint
            make.bottom.equalToSuperview().inset(12)
        }
        hintBelowNext?.deactivate()
    }

    /// 每秒刷新；卡为空时自动隐藏。
    func update(_ snapshot: VoiceCardQueue.Snapshot) {
        guard let current = snapshot.card, AIVoice.catalog.indices.contains(current.roleIndex) else {
            reset()
            return
        }
        let voice = AIVoice.catalog[current.roleIndex]
        let image = LiveKitResources.image(named: voice.avatarName)
        avatarView.image = image
        compactAvatar.image = image
        compactLabel.text = "\(voice.name) · \(snapshot.left)s"
        compactButton.accessibilityLabel = compactLabel.text
        titleLabel.text = LiveKitResources.localizedFormat("tuilivekit.voicelounge.card.living", voice.name)
        fromLabel.text = LiveKitResources.localizedFormat("tuilivekit.voicelounge.card.from", current.senderName)
        countdown.set(left: snapshot.left, total: snapshot.total)
        hintLabel.text = LiveKitResources.localizedFormat("tuilivekit.voicelounge.card.hint", voice.name)
        if let next = snapshot.next, AIVoice.catalog.indices.contains(next.roleIndex) {
            let nextVoice = AIVoice.catalog[next.roleIndex]
            nextAvatar.image = LiveKitResources.image(named: nextVoice.avatarName)
            nextLabel.text = LiveKitResources.localizedFormat(
                "tuilivekit.voicelounge.card.next", nextVoice.name, next.senderName)
            nextRow.isHidden = false
        } else {
            nextRow.isHidden = true
        }
        if nextRow.isHidden {
            hintBelowNext?.deactivate()
            hintBelowHeader?.activate()
        } else {
            hintBelowHeader?.deactivate()
            hintBelowNext?.activate()
        }
        isHidden = false
    }

    /// 卡全部结束时恢复新一轮的初始展开状态。
    func reset() {
        setCollapsed(false)
        isHidden = true
    }

    @objc private func tapClose() { setCollapsed(true) }

    @objc private func tapExpand() { setCollapsed(false) }

    private func setCollapsed(_ collapsed: Bool) {
        card.isHidden = collapsed
        compactButton.isHidden = !collapsed
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard !compactButton.isHidden else { return super.point(inside: point, with: event) }
        return compactButton.frame.contains(point)
    }

    /// 宿主重新排布浮窗后调用，把拖过的位置收回可拖范围内。
    func clampDrag() {
        let clamped = clampedOffset(dragOffset)
        guard abs(clamped - dragOffset) > 0.5 else { return }
        dragOffset = clamped
        transform = CGAffineTransform(translationX: 0, y: dragOffset)
    }

    private func clampedOffset(_ value: CGFloat) -> CGFloat {
        guard let range = dragRange?() else { return value }
        return min(range.upperBound, max(range.lowerBound, value))
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        switch gesture.state {
        case .began: dragStartOffset = dragOffset
        case .changed:
            dragOffset = clampedOffset(dragStartOffset + gesture.translation(in: superview).y)
            transform = CGAffineTransform(translationX: 0, y: dragOffset)
        default: break
        }
    }
}

/// 紫色数字倒计时环，最后 10 秒转橙色。
private final class CardCountdownRing: UIView {
    private let track = CAShapeLayer()
    private let arc = CAShapeLayer()
    private let label = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        for ring in [track, arc] {
            ring.fillColor = UIColor.clear.cgColor
            ring.lineWidth = 2.5
            ring.lineCap = .round
            layer.addSublayer(ring)
        }
        track.strokeColor = UIColor.white.withAlphaComponent(0.18).cgColor
        label.font = .systemFont(ofSize: 15, weight: .semibold)
        label.textColor = .white
        label.textAlignment = .center
        addSubview(label)
        label.snp.makeConstraints { $0.edges.equalToSuperview() }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let radius = min(bounds.width, bounds.height) / 2 - arc.lineWidth / 2
        let path = UIBezierPath(
            arcCenter: CGPoint(x: bounds.midX, y: bounds.midY), radius: radius, startAngle: -.pi / 2,
            endAngle: .pi * 1.5, clockwise: true)
        track.path = path.cgPath
        arc.path = path.cgPath
    }

    private var shownLeft = -1
    private var shownTotal = -1

    func set(left: Int, total: Int) {
        guard left != shownLeft || total != shownTotal else { return }
        shownLeft = left
        shownTotal = total
        label.text = "\(max(0, left))"
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        arc.strokeColor =
            (1...10).contains(left)
            ? UIColor(red: 1, green: 0.62, blue: 0.26, alpha: 1).cgColor
            : UIColor(red: 0.65, green: 0.55, blue: 0.98, alpha: 1).cgColor
        CATransaction.commit()
        arc.animateCardCountdown(left: left, total: total)
    }
}

extension CAShapeLayer {
    private static let cardCountdownKey = "voiceLounge.cardCountdown"

    /// 魔音卡倒计时环：宿主每秒给一次剩余秒数，这里从当前显示值线性收缩到下一秒的比例，
    /// 1 秒一段首尾相接，看起来是匀速转动而不是逐秒跳格；新卡或同卡累加时直接跳到新比例。
    func animateCardCountdown(left: Int, total: Int) {
        guard total > 0, left > 0 else {
            removeAnimation(forKey: Self.cardCountdownKey)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            strokeEnd = 0
            CATransaction.commit()
            return
        }
        let now = min(1, CGFloat(left) / CGFloat(total))
        let target = min(1, max(0, CGFloat(left - 1) / CGFloat(total)))
        let shown = presentation()?.strokeEnd ?? strokeEnd
        let from = now > shown + 0.02 ? now : shown
        removeAnimation(forKey: Self.cardCountdownKey)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        strokeEnd = target
        CATransaction.commit()
        let animation = CABasicAnimation(keyPath: "strokeEnd")
        animation.fromValue = from
        animation.toValue = target
        animation.duration = 1
        animation.timingFunction = CAMediaTimingFunction(name: .linear)
        add(animation, forKey: Self.cardCountdownKey)
    }
}
