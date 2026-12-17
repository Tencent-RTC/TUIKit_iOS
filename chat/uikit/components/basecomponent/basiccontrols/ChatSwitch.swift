import UIKit

public final class ChatSwitch: UIControl {
    private static let trackSize = CGSize(width: 51, height: 31)
    private static let thumbSize: CGFloat = 27
    private static let thumbInset: CGFloat = 2
    private static let animationDuration: TimeInterval = 0.25

    private let trackLayer = CALayer()
    private let thumbLayer = CALayer()

    public private(set) var isOn = false

    public override init(frame: CGRect) {
        super.init(frame: frame)
        layer.addSublayer(trackLayer)
        layer.addSublayer(thumbLayer)
        thumbLayer.shadowColor = UIColor.black.cgColor
        thumbLayer.shadowOpacity = 0.19
        thumbLayer.shadowRadius = 2.4
        thumbLayer.shadowOffset = CGSize(width: 0, height: 1.2)
        addTarget(self, action: #selector(handleTap), for: .touchUpInside)
        accessibilityTraits = .button
        applyColors()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override var intrinsicContentSize: CGSize { Self.trackSize }

    public override var isEnabled: Bool {
        didSet { alpha = isEnabled ? 1 : 0.6 }
    }

    public func setOn(_ on: Bool, animated: Bool) {
        guard on != isOn else { return }
        isOn = on
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        CATransaction.setAnimationDuration(Self.animationDuration)
        layoutThumb()
        applyColors()
        CATransaction.commit()
        accessibilityValue = isOn ? "1" : "0"
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let origin = CGPoint(x: (bounds.width - Self.trackSize.width) / 2, y: (bounds.height - Self.trackSize.height) / 2)
        trackLayer.frame = CGRect(origin: origin, size: Self.trackSize)
        trackLayer.cornerRadius = Self.trackSize.height / 2
        thumbLayer.cornerRadius = Self.thumbSize / 2
        layoutThumb()
        applyColors()
        CATransaction.commit()
    }

    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        applyColors()
    }

    private func layoutThumb() {
        let track = trackLayer.frame
        let isRTL = effectiveUserInterfaceLayoutDirection == .rightToLeft
        let atTrailing = isOn != isRTL
        let x = atTrailing ? track.maxX - Self.thumbInset - Self.thumbSize : track.minX + Self.thumbInset
        thumbLayer.frame = CGRect(x: x, y: track.midY - Self.thumbSize / 2, width: Self.thumbSize, height: Self.thumbSize)
    }

    private func applyColors() {
        let colors = ThemeState.shared.colors
        trackLayer.backgroundColor = (isOn ? colors.switchColorOn : colors.switchColorOff).resolvedColor(with: traitCollection).cgColor
        thumbLayer.backgroundColor = colors.switchColorButton.resolvedColor(with: traitCollection).cgColor
    }

    @objc private func handleTap() {
        setOn(!isOn, animated: true)
        sendActions(for: .valueChanged)
    }
}