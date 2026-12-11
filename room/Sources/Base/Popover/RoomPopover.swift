import UIKit
import SnapKit

public final class RoomPopover: UIControl {

    public enum Placement {
        case top
        case bottom
    }

    public enum Align {
        case start
        case center
        case end
    }

    public var placement: Placement = .top
    public var align: Align = .center
    public var showsArrow = false

    public var gap: CGFloat = 12

    public var minWidth: CGFloat = 160

    var contentInset = UIEdgeInsets(top: 9, left: 9, bottom: 9, right: 9) {
        didSet {
            guard oldValue != contentInset else { return }
            contentView.snp.updateConstraints { $0.edges.equalToSuperview().inset(contentInset) }
        }
    }

    public let contentView = UIView()

    public var onClose: (() -> Void)?

    public private(set) var isClosing = false

    private weak var anchor: UIView?
    private let bubble = RoomPopoverBubble()

    public init(anchor: UIView) {
        self.anchor = anchor
        super.init(frame: .zero)
        addTarget(self, action: #selector(handleOutsideTap), for: .touchUpInside)
        bubble.translatesAutoresizingMaskIntoConstraints = false
        addSubview(bubble)
        bubble.addSubview(contentView)
        contentView.snp.makeConstraints { $0.edges.equalToSuperview().inset(contentInset) }
        applyTheme()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            RoomKitThemeController.register(self) { [weak self] in self?.applyTheme() }
            applyTheme()
        } else {
            RoomKitThemeController.unregister(self)
        }
    }

    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        guard previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle else { return }
        applyTheme()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        layoutBubble()
    }

    deinit {
        RoomKitThemeController.unregister(self)
    }

    func applyTheme() {
        RoomKitThemeController.apply(to: self)
        RoomKitThemeController.performUpdate(in: self) {
            bubble.applyTheme(with: traitCollection)
        }
        RoomKitThemeController.applyToHierarchy(self)
    }

    public static func makeAnimator() -> UIViewPropertyAnimator {
        UIViewPropertyAnimator(
            duration: 0.2,
            timingParameters: UICubicTimingParameters(
                controlPoint1: CGPoint(x: 0.23, y: 1),
                controlPoint2: CGPoint(x: 0.32, y: 1)
            )
        )
    }

    private var hiddenTransform: CGAffineTransform {
        CGAffineTransform(translationX: 0, y: placement == .bottom ? -8 : 8)
    }
}

extension RoomPopover {

    public func show(in host: UIView) {
        guard let anchor, anchor.isDescendant(of: host), superview == nil else { return }
        bubble.configure(placement: placement, align: align, showsArrow: showsArrow)
        host.addSubview(self)
        snp.remakeConstraints { $0.edges.equalToSuperview() }
        host.layoutIfNeeded()
        layoutBubble()

        bubble.alpha = 0
        bubble.transform = hiddenTransform
        let animator = Self.makeAnimator()
        animator.addAnimations {
            self.bubble.alpha = 1
            self.bubble.transform = .identity
        }
        animator.startAnimation()
    }

    private func layoutBubble() {
        guard let anchor, let host = superview, host.bounds.width > 0 else { return }
        var size = bubble.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        let safeInsets = host.safeAreaInsets
        let minOriginX = safeInsets.left + 12
        let availableWidth = max(host.bounds.width - safeInsets.left - safeInsets.right - 24, 0)
        guard availableWidth > 0 else { return }
        size.width = min(max(size.width, minWidth), availableWidth)

        let anchorRect = anchor.convert(anchor.bounds, to: host)
        let originX: CGFloat
        switch align {
        case .start: originX = anchorRect.minX
        case .center: originX = anchorRect.midX - size.width / 2
        case .end: originX = anchorRect.maxX - size.width
        }
        let maxOriginX = max(minOriginX, host.bounds.width - safeInsets.right - 12 - size.width)
        let clampedOriginX = min(max(originX, minOriginX), maxOriginX)
        let originY = placement == .top
            ? anchorRect.minY - gap - size.height
            : anchorRect.maxY + gap
        bubble.frame = CGRect(origin: CGPoint(x: clampedOriginX, y: originY), size: size)
        bubble.configure(
            placement: placement,
            align: align,
            showsArrow: showsArrow,
            arrowOffset: anchorRect.midX - bubble.frame.midX
        )
    }

