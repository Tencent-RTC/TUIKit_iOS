import UIKit

extension UIView {

    public func applyRoomKitCornerRadii(
        topLeft: CGFloat,
        topRight: CGFloat,
        bottomLeft: CGFloat,
        bottomRight: CGFloat
    ) {
        let shape = layer.mask as? CAShapeLayer ?? CAShapeLayer()
        layer.mask = shape
        shape.frame = bounds
        guard bounds.width > 0, bounds.height > 0 else {
            shape.path = nil
            return
        }
        let maxRadius = min(bounds.width, bounds.height) / 2
        let topLeftRadius = min(max(topLeft, 0), maxRadius)
        let topRightRadius = min(max(topRight, 0), maxRadius)
        let bottomLeftRadius = min(max(bottomLeft, 0), maxRadius)
        let bottomRightRadius = min(max(bottomRight, 0), maxRadius)
        let path = UIBezierPath()
        path.move(to: CGPoint(x: topLeftRadius, y: 0))
        path.addLine(to: CGPoint(x: bounds.width - topRightRadius, y: 0))
        path.addArc(withCenter: CGPoint(x: bounds.width - topRightRadius, y: topRightRadius), radius: topRightRadius,
                    startAngle: -.pi / 2, endAngle: 0, clockwise: true)
        path.addLine(to: CGPoint(x: bounds.width, y: bounds.height - bottomRightRadius))
        path.addArc(withCenter: CGPoint(x: bounds.width - bottomRightRadius, y: bounds.height - bottomRightRadius),
                    radius: bottomRightRadius, startAngle: 0, endAngle: .pi / 2, clockwise: true)
        path.addLine(to: CGPoint(x: bottomLeftRadius, y: bounds.height))
        path.addArc(withCenter: CGPoint(x: bottomLeftRadius, y: bounds.height - bottomLeftRadius), radius: bottomLeftRadius,
                    startAngle: .pi / 2, endAngle: .pi, clockwise: true)
        path.addLine(to: CGPoint(x: 0, y: topLeftRadius))
        path.addArc(withCenter: CGPoint(x: topLeftRadius, y: topLeftRadius), radius: topLeftRadius,
                    startAngle: .pi, endAngle: 3 * .pi / 2, clockwise: true)
        path.close()
        shape.path = path.cgPath
    }
}
