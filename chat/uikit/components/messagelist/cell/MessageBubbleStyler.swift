import Foundation
import UIKit

final class MessageBubbleContainerView: UIView {
    var isLeftBubble = true

    var isCustomMaskEnabled = false

    var customCornerRadii: (topLeft: CGFloat, topRight: CGFloat, bottomLeft: CGFloat, bottomRight: CGFloat)?

    private var fillLayer: CALayer?

    private var strokeLayer: CAShapeLayer?

    override func layoutSubviews() {
        super.layoutSubviews()
        fillLayer?.frame = bounds
        var currentMaskPath: CGPath?
        if let radii = customCornerRadii, bounds.width > 0, bounds.height > 0 {
            let path = MessageBubbleStyler.customBubblePath(in: bounds, radii: radii).cgPath
            let maskLayer = (layer.mask as? CAShapeLayer) ?? CAShapeLayer()
            maskLayer.path = path
            if layer.mask !== maskLayer {
                layer.mask = maskLayer
            }
            currentMaskPath = path
        } else if isCustomMaskEnabled {
            MessageBubbleStyler.updateBubbleMask(for: self, isLeft: isLeftBubble)
            currentMaskPath = (layer.mask as? CAShapeLayer)?.path
        }
        if let strokeLayer = strokeLayer {
            strokeLayer.frame = bounds
            strokeLayer.path = currentMaskPath
        }
    }

    func applyAppearance(background: MessageBubbleBackground?, stroke: MessageBubbleStroke?) {
        fillLayer?.removeFromSuperlayer()
        fillLayer = nil
        strokeLayer?.removeFromSuperlayer()
        strokeLayer = nil
        backgroundColor = .clear
        switch background {
        case .color(let color):
            backgroundColor = color
        case .gradient(let colors, let startPoint, let endPoint):
            let gradient = CAGradientLayer()
            gradient.colors = colors.map { $0.cgColor }
            gradient.startPoint = startPoint
            gradient.endPoint = endPoint
            gradient.frame = bounds
            layer.insertSublayer(gradient, at: 0)
            fillLayer = gradient
        case .image(let image):
            let imageLayer = CALayer()
            imageLayer.contents = image.cgImage
            imageLayer.contentsGravity = .resizeAspectFill
            imageLayer.frame = bounds
            layer.insertSublayer(imageLayer, at: 0)
            fillLayer = imageLayer
        case nil:
            break
        }
        if let stroke = stroke, stroke.width > 0 {
            let shape = CAShapeLayer()
            shape.fillColor = nil
            shape.strokeColor = stroke.color.cgColor
            shape.lineWidth = stroke.width * 2
            layer.addSublayer(shape)
            strokeLayer = shape
        }
        setNeedsLayout()
    }
}

final class MessageBubbleTailView: UIView {
    var pointsLeft = true {
        didSet {
            if pointsLeft != oldValue { setNeedsLayout() }
        }
    }

    var fillColor: UIColor = .clear {
        didSet { shapeLayer.fillColor = fillColor.resolvedColor(with: traitCollection).cgColor }
    }

    private let shapeLayer = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        layer.addSublayer(shapeLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        shapeLayer.frame = bounds
        shapeLayer.path = MessageBubbleStyler.tailPath(in: bounds.size, pointsLeft: pointsLeft).cgPath
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        shapeLayer.fillColor = fillColor.resolvedColor(with: traitCollection).cgColor
    }
}

struct BubbleHighlightSpec {
    let color: UIColor
    let maxAlpha: CGFloat
}

enum MessageBubbleStyler {

    static let cornerRadius: CGFloat = MetricsScheme.chatBubbleRadius

    static let avatarSideTopCornerRadius: CGFloat = MetricsScheme.chatBubbleRadius

    // Design tail: 5.7x11 vector, 12.5pt below the bubble top, overlapping the bubble edge by 1pt.
    static let tailSize = CGSize(width: MetricsScheme.chatBubbleTailW, height: 11)

