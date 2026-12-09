import UIKit
import SnapKit

final class CallKitPermissionDialog: UIView {

    static func show(kind: CallKitPermissionKind, onDismiss: @escaping (Bool) -> Void) {
        shared.enqueue(kind: kind, onDismiss: onDismiss)
    }

    static var appDisplayName: String {
        let info = Bundle.main.infoDictionary
        if let name = info?["CFBundleDisplayName"] as? String, !name.isEmpty { return name }
        return info?["CFBundleName"] as? String ?? ""
    }

    static func settingPath() -> String {
        String(format: CallKitResources.text("callkit.perm.path"), appDisplayName)
    }

    static func descriptionText(for kind: CallKitPermissionKind) -> NSAttributedString {
        let key = kind == .microphone ? "callkit.perm.mic_desc" : "callkit.perm.cam_desc"
        let format = CallKitResources.text(key)
        let path = settingPath()
        let prefix = format.components(separatedBy: "%@").first ?? ""
        let text = String(format: format, path)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineSpacing = 0
        paragraph.minimumLineHeight = 13 * 1.72
        paragraph.maximumLineHeight = 13 * 1.72
        let attributed = NSMutableAttributedString(string: text, attributes: [
            .font: UIFont.systemFont(ofSize: 13),
            .foregroundColor: CallKitTheme.permText,
            .paragraphStyle: paragraph,
        ])
        let range = NSRange(location: (prefix as NSString).length, length: (path as NSString).length)
        if NSMaxRange(range) <= (text as NSString).length {
            attributed.addAttributes([
                .font: UIFont.systemFont(ofSize: 13, weight: .semibold),
                .foregroundColor: CallKitTheme.brand,
            ], range: range)
        }
        return attributed
    }

    private static let shared = Presenter()

    private final class Presenter {
        private var queue: [(CallKitPermissionKind, (Bool) -> Void)] = []
        private var window: UIWindow?

        init() {
            NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification,
                                                   object: nil, queue: .main) { [weak self] _ in
                self?.presentNextIfNeeded()
            }
        }

        func enqueue(kind: CallKitPermissionKind, onDismiss: @escaping (Bool) -> Void) {
            queue.append((kind, onDismiss))
            presentNextIfNeeded()
        }

