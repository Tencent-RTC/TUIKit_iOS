import UIKit

enum HomeTab: Int { case meeting, live, call, messages, profile }

private func homeTabUsesDarkContent(_ tab: HomeTab, isDarkAppearance: Bool) -> Bool {
    tab == .live || (tab == .meeting && isDarkAppearance)
}

// Ardot 5074:2217：56pt 内容区，系统 Home Indicator 安全区由宿主保留。
final class HomeTabBar: UIView {
    var onSelectTab: ((HomeTab) -> Void)?
    private var buttons: [UIButton] = []
    private let unreadBadge = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        let stack = UIStackView()
        stack.axis = .horizontal
        stack.distribution = .fillEqually
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        for (index, key) in ["meeting", "live", "call", "messages", "profile"].enumerated() {
            let button = UIButton(type: .custom)
            button.tag = index
            button.setTitle("home.tab.\(key)".localized, for: .normal)
            button.titleLabel?.adjustsFontSizeToFitWidth = true
            button.titleLabel?.minimumScaleFactor = 0.7
            button.accessibilityIdentifier = "home.tab.\(key)"
            button.addTarget(self, action: #selector(selectTab), for: .touchUpInside)
            stack.addArrangedSubview(button)
            buttons.append(button)
        }
        unreadBadge.backgroundColor = UIColor("F33A50")
        unreadBadge.textColor = .white
        unreadBadge.font = .systemFont(ofSize: 10, weight: .semibold)
        unreadBadge.textAlignment = .center
        unreadBadge.layer.cornerRadius = 8
        unreadBadge.clipsToBounds = true
        unreadBadge.isHidden = true
        unreadBadge.isUserInteractionEnabled = false
        unreadBadge.isAccessibilityElement = false
        unreadBadge.translatesAutoresizingMaskIntoConstraints = false
        let messagesButton = buttons[HomeTab.messages.rawValue]
        messagesButton.addSubview(unreadBadge)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
            unreadBadge.leadingAnchor.constraint(equalTo: messagesButton.centerXAnchor, constant: 12),
            unreadBadge.bottomAnchor.constraint(equalTo: messagesButton.centerYAnchor, constant: -3),
            unreadBadge.heightAnchor.constraint(equalToConstant: 16),
            unreadBadge.widthAnchor.constraint(greaterThanOrEqualToConstant: 20),
        ])
        setSelectedTab(.live)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setSelectedTab(_ tab: HomeTab, backgroundColor: UIColor? = nil, isDarkAppearance: Bool? = nil) {
        let usesDarkContent = homeTabUsesDarkContent(
            tab, isDarkAppearance: isDarkAppearance ?? (traitCollection.userInterfaceStyle == .dark))
        let isLight = !usesDarkContent
        self.backgroundColor =
            backgroundColor
            ?? (isLight
                ? UIColor("EBEDF5")
                : UIColor(red: CGFloat(16) / 255, green: CGFloat(17) / 255, blue: CGFloat(22) / 255, alpha: 1))
        let selectedColor: UIColor =
            usesDarkContent
            ? .white
            : UIColor(red: CGFloat(23) / 255, green: CGFloat(24) / 255, blue: CGFloat(34) / 255, alpha: 1)
        let unselectedColor =
            isLight
            ? UIColor(red: CGFloat(103) / 255, green: CGFloat(104) / 255, blue: CGFloat(111) / 255, alpha: 1)
            : UIColor(red: CGFloat(140) / 255, green: CGFloat(147) / 255, blue: CGFloat(161) / 255, alpha: 1)
        for button in buttons {
            let selected = button.tag == tab.rawValue
            button.titleLabel?.font = .systemFont(ofSize: selected ? 17 : 16, weight: selected ? .semibold : .medium)
            button.setTitleColor(selected ? selectedColor : unselectedColor, for: .normal)
            button.setTitleColor(selected ? selectedColor : unselectedColor, for: .disabled)
            if selected {
                button.accessibilityTraits.insert(.selected)
            } else {
                button.accessibilityTraits.remove(.selected)
            }
        }
    }

    func setUnreadCount(_ count: Int) {
        unreadBadge.text = count > 99 ? " 99+ " : " \(count) "
        unreadBadge.isHidden = count <= 0
        buttons[HomeTab.messages.rawValue].accessibilityValue = count > 0 ? String(count) : nil
    }

    @objc private func selectTab(_ sender: UIButton) {
        guard let tab = HomeTab(rawValue: sender.tag) else { return }
        onSelectTab?(tab)
    }
}