    static let tailTopOffset: CGFloat = 12.5

    static let tailOverlap: CGFloat = 1

    static func tailPath(in size: CGSize, pointsLeft: Bool) -> UIBezierPath {
        let tipInset: CGFloat = 0.6
        let path = UIBezierPath()
        let midY = size.height / 2
        if pointsLeft {
            path.move(to: CGPoint(x: size.width, y: 0))
            path.addLine(to: CGPoint(x: tipInset * 2, y: midY - 1.2))
            path.addQuadCurve(to: CGPoint(x: tipInset * 2, y: midY + 1.2), controlPoint: CGPoint(x: 0, y: midY))
            path.addLine(to: CGPoint(x: size.width, y: size.height))
        } else {
            path.move(to: CGPoint(x: 0, y: 0))
            path.addLine(to: CGPoint(x: size.width - tipInset * 2, y: midY - 1.2))
            path.addQuadCurve(to: CGPoint(x: size.width - tipInset * 2, y: midY + 1.2),
                              controlPoint: CGPoint(x: size.width, y: midY))
            path.addLine(to: CGPoint(x: 0, y: size.height))
        }
        path.close()
        return path
    }

    static let highlightMaxAlpha: CGFloat = 72 / 255

    static let highlightDarkBubbleMaxAlpha: CGFloat = 128 / 255

    static let highlightDarkBubbleLuminanceThreshold: CGFloat = 0.5

    static let highlightDarkBubbleLightenRatio: CGFloat = 0.4

    static let highlightFlashDuration: TimeInterval = 0.26

    static let highlightFlashCount = 3

    static func highlightSpec(bubbleColor: UIColor, traitCollection: UITraitCollection) -> BubbleHighlightSpec {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        bubbleColor.resolvedColor(with: traitCollection).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        let luminance = 0.299 * red + 0.587 * green + 0.114 * blue
        let isDarkBubble = luminance < highlightDarkBubbleLuminanceThreshold
        var warningRed: CGFloat = 0
        var warningGreen: CGFloat = 0
        var warningBlue: CGFloat = 0
        var warningAlpha: CGFloat = 0
        TUIChatKitTheme.colors.textColorWarning.resolvedColor(with: traitCollection).getRed(&warningRed, green: &warningGreen, blue: &warningBlue, alpha: &warningAlpha)
        let lightenRatio = isDarkBubble ? highlightDarkBubbleLightenRatio : 0
        let flashColor = UIColor(
            red: warningRed + (1 - warningRed) * lightenRatio,
            green: warningGreen + (1 - warningGreen) * lightenRatio,
            blue: warningBlue + (1 - warningBlue) * lightenRatio,
            alpha: warningAlpha
        )
        return BubbleHighlightSpec(
            color: flashColor,
            maxAlpha: isDarkBubble ? highlightDarkBubbleMaxAlpha : highlightMaxAlpha
        )
    }

    static func apply(to bubble: UIView, isSelf: Bool, isLeft: Bool) {
        bubble.clipsToBounds = true
        let colors = TUIChatKitTheme.colors
        bubble.backgroundColor = isSelf ? colors.bgColorBubbleOwn : colors.bgColorBubbleReciprocal
        updateBubbleMask(for: bubble, isLeft: isLeft)
    }

    static func updateBubbleMask(for bubble: UIView, isLeft: Bool) {
        guard bubble.bounds.width > 0, bubble.bounds.height > 0 else { return }
        let isRTL = bubble.effectiveUserInterfaceLayoutDirection == .rightToLeft
        let path = bubblePath(in: bubble.bounds, isLeft: isLeft != isRTL).cgPath
        let maskLayer = (bubble.layer.mask as? CAShapeLayer) ?? CAShapeLayer()
        maskLayer.path = path
        if bubble.layer.mask !== maskLayer {
            bubble.layer.mask = maskLayer
        }
    }

