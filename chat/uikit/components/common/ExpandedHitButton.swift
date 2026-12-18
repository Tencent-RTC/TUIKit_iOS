import Foundation
import UIKit

public class ExpandedHitButton: UIButton {
    public var hitAreaExpansion: CGFloat = 10
    public var minimumHitSize: CGSize = .zero

    override public func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard !isHidden, alpha > 0.01, isUserInteractionEnabled, isEnabled,
              bounds.width > 0, bounds.height > 0 else { return false }
        let horizontal = max(hitAreaExpansion, (minimumHitSize.width - bounds.width) / 2)
        let vertical = max(hitAreaExpansion, (minimumHitSize.height - bounds.height) / 2)
        return bounds.insetBy(dx: -horizontal, dy: -vertical).contains(point)
    }
}

internal final class TouchTargetContainerView: UIView {
    internal static let minimumTargetSize = CGSize(width: 44, height: 44)
    internal var controls: [UIControl] = []

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, alpha > 0.01, isUserInteractionEnabled, bounds.contains(point) else { return nil }
        for child in subviews.reversed() {
            let localPoint = child.convert(point, from: self)
            guard child.bounds.contains(localPoint), let hit = child.hitTest(localPoint, with: event) else { continue }
            if controls.contains(where: { hit === $0 || hit.isDescendant(of: $0) }) { return hit }
            var ancestor: UIView? = hit
            while let current = ancestor, current !== self {
                if current is UIControl || current is UITextView || current is UIScrollView { return hit }
                ancestor = current.superview
            }
        }
        let eligible = controls.filter { control in
            guard control.isDescendant(of: self), control.isEnabled, control.bounds.width > 0, control.bounds.height > 0 else { return false }
            var ancestor: UIView? = control
            while let current = ancestor, current !== self {
                if current.isHidden || current.alpha <= 0.01 || !current.isUserInteractionEnabled { return false }
                ancestor = current.superview
            }
            return true
        }
        var nearest: UIControl?
        var nearestDistance = CGFloat.greatestFiniteMagnitude
        for control in eligible {
            let frame = control.convert(control.bounds, to: self)
            let horizontal = max(0, (Self.minimumTargetSize.width - frame.width) / 2)
            let vertical = max(0, (Self.minimumTargetSize.height - frame.height) / 2)
            guard frame.insetBy(dx: -horizontal, dy: -vertical).intersection(bounds).contains(point) else { continue }
            let distance = pow(point.x - frame.midX, 2) + pow(point.y - frame.midY, 2)
            if distance < nearestDistance {
                nearestDistance = distance
                nearest = control
            }
        }
        return nearest ?? super.hitTest(point, with: event)
    }
}

public enum BackBarButtonFactory {
    private static let buttonWidth: CGFloat = 28

    private static let buttonHeight: CGFloat = 44

    public static func makeBackBarButtonItem(target: Any?, action: Selector, tintColor: UIColor) -> UIBarButtonItem {
        let button = ExpandedHitButton(type: .custom)
        let image = AtomicXChatResources.image(named: "chat_nav_back")?.withRenderingMode(.alwaysTemplate)
            ?? UIImage(systemName: "chevron.left")?.withRenderingMode(.alwaysTemplate)
        button.setImage(image, for: .normal)
        button.tintColor = tintColor
        button.contentHorizontalAlignment = .leading
        button.addTarget(target, action: action, for: .touchUpInside)
        button.frame = CGRect(x: 0, y: 0, width: buttonWidth, height: buttonHeight)
        let item = UIBarButtonItem(customView: button)
        if item.responds(to: NSSelectorFromString("setHidesSharedBackground:")) {
            item.setValue(true, forKey: "hidesSharedBackground")
        }
        return item
    }
}
