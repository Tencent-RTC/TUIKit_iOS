import UIKit
import Combine
import SnapKit

internal final class ChatMeetingFloatingView: UIView {
    private enum Layout {
        static let spacing = TUIChatKitTheme.spacing
        static let referenceAndroidDensity: CGFloat = 450.0 / 160.0
        static let scale = referenceAndroidDensity / UIScreen.main.nativeScale
        static let size = CGSize(width: CGFloat(spacing.largeSpacing + spacing.smallSpacing) * scale,
                                 height: CGFloat(spacing.maxSpacing + spacing.smallSpacing) * scale)
        static let inset = CGFloat(spacing.smallSpacing) * scale
        static let radius: CGFloat = {
            let radius = TUIChatKitTheme.radius
            let target = CGFloat(radius.alertRadius) * scale
            return [radius.tipsRadius, radius.smallRadius, radius.alertRadius, radius.largeRadius, radius.superLargeRadius]
                .map { CGFloat($0) }
                .min { abs($0 - target) < abs($1 - target) } ?? CGFloat(radius.alertRadius)
        }()
        static let borderWidth = scale
        static let shadowRadius = 6 * scale
        static let shadowOffset = CGSize(width: 0, height: 2 * scale)
        static let iconTop = CGFloat(spacing.contentSpacing) * scale
        static let iconSize = CGSize(width: CGFloat(spacing.normalSpacing) * scale,
                                     height: CGFloat(spacing.bubbleSpacing) * scale)
        static let textGap = TUIChatKitTheme.metrics.chatAvatarSpacing * scale
        static let textInset = CGFloat(spacing.iconTextSpacing) * scale
        static let textHeight = CGFloat(spacing.contentSpacing) * scale
        static let textFont: UIFont = {
            let fonts = TUIChatKitTheme.fonts
            let target = fonts.fontCaption.pointSize * scale
            return [fonts.fontTab, fonts.fontTag, fonts.fontCaption, fonts.fontTip, fonts.fontSummary,
                    fonts.fontAction, fonts.fontSubBody, fonts.fontBody, fonts.body4Regular]
                .min { abs($0.pointSize - target) < abs($1.pointSize - target) } ?? fonts.fontCaption
        }()
    }

    var onRestore: (() -> Void)?
    private let card = UIControl()
    private let icon = UIImageView(image: AtomicXChatResources.image(named: "demo_meeting_camera")?.withRenderingMode(.alwaysTemplate))
    private let timeLabel = UILabel()
    private let startedAt: TimeInterval
    private var timer: AnyCancellable?
    private var themeSubscription: AnyCancellable?
    private var horizontalFraction: CGFloat = 1
    private var verticalFraction: CGFloat = 0.35
    private var dragOrigin: CGPoint?

    init(startedAt: TimeInterval) {
        self.startedAt = startedAt
        super.init(frame: .zero)
        backgroundColor = .clear
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        card.layer.cornerRadius = Layout.radius
        card.layer.borderWidth = Layout.borderWidth
        card.layer.shadowOpacity = 1
        card.layer.shadowRadius = Layout.shadowRadius
        card.layer.shadowOffset = Layout.shadowOffset
        card.accessibilityLabel = meetingText("Return")
        card.isAccessibilityElement = true
        card.accessibilityTraits = [.button]
        card.addAction(UIAction { [weak self] _ in self?.onRestore?() }, for: .touchUpInside)
        let pan = UIPanGestureRecognizer(target: self, action: #selector(drag(_:)))
        pan.cancelsTouchesInView = true
        card.addGestureRecognizer(pan)
        addSubview(card)
        icon.isUserInteractionEnabled = false
        icon.contentMode = .scaleAspectFit
        card.addSubview(icon)
        icon.snp.makeConstraints {
            $0.centerX.equalToSuperview()
            $0.top.equalToSuperview().offset(Layout.iconTop)
            $0.size.equalTo(Layout.iconSize)
        }
        timeLabel.isUserInteractionEnabled = false
        timeLabel.textAlignment = .center
        timeLabel.font = .monospacedDigitSystemFont(ofSize: Layout.textFont.pointSize, weight: .regular)
        card.addSubview(timeLabel)
        timeLabel.snp.makeConstraints {
            $0.top.equalTo(icon.snp.bottom).offset(Layout.textGap)
            $0.leading.trailing.equalToSuperview().inset(Layout.textInset)
            $0.height.equalTo(Layout.textHeight)
        }
        updateTime()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        timer?.cancel()
        timer = nil
        themeSubscription?.cancel()
        themeSubscription = nil
        guard window != nil else {
            return
        }
        updateTime()
        applyTheme()
        themeSubscription = ThemeState.shared.$currentTheme
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.applyTheme() }
        timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
            .sink { [weak self] _ in self?.updateTime() }
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let safeBounds = bounds.inset(by: safeAreaInsets).insetBy(dx: Layout.inset, dy: Layout.inset)
        guard safeBounds.width > 0, safeBounds.height > 0 else {
            return
        }
        if dragOrigin == nil {
            card.frame = Self.positionedFrame(
                safeBounds: safeBounds,
                horizontalFraction: horizontalFraction,
                verticalFraction: verticalFraction
            )
        }
        applyTheme()
        updateTime()
        card.layer.shadowPath = UIBezierPath(roundedRect: card.bounds, cornerRadius: Layout.radius).cgPath
    }

