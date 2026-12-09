import UIKit

enum BroadcastType: String, CaseIterable { case video, voice, game }

/// App-owned selector from Ardot 5074:2828. LiveKit only hosts this view in its prepare accessory slot.
final class BroadcastTypeBarView: UIView {
    var onSelect: ((BroadcastType) -> Void)?

    private var selectedType: BroadcastType = .video
    private var buttons: [UIButton] = []
    private let indicator = CAGradientLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        for type in BroadcastType.allCases {
            let button = UIButton(type: .custom)
            button.setTitle("home.live.broadcast.\(type.rawValue)".localized, for: .normal)
            button.titleLabel?.adjustsFontSizeToFitWidth = true
            button.titleLabel?.minimumScaleFactor = 0.8
            button.titleEdgeInsets = UIEdgeInsets(top: 0, left: 0, bottom: 8, right: 0)
            button.accessibilityIdentifier = "home.live.broadcast.\(type.rawValue)"
            if type == .game { button.accessibilityHint = "home.live.broadcast.game_unavailable".localized }
            button.addAction(UIAction { [weak self] _ in self?.onSelect?(type) }, for: .touchUpInside)
            addSubview(button)
            buttons.append(button)
        }
        indicator.colors = [
            UIColor(red: CGFloat(0.20), green: CGFloat(0.55), blue: CGFloat(1), alpha: 1).cgColor,
            UIColor(red: CGFloat(0.35), green: CGFloat(0.88), blue: CGFloat(1), alpha: 1).cgColor,
        ]
        indicator.startPoint = CGPoint(x: 0, y: 0.5)
        indicator.endPoint = CGPoint(x: 1, y: 0.5)
        indicator.cornerRadius = 1.5
        layer.addSublayer(indicator)
        select(.video)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var intrinsicContentSize: CGSize { CGSize(width: 232, height: 48) }

    override func layoutSubviews() {
        super.layoutSubviews()
        let contentWidth = min(232, bounds.width)
        let gap: CGFloat = bounds.width >= 232 ? 20 : 8
        let buttonWidth = max(0, (contentWidth - gap * 2) / 3)
        let startX = (bounds.width - contentWidth) / 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, button) in buttons.enumerated() {
            button.frame = CGRect(
                x: startX + CGFloat(index) * (buttonWidth + gap), y: 0, width: buttonWidth, height: bounds.height)
            if BroadcastType.allCases[index] == selectedType {
                indicator.frame = CGRect(x: button.frame.midX - 12, y: 40, width: 24, height: 3)
            }
        }
        CATransaction.commit()
    }

    func select(_ type: BroadcastType) {
        selectedType = type
        let secondary = UIColor(red: CGFloat(139) / 255, green: CGFloat(144) / 255, blue: CGFloat(160) / 255, alpha: 1)
        for (index, button) in buttons.enumerated() {
            let selected = BroadcastType.allCases[index] == type
            button.titleLabel?.font = .systemFont(ofSize: 18, weight: selected ? .semibold : .medium)
            button.setTitleColor(selected ? .white : secondary, for: .normal)
            button.accessibilityTraits = selected ? [.button, .selected] : [.button]
        }
        setNeedsLayout()
    }
}
