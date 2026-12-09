import UIKit

enum LiveHomeMode { case grid, preview }

// Ardot 5074:2143 / 5074:2232：同一行内切换浏览方式，开播始终位于最右侧。
final class LiveHomeHeaderView: UIView {
    var onStartLive: (() -> Void)?
    var onModeChanged: ((LiveHomeMode) -> Void)?

    private let titleLabel = UILabel()
    private let selector = UIView()
    private let selectorBlur = LiveHomePreviewBlurView(effect: nil)
    private let selection = UIView()
    private let gridButton = UIButton(type: .custom)
    private let previewButton = UIButton(type: .custom)
    private let startButton = UIButton(type: .custom)
    private let startBackground = LiveHomePreviewBlurView(effect: nil)
    private let startIcon = UIImageView(image: UIImage(named: "home_live_start"))
    private let startLabel = UILabel()
    private var mode: LiveHomeMode = .grid

    override init(frame: CGRect) {
        super.init(frame: frame)
        titleLabel.text = "home.live.title".localized
        titleLabel.textColor = .white
        titleLabel.font = .systemFont(ofSize: 24, weight: .semibold)
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.7
        titleLabel.accessibilityTraits.insert(.header)
        addSubview(titleLabel)

        selector.layer.cornerRadius = 11
        selector.clipsToBounds = true
        selector.isUserInteractionEnabled = false
        selectorBlur.isUserInteractionEnabled = false
        selectorBlur.accessibilityIdentifier = "home.live.mode.background"
        selector.addSubview(selectorBlur)
        selection.layer.cornerRadius = 8
        selector.addSubview(selection)
        addSubview(selector)

        for (button, key) in [(gridButton, "grid"), (previewButton, "preview")] {
            button.setTitle("home.live.mode.\(key)".localized, for: .normal)
            button.titleLabel?.adjustsFontSizeToFitWidth = true
            button.titleLabel?.minimumScaleFactor = 0.8
            button.accessibilityIdentifier = "home.live.mode.\(key)"
            addSubview(button)
        }
        gridButton.addTarget(self, action: #selector(selectGrid), for: .touchUpInside)
        previewButton.addTarget(self, action: #selector(selectPreview), for: .touchUpInside)

        startButton.accessibilityLabel = "home.live.start".localized
        startButton.accessibilityIdentifier = "home.live.start"
        startButton.addTarget(self, action: #selector(startLive), for: .touchUpInside)
        addSubview(startButton)
        startBackground.layer.cornerRadius = 10
        startBackground.layer.borderColor = UIColor.white.withAlphaComponent(0.10).cgColor
        startBackground.layer.borderWidth = 1
        startBackground.clipsToBounds = true
        startBackground.isUserInteractionEnabled = false
        startBackground.accessibilityIdentifier = "home.live.start.background"
        startButton.addSubview(startBackground)
        startIcon.contentMode = .scaleAspectFit
        startBackground.contentView.addSubview(startIcon)
        startLabel.text = "home.live.start".localized
        startLabel.textColor = UIColor.white.withAlphaComponent(0.9)
        startLabel.font = .systemFont(ofSize: 14, weight: .medium)
        startLabel.adjustsFontSizeToFitWidth = true
        startLabel.minimumScaleFactor = 0.8
        startBackground.contentView.addSubview(startLabel)
        setMode(.grid)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        let startWidth = max(80, min(100, ceil(startLabel.intrinsicContentSize.width) + 52))
        let selectorWidth = min(132, max(100, bounds.width - 248))
        startButton.frame = CGRect(x: bounds.width - 12 - startWidth, y: 6, width: startWidth, height: 44)
        startBackground.frame = startButton.bounds.insetBy(dx: 4, dy: 4)
        startIcon.frame = CGRect(x: 10, y: 9, width: 18, height: 18)
        startLabel.frame = CGRect(x: 34, y: 7, width: max(0, startBackground.bounds.width - 44), height: 22)
        selector.frame = CGRect(x: startButton.frame.minX - 12 - selectorWidth, y: 10, width: selectorWidth, height: 36)
        selectorBlur.frame = selector.bounds
        let segmentWidth = (selectorWidth - 8) / 2
        selection.frame = CGRect(x: mode == .grid ? 3 : segmentWidth + 5, y: 3, width: segmentWidth, height: 30)
        gridButton.frame = CGRect(x: selector.frame.minX, y: 6, width: selectorWidth / 2, height: 44)
        previewButton.frame = CGRect(x: gridButton.frame.maxX, y: 6, width: selectorWidth / 2, height: 44)
        titleLabel.frame = CGRect(x: 16, y: 10, width: max(0, selector.frame.minX - 28), height: 34)
    }

    func setMode(_ mode: LiveHomeMode) {
        self.mode = mode
        let isPreview = mode == .preview
        backgroundColor =
            isPreview
            ? .clear : UIColor(red: CGFloat(16) / 255, green: CGFloat(17) / 255, blue: CGFloat(22) / 255, alpha: 1)
        selector.backgroundColor =
            isPreview
            ? .clear : UIColor(red: CGFloat(32) / 255, green: CGFloat(35) / 255, blue: CGFloat(44) / 255, alpha: 1)
        selectorBlur.isHidden = !isPreview
        // Keep the live picture visible through the glass instead of stacking a dark material and dark tint.
        selectorBlur.setBlurEnabled(isPreview)
        selectorBlur.contentView.backgroundColor = UIColor.black.withAlphaComponent(0.08)
        selector.layer.borderColor = UIColor.white.withAlphaComponent(isPreview ? 0.12 : 0).cgColor
        selector.layer.borderWidth = isPreview ? 1 : 0
        selection.backgroundColor =
            isPreview
            ? UIColor.white.withAlphaComponent(0.14)
            : UIColor(red: CGFloat(66) / 255, green: CGFloat(71) / 255, blue: CGFloat(84) / 255, alpha: 1)
        startBackground.setBlurEnabled(isPreview)
        startBackground.contentView.backgroundColor =
            isPreview ? UIColor.black.withAlphaComponent(0.06) : UIColor.white.withAlphaComponent(0.05)
        for (button, selected) in [(gridButton, !isPreview), (previewButton, isPreview)] {
            button.titleLabel?.font = .systemFont(ofSize: 13, weight: selected ? .semibold : .medium)
            let color: UIColor =
                selected
                ? .white
                : isPreview
                    ? UIColor(white: 1, alpha: 0.78)
                    : UIColor(red: CGFloat(160) / 255, green: CGFloat(167) / 255, blue: CGFloat(181) / 255, alpha: 1)
            button.setTitleColor(color, for: .normal)
            button.setTitleColor(color, for: .disabled)
            if selected {
                button.accessibilityTraits.insert(.selected)
            } else {
                button.accessibilityTraits.remove(.selected)
            }
        }
        setNeedsLayout()
    }

    func setControlsEnabled(_ enabled: Bool) {
        for button in [gridButton, previewButton, startButton] {
            button.isEnabled = enabled
            button.alpha = enabled ? 1 : 0.55
        }
    }

    @objc private func startLive() { onStartLive?() }
    @objc private func selectGrid() { onModeChanged?(.grid) }
    @objc private func selectPreview() { onModeChanged?(.preview) }
}

/// Live, lightly blurred backgrounds for this header only; foreground content stays fully opaque.
private final class LiveHomePreviewBlurView: UIVisualEffectView {
    private var isBlurEnabled = false
    private var isApplicationActive = UIApplication.shared.applicationState != .background
    private var blurAnimator: UIViewPropertyAnimator?
    private var laidOutSize = CGSize.zero

    override init(effect: UIVisualEffect?) {
        super.init(effect: effect)
        NotificationCenter.default.addObserver(
            self, selector: #selector(applicationDidEnterBackground),
            name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(applicationDidBecomeActive), name: UIApplication.didBecomeActiveNotification,
            object: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        NotificationCenter.default.removeObserver(self)
        blurAnimator?.stopAnimation(true)
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        updateBlur()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard laidOutSize != bounds.size else { return }
        laidOutSize = bounds.size
        updateBlur(rebuild: true)
    }

    func setBlurEnabled(_ enabled: Bool) {
        guard isBlurEnabled != enabled else { return }
        isBlurEnabled = enabled
        updateBlur()
    }

    private func updateBlur(rebuild: Bool = false) {
        guard isBlurEnabled, isApplicationActive, window != nil, bounds.width > 0, bounds.height > 0 else {
            clearBlur()
            return
        }
        guard rebuild || blurAnimator == nil else { return }
        clearBlur()
        // UIKit does not expose a blur radius. Scrub a public light effect to keep its blur and tint subtle.
        let animator = UIViewPropertyAnimator(duration: 1, curve: .linear) { [weak self] in
            self?.effect = UIBlurEffect(style: .light)
        }
        animator.startAnimation()
        animator.pauseAnimation()
        animator.fractionComplete = 0.18
        blurAnimator = animator
    }

    private func clearBlur() {
        blurAnimator?.stopAnimation(true)
        blurAnimator = nil
        effect = nil
    }

    @objc private func applicationDidEnterBackground() {
        isApplicationActive = false
        updateBlur()
    }

    @objc private func applicationDidBecomeActive() {
        isApplicationActive = true
        updateBlur()
    }
}
