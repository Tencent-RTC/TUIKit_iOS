import UIKit
import Combine

/// A room host supplies decoration only; video-live backgrounds have no provider.
@MainActor protocol BottomSheetThemeProviding: AnyObject {
    var bottomSheetGlowPalette: BottomSheetGlowPalette { get }
    var bottomSheetThemeChanges: AnyPublisher<Void, Never> { get }
}

struct BottomSheetGlowPalette: Equatable {
    let deep: UIColor
    let mid: UIColor
    let light: UIColor

    static var live: BottomSheetGlowPalette {
        BottomSheetGlowPalette(
            deep: LiveTheme.Color.brandDeepBlue, mid: LiveTheme.Color.brandBlue, light: LiveTheme.Color.brandCyan)
    }
}

final class BottomSheetBackgroundView: UIView {
    /// Explicit origin only for sheets mounted on UIWindow instead of inside the room.
    weak var themeSource: UIView? { didSet { bindRoomTheme() } }
    private var themeCancellable: AnyCancellable?

    func bindRoomTheme() {
        themeCancellable = nil
        var ancestor = themeSource ?? superview
        while let view = ancestor {
            if let provider = view as? BottomSheetThemeProviding {
                glowPalette = provider.bottomSheetGlowPalette
                themeCancellable = provider.bottomSheetThemeChanges.receive(on: DispatchQueue.main).sink {
                    [weak self, weak provider] in
                    guard let provider else { return }
                    self?.glowPalette = provider.bottomSheetGlowPalette
                }
                return
            }
            if let sheet = view as? BottomSheetView, let source = sheet.contentView.themeSource {
                ancestor = source
            } else if let background = view as? BottomSheetBackgroundView, let source = background.themeSource {
                ancestor = source
            } else {
                ancestor = view.superview
            }
        }
        glowPalette = .live
    }

    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        bindRoomTheme()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { themeCancellable = nil } else { bindRoomTheme() }
    }

    var glowPalette: BottomSheetGlowPalette = .live { didSet { if glowPalette != oldValue { updateGlowPalette() } } }

    private func updateGlowPalette() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        blueShadow.shadowColor = glowPalette.mid.cgColor
        configureGlow(bottomGlow, color: glowPalette.mid.withAlphaComponent(0.22))
        configureGlow(bokeh1, color: glowPalette.mid.withAlphaComponent(0.319))
        configureGlow(bokeh2, color: glowPalette.light.withAlphaComponent(0.29))
        configureGlow(bokeh3, color: glowPalette.deep.withAlphaComponent(0.348))
        configureGlow(bokeh4, color: glowPalette.light.withAlphaComponent(0.232))
        configureGlow(bokeh5, color: glowPalette.mid.withAlphaComponent(0.261))
        brandLine.colors = [
            UIColor.clear.cgColor, glowPalette.mid.withAlphaComponent(0.9).cgColor,
            glowPalette.light.withAlphaComponent(0.9).cgColor, UIColor.clear.cgColor,
        ]
        brandLine.shadowColor = glowPalette.mid.withAlphaComponent(0.7).cgColor
        CATransaction.commit()
    }
    private let blackShadow = CAShapeLayer()
    private let blueShadow = CAShapeLayer()
    private let clippedContainer = CALayer()
    private let backgroundGradient = CAGradientLayer()
    private let highlightGradient = CAGradientLayer()
    private let whiteWashGradient = CAGradientLayer()
    private let bottomGlow = CAGradientLayer()
    private let bokeh1 = CAGradientLayer()
    private let bokeh2 = CAGradientLayer()
    private let bokeh3 = CAGradientLayer()
    private let bokeh4 = CAGradientLayer()
    private let bokeh5 = CAGradientLayer()
    private let brandLine = CAGradientLayer()
    private let handle = CALayer()
    private let innerTopLine = CALayer()

    /// SDK panels provide their own surface; the host can retain only presentation mechanics.
    var showsDecoration = true {
        didSet { [blackShadow, blueShadow, clippedContainer, brandLine].forEach { $0.isHidden = !showsDecoration } }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = false

        configureShadow(
            blackShadow, color: UIColor.black, opacity: 0.7, offset: CGSize(width: 0, height: -24), radius: 80)
        configureShadow(
            blueShadow, color: LiveTheme.Color.brandBlue, opacity: 0.3, offset: CGSize(width: 0, height: -6), radius: 32
        )
        layer.addSublayer(blackShadow)
        layer.addSublayer(blueShadow)

        clippedContainer.masksToBounds = true
        clippedContainer.cornerRadius = SheetBackgroundStyle.cornerRadius
        // All bottom sheets are bottom-anchored, so the bottom corners must stay
        // square instead of exposing the content behind the sheet edge.
        clippedContainer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        layer.addSublayer(clippedContainer)

        backgroundGradient.colors = [SheetBackgroundStyle.top.cgColor, SheetBackgroundStyle.bottom.cgColor]
        backgroundGradient.startPoint = CGPoint(x: 0.5, y: 0)
        backgroundGradient.endPoint = CGPoint(x: 0.5, y: 1)
        clippedContainer.addSublayer(backgroundGradient)

        highlightGradient.colors = [UIColor.white.withAlphaComponent(0.05).cgColor, UIColor.clear.cgColor]
        highlightGradient.locations = [0, 0.2]
        highlightGradient.startPoint = CGPoint(x: 0.5, y: 0)
        highlightGradient.endPoint = CGPoint(x: 0.5, y: 1)
        clippedContainer.addSublayer(highlightGradient)

        whiteWashGradient.colors = [
            UIColor.white.withAlphaComponent(0.035).cgColor, UIColor.white.withAlphaComponent(0.015).cgColor,
        ]
        whiteWashGradient.startPoint = CGPoint(x: 0.5, y: 0)
        whiteWashGradient.endPoint = CGPoint(x: 0.5, y: 1)
        clippedContainer.addSublayer(whiteWashGradient)

        configureGlow(bottomGlow, color: LiveTheme.Color.brandBlue.withAlphaComponent(0.22))
        configureGlow(bokeh1, color: LiveTheme.Color.brandBlue.withAlphaComponent(0.319))
        configureGlow(bokeh2, color: LiveTheme.Color.brandCyan.withAlphaComponent(0.29))
        configureGlow(bokeh3, color: LiveTheme.Color.brandDeepBlue.withAlphaComponent(0.348))
        configureGlow(bokeh4, color: LiveTheme.Color.brandCyan.withAlphaComponent(0.232))
        configureGlow(bokeh5, color: LiveTheme.Color.brandBlue.withAlphaComponent(0.261))
        [bottomGlow, bokeh1, bokeh2, bokeh3, bokeh4, bokeh5].forEach { clippedContainer.addSublayer($0) }

        brandLine.colors = [
            UIColor.clear.cgColor, LiveTheme.Color.brandBlue.withAlphaComponent(0.9).cgColor,
            LiveTheme.Color.brandCyan.withAlphaComponent(0.9).cgColor, UIColor.clear.cgColor,
        ]
        brandLine.locations = [0, 0.3, 0.7, 1]
        brandLine.startPoint = CGPoint(x: 0, y: 0.5)
        brandLine.endPoint = CGPoint(x: 1, y: 0.5)
        brandLine.shadowColor = LiveTheme.Color.brandBlue.withAlphaComponent(0.7).cgColor
        brandLine.shadowOpacity = 1
        brandLine.shadowRadius = 8

        innerTopLine.backgroundColor = UIColor.white.withAlphaComponent(0.14).cgColor
        clippedContainer.addSublayer(innerTopLine)

        // The Ardot brand line owns an outer glow, so it must sit outside the
        // clipped content layer instead of being cut off at the sheet edge.
        layer.addSublayer(brandLine)

        handle.backgroundColor = SheetBackgroundStyle.handle.cgColor
        handle.cornerRadius = 2
        clippedContainer.addSublayer(handle)
    }

    /// 顶部小横杠是否绘制。按需隐藏（变声面板、会员开通面板等）。
    var handleVisible: Bool = true { didSet { handle.isHidden = !handleVisible } }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width.isFinite, bounds.height.isFinite, bounds.width > 0, bounds.height > 0 else { return }
        let horizontalScale = bounds.width / 390
        // Matches the clipped container: only the top corners are rounded, so
        // the shadow silhouette must use the same shape.
        let roundedPath = UIBezierPath(
            roundedRect: bounds, byRoundingCorners: [.topLeft, .topRight],
            cornerRadii: CGSize(width: SheetBackgroundStyle.cornerRadius, height: SheetBackgroundStyle.cornerRadius)
        ).cgPath
        blackShadow.frame = bounds
        blackShadow.path = roundedPath
        blackShadow.shadowPath = UIBezierPath(roundedRect: bounds.insetBy(dx: 24, dy: 24), cornerRadius: 2).cgPath
        blueShadow.frame = bounds
        blueShadow.path = roundedPath
        blueShadow.shadowPath = UIBezierPath(roundedRect: bounds.insetBy(dx: 12, dy: 12), cornerRadius: 14).cgPath
        clippedContainer.frame = bounds
        backgroundGradient.frame = bounds
        highlightGradient.frame = bounds
        whiteWashGradient.frame = bounds
        bottomGlow.frame = CGRect(
            x: 39 * horizontalScale, y: bounds.height - 40, width: 312 * horizontalScale, height: 80)
        bokeh1.frame = CGRect(
            x: -148.8 * horizontalScale, y: -180 + 0.08 * bounds.height, width: 360 * horizontalScale, height: 360)
        bokeh2.frame = CGRect(
            x: 218.8 * horizontalScale, y: -140 + 0.01 * bounds.height, width: 280 * horizontalScale, height: 280)
        bokeh3.frame = CGRect(
            x: 135 * horizontalScale, y: -60 + 0.43 * bounds.height, width: 120 * horizontalScale, height: 120)
        bokeh4.frame = CGRect(
            x: -45.4 * horizontalScale, y: -100 + 0.99 * bounds.height, width: 200 * horizontalScale, height: 200)
        bokeh5.frame = CGRect(
            x: 262.2 * horizontalScale, y: -120 + 0.99 * bounds.height, width: 240 * horizontalScale, height: 240)
        brandLine.frame = CGRect(x: bounds.width * 0.15, y: 0, width: bounds.width * 0.7, height: 2)
        innerTopLine.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 1 / UIScreen.main.scale)
        handle.frame = CGRect(x: (bounds.width - 36) / 2, y: 10, width: 36, height: 4)
    }

    private func configureGlow(_ gradient: CAGradientLayer, color: UIColor) {
        gradient.type = .radial
        gradient.colors = [color.cgColor, UIColor.clear.cgColor]
        gradient.locations = [0, 1]
        gradient.startPoint = CGPoint(x: 0.5, y: 0.5)
        gradient.endPoint = CGPoint(x: 1, y: 1)
    }

    private func configureShadow(
        _ shadow: CAShapeLayer, color: UIColor, opacity: Float, offset: CGSize, radius: CGFloat
    ) {
        shadow.fillColor = SheetBackgroundStyle.bottom.cgColor
        shadow.shadowColor = color.cgColor
        shadow.shadowOpacity = opacity
        shadow.shadowOffset = offset
        shadow.shadowRadius = radius
    }
}

