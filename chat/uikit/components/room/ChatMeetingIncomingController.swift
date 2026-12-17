import UIKit
import SnapKit

internal final class ChatMeetingIncomingController: UIViewController {
    var onAccept: (() -> Void)?
    var onDecline: (() -> Void)?
    private let inviter = UILabel()
    private let titleLabel = UILabel()
    private let details = UILabel()
    private let slider = JoinSlider()
    private let decline = ExpandedHitButton(type: .custom)
    private let roomTitle: String

    init(roomTitle: String) {
        self.roomTitle = roomTitle
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
        overrideUserInterfaceStyle = .dark
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }

    override func viewDidLoad() {
        super.viewDidLoad()
        let spacing = TUIChatKitTheme.spacing
        let fonts = TUIChatKitTheme.fonts
        view.backgroundColor = .secondarySystemBackground
        view.clipsToBounds = true
        inviter.font = fonts.caption2Regular
        inviter.textColor = .secondaryLabel
        titleLabel.font = fonts.body2Medium
        titleLabel.textColor = .label
        titleLabel.text = roomTitle
        titleLabel.accessibilityTraits.insert(.header)
        details.font = fonts.caption2Regular
        details.textColor = .secondaryLabel
        for label in [inviter, titleLabel, details] {
            label.textAlignment = .center
            label.numberOfLines = 2
        }
        let descriptionStack = UIStackView(arrangedSubviews: [titleLabel, details])
        descriptionStack.axis = .vertical
        descriptionStack.spacing = CGFloat(spacing.smallSpacing)
        view.addSubview(inviter)
        view.addSubview(descriptionStack)
        view.addSubview(slider)
        view.addSubview(decline)
        let safe = view.safeAreaLayoutGuide
        inviter.snp.makeConstraints {
            $0.top.equalTo(safe).offset(spacing.largeSpacing).priority(.high)
            $0.top.greaterThanOrEqualTo(safe).offset(spacing.smallSpacing)
            $0.leading.trailing.equalTo(safe).inset(spacing.normalSpacing)
        }
        descriptionStack.snp.makeConstraints {
            $0.leading.trailing.equalTo(safe).inset(spacing.normalSpacing)
            $0.top.equalTo(inviter.snp.bottom).offset(spacing.maxSpacing + spacing.normalSpacing).priority(.high)
            $0.top.greaterThanOrEqualTo(inviter.snp.bottom).offset(spacing.smallSpacing)
            $0.bottom.lessThanOrEqualTo(slider.snp.top).offset(-spacing.bubbleSpacing)
        }
        slider.snp.makeConstraints {
            $0.centerX.equalTo(safe)
            $0.width.equalTo(spacing.maxSpacing * 3).priority(.high)
            $0.leading.greaterThanOrEqualTo(safe).offset(spacing.normalSpacing)
            $0.trailing.lessThanOrEqualTo(safe).offset(-spacing.normalSpacing)
            $0.height.equalTo(spacing.maxSpacing)
            $0.bottom.equalTo(decline.snp.top).offset(-spacing.titleSpacing)
        }
        decline.titleLabel?.font = fonts.caption2Regular
        decline.setTitle(meetingText("CallDecline"), for: .normal)
        decline.setTitleColor(.label, for: .normal)
        decline.snp.makeConstraints {
            $0.centerX.equalTo(safe)
            $0.bottom.equalTo(safe).offset(-spacing.largeSpacing)
            $0.height.equalTo(spacing.cardSpacing + spacing.iconTextSpacing)
        }
        decline.addAction(UIAction { [weak self] _ in self?.onDecline?() }, for: .touchUpInside)
        slider.onAccept = { [weak self] in self?.onAccept?() }
    }

    func setDetails(caller: String, owner: String, count: Int) {
        loadViewIfNeeded()
        inviter.text = caller.isEmpty ? meetingText("CallIncoming") : String(format: meetingText("CallInviterFormat"), caller)
        let host = owner.isEmpty ? nil : String(format: meetingText("CallHostFormat"), owner)
        let participants = count > 0 ? String(format: meetingText("CountFormat"), count) : nil
        details.text = [host, participants].compactMap { $0 }.joined(separator: "  ·  ")
        details.isHidden = details.text?.isEmpty != false
    }

    func setResponding(_ responding: Bool) {
        slider.setResponding(responding)
        decline.isEnabled = !responding
    }
}

private final class JoinSlider: UIControl {
    var onAccept: (() -> Void)?
    private let label = UILabel()
    private let thumb = UIImageView(image: UIImage(systemName: "arrow.right"))
    private var progress: CGFloat = 0
    private let inset = CGFloat(TUIChatKitTheme.spacing.iconTextSpacing)

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .tertiarySystemBackground
        label.textColor = .label
        label.font = TUIChatKitTheme.fonts.caption2Regular
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.75
        label.textAlignment = .center
        addSubview(label)
        thumb.tintColor = TUIChatKitTheme.colors.textColorButton
        thumb.backgroundColor = TUIChatKitTheme.colors.buttonColorAccept
        thumb.contentMode = .center
        thumb.preferredSymbolConfiguration = UIImage.SymbolConfiguration(font: TUIChatKitTheme.fonts.body2Medium)
        thumb.isUserInteractionEnabled = true
        thumb.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(drag(_:))))
        addSubview(thumb)
        isAccessibilityElement = true
        accessibilityTraits = .button
        setTitle(meetingText("CallSlide"))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func setTitle(_ title: String) {
        label.text = title
        accessibilityLabel = title
    }

    func setResponding(_ responding: Bool) {
        isEnabled = !responding
        accessibilityTraits = responding ? [.button, .notEnabled] : .button
        thumb.isHidden = responding
        progress = 0
        setTitle(meetingText(responding ? "Joining" : "CallSlide"))
        setNeedsLayout()
    }

    private var diameter: CGFloat { max(0, bounds.height - inset * 2) }
    private var travel: CGFloat { max(0, bounds.width - diameter - inset * 2) }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
        label.frame = thumb.isHidden ? bounds : CGRect(x: diameter + inset * 2, y: 0, width: travel, height: bounds.height)
        thumb.frame = CGRect(x: inset + travel * progress, y: inset, width: diameter, height: diameter)
        thumb.layer.cornerRadius = diameter / 2
        label.alpha = 1 - progress
    }

    override func accessibilityActivate() -> Bool {
        guard isEnabled else { return false }
        onAccept?()
        return true
    }

    @objc private func drag(_ gesture: UIPanGestureRecognizer) {
        guard isEnabled, travel > 0 else { return }
        switch gesture.state {
        case .changed:
            progress = min(1, max(0, gesture.translation(in: self).x / travel))
            setNeedsLayout()
        case .ended, .cancelled, .failed:
            let accepted = gesture.state == .ended && progress >= 0.8
            progress = accepted ? 1 : 0
            UIView.animate(withDuration: 0.18) { self.layoutSubviews() }
            if accepted { onAccept?() }
        default:
            break
        }
    }
}