        private func presentNextIfNeeded() {
            guard window == nil, !queue.isEmpty else { return }
            guard let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive })
            else { return }
            let (kind, onDismiss) = queue.removeFirst()
            let window = UIWindow(windowScene: scene)
            window.windowLevel = .alert + 2
            window.backgroundColor = .clear
            let controller = UIViewController()
            controller.view.backgroundColor = .clear
            window.rootViewController = controller
            self.window = window
            let dialog = CallKitPermissionDialog(kind: kind) { [weak self] continueNext in
                guard let self else { return }
                self.window?.isHidden = true
                self.window?.rootViewController = nil
                self.window = nil
                onDismiss(continueNext)
                self.presentNextIfNeeded()
            }
            controller.view.addSubview(dialog)
            dialog.snp.makeConstraints { $0.edges.equalToSuperview() }
            window.makeKeyAndVisible()
            dialog.playEntrance()
        }
    }

    private let blurView = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterialDark))
    private let dim = UIView()
    private let shadowContainer = UIView()
    private let card = UIView()
    private let cardGradient = CAGradientLayer()
    private let glow = CAGradientLayer()
    private let onClose: (Bool) -> Void
    private var didClose = false

    private init(kind: CallKitPermissionKind, onClose: @escaping (Bool) -> Void) {
        self.onClose = onClose
        super.init(frame: .zero)

        dim.backgroundColor = CallKitTheme.permMask
        addSubview(blurView)
        addSubview(dim)
        blurView.snp.makeConstraints { $0.edges.equalToSuperview() }
        dim.snp.makeConstraints { $0.edges.equalToSuperview() }

        addSubview(shadowContainer)
        shadowContainer.addSubview(card)
        card.clipsToBounds = true
        card.layer.cornerRadius = 26
        card.backgroundColor = CallKitTheme.permCardTop
        cardGradient.colors = [CallKitTheme.permCardTop.cgColor, CallKitTheme.permCardBottom.cgColor]
        cardGradient.startPoint = CGPoint(x: 0.5, y: 0)
        cardGradient.endPoint = CGPoint(x: 0.5, y: 1)
        cardGradient.cornerRadius = 26
        cardGradient.borderWidth = 1
        cardGradient.borderColor = UIColor.white.withAlphaComponent(0.65).cgColor
        card.layer.addSublayer(cardGradient)
        glow.type = .radial
        glow.colors = [CallKitTheme.brand.withAlphaComponent(0.20).cgColor,
                       CallKitTheme.brand.withAlphaComponent(0).cgColor]
        glow.startPoint = CGPoint(x: 0.5, y: 0.5)
        glow.endPoint = CGPoint(x: 1, y: 0.5)
        card.layer.addSublayer(glow)
        shadowContainer.layer.shadowColor = CallKitTheme.permCardShadow.cgColor
        shadowContainer.layer.shadowOpacity = 1
        shadowContainer.layer.shadowRadius = 30
        shadowContainer.layer.shadowOffset = CGSize(width: 0, height: 26)

        shadowContainer.snp.makeConstraints {
            $0.center.equalToSuperview()
            $0.leading.greaterThanOrEqualToSuperview().offset(30)
            $0.trailing.lessThanOrEqualToSuperview().offset(-30)
            $0.width.lessThanOrEqualTo(260)
            $0.width.equalTo(260).priority(.high)
        }
        card.snp.makeConstraints { $0.edges.equalToSuperview() }

        let badge = UIView()
        badge.layer.cornerRadius = 19
        let badgeGradient = CAGradientLayer()
        badgeGradient.colors = [CallKitTheme.permCardTop.cgColor, CallKitTheme.permBadgeTint.cgColor]
        badgeGradient.startPoint = CGPoint(x: 0, y: 0)
        badgeGradient.endPoint = CGPoint(x: 1, y: 1)
        badgeGradient.cornerRadius = 19
        badge.layer.addSublayer(badgeGradient)
        badge.layer.shadowColor = CallKitTheme.brand.withAlphaComponent(0.20).cgColor
        badge.layer.shadowOpacity = 1
        badge.layer.shadowRadius = 11
        badge.layer.shadowOffset = CGSize(width: 0, height: 10)
        let halo = UIView()
        halo.backgroundColor = CallKitTheme.brand.withAlphaComponent(0.06)
        halo.layer.cornerRadius = 26
        card.addSubview(halo)
        card.addSubview(badge)
        halo.snp.makeConstraints {
            $0.center.equalTo(badge)
            $0.width.height.equalTo(70)
        }
        badge.snp.makeConstraints {
            $0.top.equalToSuperview().offset(26)
            $0.centerX.equalToSuperview()
            $0.width.height.equalTo(56)
        }
        badge.layoutIfNeeded()
        badgeGradient.frame = CGRect(x: 0, y: 0, width: 56, height: 56)

        let icon = UIImageView(image: CallKitResources.image(
            named: kind == .microphone ? "callkit_icon_mic" : "callkit_icon_perm_cam"
        )?.withRenderingMode(.alwaysTemplate))
        icon.tintColor = CallKitTheme.brand
        icon.contentMode = .scaleAspectFit
        badge.addSubview(icon)
        icon.snp.makeConstraints {
            $0.center.equalToSuperview()
            $0.width.height.equalTo(26)
        }

        let title = UILabel()
        title.text = CallKitResources.text("callkit.perm.title")
        title.font = UIFont.systemFont(ofSize: 17, weight: .semibold)
        title.textColor = CallKitTheme.permTitle
        title.textAlignment = .center
        if let attributed = title.attributedText?.mutableCopy() as? NSMutableAttributedString {
            attributed.addAttribute(.kern, value: 0.2, range: NSRange(location: 0, length: attributed.length))
            title.attributedText = attributed
        }
        card.addSubview(title)
        title.snp.makeConstraints {
            $0.top.equalTo(badge.snp.bottom).offset(16)
            $0.leading.trailing.equalToSuperview().inset(22)
        }

        let descriptionLabel = UILabel()
        descriptionLabel.numberOfLines = 0
        descriptionLabel.attributedText = Self.descriptionText(for: kind)
        card.addSubview(descriptionLabel)
        descriptionLabel.snp.makeConstraints {
            $0.top.equalTo(title.snp.bottom).offset(10)
            $0.leading.trailing.equalToSuperview().inset(22)
        }

        let actions = UIView()
        card.addSubview(actions)
        actions.snp.makeConstraints {
            $0.top.equalTo(descriptionLabel.snp.bottom).offset(22)
            $0.leading.trailing.bottom.equalToSuperview()
            $0.height.equalTo(53)
        }
        let topLine = UIView()
        topLine.backgroundColor = CallKitTheme.permLine
        actions.addSubview(topLine)
        topLine.snp.makeConstraints {
            $0.top.leading.trailing.equalToSuperview()
            $0.height.equalTo(1)
        }
        let middleLine = UIView()
        middleLine.backgroundColor = CallKitTheme.permLine
        actions.addSubview(middleLine)
        middleLine.snp.makeConstraints {
            $0.centerX.equalToSuperview()
            $0.top.bottom.equalToSuperview()
            $0.width.equalTo(1)
        }

        let cancelButton = makeButton(title: CallKitResources.text("callkit.perm.cancel"),
                                      color: CallKitTheme.permText, weight: .medium)
        let settingsButton = makeButton(title: CallKitResources.text("callkit.perm.go"),
                                        color: CallKitTheme.brand, weight: .semibold)
        actions.addSubview(cancelButton)
        actions.addSubview(settingsButton)
        cancelButton.snp.makeConstraints {
            $0.leading.top.bottom.equalToSuperview()
            $0.trailing.equalTo(middleLine.snp.leading)
        }
        settingsButton.snp.makeConstraints {
            $0.trailing.top.bottom.equalToSuperview()
            $0.leading.equalTo(middleLine.snp.trailing)
        }
        cancelButton.addTarget(self, action: #selector(cancel), for: .touchUpInside)
        settingsButton.addTarget(self, action: #selector(openSettings), for: .touchUpInside)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        cardGradient.frame = card.bounds
        glow.frame = CGRect(x: (card.bounds.width - 230) / 2, y: -66, width: 230, height: 150)
    }

    private func makeButton(title: String, color: UIColor, weight: UIFont.Weight) -> UIButton {
        let button = UIButton(type: .custom)
        button.setTitle(title, for: .normal)
        button.setTitleColor(color, for: .normal)
        button.titleLabel?.font = UIFont.systemFont(ofSize: 15, weight: weight)
        button.setBackgroundImage(image(with: CallKitTheme.brand.withAlphaComponent(0.07)), for: .highlighted)
        return button
    }

    private func image(with color: UIColor) -> UIImage? {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1))
        return renderer.image { context in
            color.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        }
    }

    private var animationDuration: TimeInterval {
        UIAccessibility.isReduceMotionEnabled ? 0 : 1
    }

    fileprivate func playEntrance() {
        let factor = animationDuration
        if factor == 0 { return }
        blurView.alpha = 0
        dim.alpha = 0
        shadowContainer.transform = CGAffineTransform(translationX: 0, y: 12).scaledBy(x: 0.94, y: 0.94)
        UIView.animate(withDuration: 0.2) {
            self.blurView.alpha = 1
            self.dim.alpha = 1
        }
        let timing = UICubicTimingParameters(controlPoint1: CGPoint(x: 0.22, y: 1.16),
                                             controlPoint2: CGPoint(x: 0.36, y: 1))
        let animator = UIViewPropertyAnimator(duration: 0.26, timingParameters: timing)
        animator.addAnimations { self.shadowContainer.transform = .identity }
        animator.startAnimation()
    }

    @objc private func openSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
        close(continueNext: true)
    }

    @objc private func cancel() {
        close(continueNext: false)
    }

    private func close(continueNext: Bool) {
        guard !didClose else { return }
        didClose = true
        if animationDuration == 0 {
            onClose(continueNext)
            return
        }
        UIView.animate(withDuration: 0.2, animations: {
            self.alpha = 0
        }, completion: { _ in
            self.onClose(continueNext)
        })
    }
}