private enum SheetBackgroundStyle {
    static let cornerRadius: CGFloat = 26
    static let top: UIColor = UIColor(red: 0.094, green: 0.086, blue: 0.125, alpha: 1)
    static let bottom: UIColor = UIColor(red: 0.039, green: 0.035, blue: 0.055, alpha: 1)
    static let handle: UIColor = UIColor.white.withAlphaComponent(0.2)
}

final class BidirectionalProgressOutline {
    private let progressGradient = CAGradientLayer()
    private let progressMask = CALayer()
    private let progressTop = CAShapeLayer()
    private let progressBottom = CAShapeLayer()

    init(in layer: CALayer, lineWidth: CGFloat) {
        for stroke in [progressTop, progressBottom] {
            stroke.fillColor = nil
            stroke.strokeColor = UIColor.white.cgColor
            stroke.lineWidth = lineWidth
            stroke.lineCap = .round
            stroke.strokeEnd = 0
            progressMask.addSublayer(stroke)
        }
        progressGradient.startPoint = CGPoint(x: 0, y: 0.5)
        progressGradient.endPoint = CGPoint(x: 1, y: 0.5)
        progressGradient.mask = progressMask
        layer.addSublayer(progressGradient)
    }

    func setColors(_ colors: [UIColor]) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        progressGradient.colors = colors.map(\.cgColor)
        CATransaction.commit()
    }

    func layout(in bounds: CGRect) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        progressGradient.frame = bounds
        progressMask.frame = progressGradient.bounds
        progressTop.frame = progressMask.bounds
        progressBottom.frame = progressMask.bounds
        let inset = progressTop.lineWidth / 2
        let rect = progressMask.bounds.insetBy(dx: inset, dy: inset)
        progressTop.path = halfOutline(rect, top: true)
        progressBottom.path = halfOutline(rect, top: false)
        CATransaction.commit()
    }

    private func halfOutline(_ rect: CGRect, top: Bool) -> CGPath? {
        guard !rect.isEmpty else { return nil }
        let radius = min(rect.width, rect.height) / 2
        let edge = top ? rect.minY : rect.maxY
        let centerY = edge + (top ? radius : -radius)
        let edgeAngle: CGFloat = top ? -.pi / 2 : .pi / 2
        let path = UIBezierPath()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.minX, y: centerY))
        path.addArc(
            withCenter: CGPoint(x: rect.minX + radius, y: centerY), radius: radius, startAngle: .pi,
            endAngle: edgeAngle, clockwise: top)
        path.addArc(
            withCenter: CGPoint(x: rect.maxX - radius, y: centerY), radius: radius, startAngle: edgeAngle, endAngle: 0,
            clockwise: top)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path.cgPath
    }

    func updateProgress(_ progress: CGFloat) {
        let fraction = min(1, max(0, progress))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        progressTop.strokeEnd = fraction
        progressBottom.strokeEnd = fraction
        CATransaction.commit()
    }
}
