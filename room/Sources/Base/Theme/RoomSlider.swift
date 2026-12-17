import UIKit

public final class RoomSlider: UIControl {

    public var value: Int = 0 {
        didSet { clampValue() }
    }

    public var minimumValue: Int = 0 {
        didSet { clampValue() }
    }

    public var maximumValue: Int = 100 {
        didSet { clampValue() }
    }

    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        guard previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle else { return }
        setNeedsDisplay()
    }

    private func clampValue() {
        let next = min(max(value, minimumValue), maximumValue)
        if next != value { value = next }
        setNeedsDisplay()
    }

    public var onValueChanged: ((Int) -> Void)?

    public override var isEnabled: Bool {
        didSet { alpha = isEnabled ? 1 : Self.disabledAlpha }
    }

    public override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: Self.height)
    }

    public override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        alpha = isEnabled ? 1 : Self.disabledAlpha
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func draw(_ rect: CGRect) {
        let trackWidth = bounds.width
        guard trackWidth > 0, maximumValue > minimumValue else { return }
        let centerY = bounds.midY
        let fraction = CGFloat(value - minimumValue) / CGFloat(maximumValue - minimumValue)
        let trackRect = CGRect(x: 0, y: centerY - Self.trackHeight / 2, width: trackWidth, height: Self.trackHeight)
        let trackRadius = Self.trackHeight / 2

        UIColor.roomKitBgSurface2.setFill()
        UIBezierPath(roundedRect: trackRect, cornerRadius: trackRadius).fill()

        UIGraphicsGetCurrentContext()?.saveGState()
        UIBezierPath(rect: CGRect(x: 0, y: 0, width: trackWidth * fraction, height: bounds.height)).addClip()
        UIColor.roomKitAccent.setFill()
        UIBezierPath(roundedRect: trackRect, cornerRadius: trackRadius).fill()
        UIGraphicsGetCurrentContext()?.restoreGState()

        let thumbCenterX = Self.thumbDiameter / 2 + (trackWidth - Self.thumbDiameter) * fraction
        let thumbDiameter = Self.thumbDiameter * (isTracking ? Self.trackingScale : 1)
        let thumbRect = CGRect(
            x: thumbCenterX - thumbDiameter / 2,
            y: centerY - thumbDiameter / 2,
            width: thumbDiameter,
            height: thumbDiameter
        )
        let context = UIGraphicsGetCurrentContext()
        context?.setShadow(offset: CGSize(width: 0, height: Self.thumbShadowOffsetY),
                           blur: Self.thumbShadowBlur,
                           color: UIColor.black.withAlphaComponent(Self.thumbShadowAlpha).cgColor)
        UIColor.roomKitBgRaised.setFill()
        UIBezierPath(ovalIn: thumbRect).fill()
        context?.setShadow(offset: .zero, blur: 0, color: nil)

        let strokeRect = thumbRect.insetBy(dx: Self.thumbStrokeWidth / 2, dy: Self.thumbStrokeWidth / 2)
        let stroke = UIBezierPath(ovalIn: strokeRect)
        stroke.lineWidth = Self.thumbStrokeWidth
        UIColor.roomKitAccent.setStroke()
        stroke.stroke()
    }

    public override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        updateValue(at: touch.location(in: self))
        return true
    }

    public override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        updateValue(at: touch.location(in: self))
        return true
    }

    public override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        setNeedsDisplay()
    }

    public override func cancelTracking(with event: UIEvent?) {
        setNeedsDisplay()
    }

    private func updateValue(at point: CGPoint) {
        let travel = bounds.width - Self.thumbDiameter
        guard travel > 0 else { return }
        let fraction = min(max((point.x - Self.thumbDiameter / 2) / travel, 0), 1)
        let raw = CGFloat(minimumValue) + fraction * CGFloat(maximumValue - minimumValue)
        let next = Int(raw.rounded())
        guard next != value else { return }
        value = next
        onValueChanged?(next)
    }

    private static let height: CGFloat = 20
    private static let trackHeight: CGFloat = 4
    private static let thumbDiameter: CGFloat = 16
    private static let thumbStrokeWidth: CGFloat = 2
    private static let thumbShadowOffsetY: CGFloat = 2
    private static let thumbShadowBlur: CGFloat = 6
    private static let thumbShadowAlpha: CGFloat = 0.25
    private static let trackingScale: CGFloat = 1.1
    private static let disabledAlpha: CGFloat = 0.45
}