    static func squaredCornerMask(isLeft: Bool) -> CACornerMask {
        if isLeft {
            return [.layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
        }
        return [.layerMinXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
    }

    static func customBubblePath(in rect: CGRect, radii: (topLeft: CGFloat, topRight: CGFloat, bottomLeft: CGFloat, bottomRight: CGFloat)) -> UIBezierPath {
        let maxRadius = min(rect.width, rect.height) / 2
        let tl = min(radii.topLeft, maxRadius)
        let tr = min(radii.topRight, maxRadius)
        let bl = min(radii.bottomLeft, maxRadius)
        let br = min(radii.bottomRight, maxRadius)
        let path = UIBezierPath()
        path.move(to: CGPoint(x: rect.minX + tl, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - tr, y: rect.minY))
        path.addArc(withCenter: CGPoint(x: rect.maxX - tr, y: rect.minY + tr), radius: tr,
                    startAngle: -.pi / 2, endAngle: 0, clockwise: true)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - br))
        path.addArc(withCenter: CGPoint(x: rect.maxX - br, y: rect.maxY - br), radius: br,
                    startAngle: 0, endAngle: .pi / 2, clockwise: true)
        path.addLine(to: CGPoint(x: rect.minX + bl, y: rect.maxY))
        path.addArc(withCenter: CGPoint(x: rect.minX + bl, y: rect.maxY - bl), radius: bl,
                    startAngle: .pi / 2, endAngle: .pi, clockwise: true)
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + tl))
        path.addArc(withCenter: CGPoint(x: rect.minX + tl, y: rect.minY + tl), radius: tl,
                    startAngle: .pi, endAngle: -.pi / 2, clockwise: true)
        path.close()
        return path
    }

    private static func bubblePath(in rect: CGRect, isLeft: Bool) -> UIBezierPath {
        let big = cornerRadius
        let small = avatarSideTopCornerRadius
        let path = UIBezierPath()
        if isLeft {
            path.move(to: CGPoint(x: rect.minX + small, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX - big, y: rect.minY))
            path.addArc(withCenter: CGPoint(x: rect.maxX - big, y: rect.minY + big), radius: big,
                        startAngle: -.pi / 2, endAngle: 0, clockwise: true)
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - big))
            path.addArc(withCenter: CGPoint(x: rect.maxX - big, y: rect.maxY - big), radius: big,
                        startAngle: 0, endAngle: .pi / 2, clockwise: true)
            path.addLine(to: CGPoint(x: rect.minX + big, y: rect.maxY))
            path.addArc(withCenter: CGPoint(x: rect.minX + big, y: rect.maxY - big), radius: big,
                        startAngle: .pi / 2, endAngle: .pi, clockwise: true)
            path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + small))
            path.addArc(withCenter: CGPoint(x: rect.minX + small, y: rect.minY + small), radius: small,
                        startAngle: .pi, endAngle: -.pi / 2, clockwise: true)
        } else {
            path.move(to: CGPoint(x: rect.minX + big, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX - small, y: rect.minY))
            path.addArc(withCenter: CGPoint(x: rect.maxX - small, y: rect.minY + small), radius: small,
                        startAngle: -.pi / 2, endAngle: 0, clockwise: true)
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - big))
            path.addArc(withCenter: CGPoint(x: rect.maxX - big, y: rect.maxY - big), radius: big,
                        startAngle: 0, endAngle: .pi / 2, clockwise: true)
            path.addLine(to: CGPoint(x: rect.minX + big, y: rect.maxY))
            path.addArc(withCenter: CGPoint(x: rect.minX + big, y: rect.maxY - big), radius: big,
                        startAngle: .pi / 2, endAngle: .pi, clockwise: true)
            path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + big))
            path.addArc(withCenter: CGPoint(x: rect.minX + big, y: rect.minY + big), radius: big,
                        startAngle: .pi, endAngle: -.pi / 2, clockwise: true)
        }
        path.close()
        return path
    }
}