    private func applyTheme() {
        card.accessibilityLabel = meetingText("Return")
        let colors = TUIChatKitTheme.colors
        card.backgroundColor = colors.bgColorOperate
        card.layer.borderColor = colors.strokeColorPrimary.resolvedColor(with: traitCollection).cgColor
        card.layer.shadowColor = colors.shadowColor.withAlphaComponent(0.18).resolvedColor(with: traitCollection).cgColor
        let primary = colors.buttonColorPrimaryDefault.resolvedColor(with: traitCollection)
        icon.tintColor = primary
        timeLabel.textColor = primary
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        applyTheme()
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        setNeedsLayout()
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, alpha > 0.01, isUserInteractionEnabled, bounds.contains(point) else {
            return nil
        }
        return card.hitTest(card.convert(point, from: self), with: event)
    }

    static func elapsedText(startedAt: TimeInterval, now: TimeInterval) -> String {
        let interval = now - startedAt
        let seconds = interval.isFinite ? Int(min(max(0, interval), 315_360_000)) : 0
        if seconds >= 3600 {
            return String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
        }
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    static func dockedFrame(safeBounds: CGRect, right: Bool, verticalFraction: CGFloat) -> CGRect {
        let size = CGSize(
            width: min(Layout.size.width, max(0, safeBounds.width)),
            height: min(Layout.size.height, max(0, safeBounds.height))
        )
        let y = safeBounds.minY + max(0, safeBounds.height - size.height) * min(max(0, verticalFraction), 1)
        return CGRect(
            x: right ? safeBounds.maxX - size.width : safeBounds.minX,
            y: y,
            width: size.width,
            height: size.height
        )
    }

    static func positionedFrame(safeBounds: CGRect, horizontalFraction: CGFloat, verticalFraction: CGFloat) -> CGRect {
        var frame = dockedFrame(safeBounds: safeBounds, right: false, verticalFraction: verticalFraction)
        frame.origin.x += max(0, safeBounds.width - frame.width) * min(max(0, horizontalFraction), 1)
        return frame
    }

    private func updateTime() {
        let text = Self.elapsedText(startedAt: startedAt, now: ProcessInfo.processInfo.systemUptime)
        timeLabel.text = text
        let fonts = TUIChatKitTheme.fonts
        let candidates = [Layout.textFont, fonts.fontCaption, fonts.fontTag, fonts.fontTab]
            .filter { $0.pointSize <= Layout.textFont.pointSize }
            .sorted { $0.pointSize > $1.pointSize }
        let availableWidth = card.bounds.width - Layout.textInset * 2
        for (index, candidate) in candidates.enumerated() {
            let font = UIFont.monospacedDigitSystemFont(ofSize: candidate.pointSize, weight: .regular)
            timeLabel.font = font
            if availableWidth <= 0 || (text as NSString).size(withAttributes: [.font: font]).width <= availableWidth
                || index == candidates.count - 1 { break }
        }
        card.accessibilityValue = text
    }

    @objc private func drag(_ gesture: UIPanGestureRecognizer) {
        let safeBounds = bounds.inset(by: safeAreaInsets).insetBy(dx: Layout.inset, dy: Layout.inset)
        switch gesture.state {
        case .began:
            let visibleFrame = card.layer.presentation()?.frame ?? card.frame
            card.layer.removeAllAnimations()
            card.frame = visibleFrame
            dragOrigin = visibleFrame.origin
        case .changed:
            guard let origin = dragOrigin else {
                return
            }
            let translation = gesture.translation(in: self)
            card.frame.origin = CGPoint(
                x: min(max(origin.x + translation.x, safeBounds.minX), safeBounds.maxX - card.bounds.width),
                y: min(max(origin.y + translation.y, safeBounds.minY), safeBounds.maxY - card.bounds.height)
            )
        case .ended, .cancelled, .failed:
            guard dragOrigin != nil else {
                return
            }
            let availableHeight = max(0, safeBounds.height - card.bounds.height)
            horizontalFraction = card.frame.midX >= safeBounds.midX ? 1 : 0
            verticalFraction = availableHeight > 0 ? (card.frame.minY - safeBounds.minY) / availableHeight : 0
            dragOrigin = nil
            UIView.animate(withDuration: 0.2, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.card.frame = Self.positionedFrame(
                    safeBounds: safeBounds,
                    horizontalFraction: self.horizontalFraction,
                    verticalFraction: self.verticalFraction
                )
            }
        default:
            break
        }
    }
}