    public func close(animated: Bool = true, completion: (() -> Void)? = nil) {
        guard !isClosing else { return }
        isClosing = true
        isUserInteractionEnabled = false
        guard animated else {
            removeFromSuperview()
            completion?()
            return
        }
        let animator = Self.makeAnimator()
        animator.addAnimations {
            self.bubble.alpha = 0
            self.bubble.transform = self.hiddenTransform
        }
        animator.addCompletion { _ in
            self.removeFromSuperview()
            completion?()
        }
        animator.startAnimation()
    }
}

extension RoomPopover {

    @objc private func handleOutsideTap() {
        onClose?()
    }
}

final class RoomPopoverBubble: UIView {

    private let shape = CAShapeLayer()
    private let fillView = UIView()
    private let fillMask = CAShapeLayer()
    private var placement: RoomPopover.Placement = .top
    private var align: RoomPopover.Align = .center
    private var showsArrow = false
    private var arrowOffset: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        fillView.isUserInteractionEnabled = false
        fillView.backgroundColor = .roomKitBgPopoverSolid
        fillMask.fillColor = UIColor.black.cgColor
        fillView.layer.mask = fillMask
        insertSubview(fillView, at: 0)
        shape.fillColor = nil
        shape.lineWidth = 1
        shape.lineJoin = .miter
        shape.zPosition = 1
        layer.insertSublayer(shape, at: 0)
        layer.shadowOffset = CGSize(width: 0, height: 8)
        layer.shadowRadius = 12
        layer.shadowOpacity = 1
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let path = makePath()
        fillView.frame = bounds
        fillMask.frame = bounds
        fillMask.path = path
        shape.frame = bounds
        shape.path = path
        layer.shadowPath = path
    }

    func configure(
        placement: RoomPopover.Placement,
        align: RoomPopover.Align,
        showsArrow: Bool,
        arrowOffset: CGFloat = 0
    ) {
        self.placement = placement
        self.align = align
        self.showsArrow = showsArrow
        self.arrowOffset = arrowOffset
        setNeedsLayout()
    }

    func applyTheme(with traitCollection: UITraitCollection) {
        fillView.backgroundColor = .roomKitBgPopoverSolid
        shape.strokeColor = UIColor.roomKitBorderStrong.resolvedColor(with: traitCollection).cgColor
        layer.shadowColor = UIColor.roomKitShadowLg.resolvedColor(with: traitCollection).cgColor
    }

    private func makePath() -> CGPath {
        let rect = bounds.insetBy(dx: 0.5, dy: 0.5)
        let radius = 14 - 0.5
        let half = 7.5

        let path = UIBezierPath()
        path.move(to: CGPoint(x: rect.minX + radius, y: rect.minY))
        if showsArrow {
            var arrowX: CGFloat
            switch align {
            case .start: arrowX = 28
            case .center: arrowX = bounds.midX + arrowOffset
            case .end: arrowX = bounds.width - 28
            }
            let minArrowX = rect.minX + radius + half
            let maxArrowX = rect.maxX - radius - half
            arrowX = min(max(arrowX, minArrowX), maxArrowX)
            path.addLine(to: CGPoint(x: arrowX - half, y: rect.minY))
            path.addLine(to: CGPoint(x: arrowX, y: rect.minY - half))
            path.addLine(to: CGPoint(x: arrowX + half, y: rect.minY))
        }
        path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY))
        path.addArc(withCenter: CGPoint(x: rect.maxX - radius, y: rect.minY + radius),
                    radius: radius, startAngle: -.pi / 2, endAngle: 0, clockwise: true)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - radius))
        path.addArc(withCenter: CGPoint(x: rect.maxX - radius, y: rect.maxY - radius),
                    radius: radius, startAngle: 0, endAngle: .pi / 2, clockwise: true)
        path.addLine(to: CGPoint(x: rect.minX + radius, y: rect.maxY))
        path.addArc(withCenter: CGPoint(x: rect.minX + radius, y: rect.maxY - radius),
                    radius: radius, startAngle: .pi / 2, endAngle: .pi, clockwise: true)
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + radius))
        path.addArc(withCenter: CGPoint(x: rect.minX + radius, y: rect.minY + radius),
                    radius: radius, startAngle: .pi, endAngle: -.pi / 2, clockwise: true)
        path.close()

        if placement == .top {
            path.apply(CGAffineTransform(translationX: 0, y: bounds.height).scaledBy(x: 1, y: -1))
        }
        return path.cgPath
    }
}
