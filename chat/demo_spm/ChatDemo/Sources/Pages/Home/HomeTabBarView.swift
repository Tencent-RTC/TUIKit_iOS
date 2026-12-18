import UIKit

/// 底部 tab 栏的自定义实现（对齐 Android MainActivity 的 demo_bottomNav）：
/// 铺满整行、均分各 item、顶部 0.5pt 分割线，不使用系统 UITabBar（iOS 26 起系统样式是悬浮胶囊）。
internal final class HomeTabBarView: UIView {
    /// 不含底部安全区的内容高度，与 Android demo_tab_bar_height 一致。
    internal static let contentHeight: CGFloat = 49

    internal var onSelectItem: ((Int) -> Void)?

    internal var itemCount: Int { itemViews.count }

    /// 底部安全区高度：背景延伸到屏幕底边，图标与文字仍留在内容区内（对齐 Android 的 bottom padding）。
    internal var bottomInset: CGFloat = 0 {
        didSet {
            guard oldValue != bottomInset else { return }
            heightConstraint?.constant = Self.contentHeight + bottomInset
        }
    }

    private let contentView = UIView()
    private let stackView = UIStackView()
    private let dividerView = UIView()
    private var itemViews: [HomeTabItemView] = []
    private var heightConstraint: NSLayoutConstraint?

    internal override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.translatesAutoresizingMaskIntoConstraints = false
        stackView.translatesAutoresizingMaskIntoConstraints = false
        dividerView.translatesAutoresizingMaskIntoConstraints = false
        stackView.axis = .horizontal
        stackView.distribution = .fillEqually
        stackView.alignment = .fill
        addSubview(contentView)
        contentView.addSubview(stackView)
        addSubview(dividerView)
        let heightConstraint = heightAnchor.constraint(equalToConstant: Self.contentHeight)
        self.heightConstraint = heightConstraint
        NSLayoutConstraint.activate([
            heightConstraint,
            contentView.topAnchor.constraint(equalTo: topAnchor),
            contentView.leadingAnchor.constraint(equalTo: leadingAnchor),
            contentView.trailingAnchor.constraint(equalTo: trailingAnchor),
            contentView.heightAnchor.constraint(equalToConstant: Self.contentHeight),
            stackView.topAnchor.constraint(equalTo: contentView.topAnchor),
            stackView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),
            stackView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            dividerView.topAnchor.constraint(equalTo: topAnchor),
            dividerView.leadingAnchor.constraint(equalTo: leadingAnchor),
            dividerView.trailingAnchor.constraint(equalTo: trailingAnchor),
            dividerView.heightAnchor.constraint(equalToConstant: 1 / UIScreen.main.scale)
        ])
        clipsToBounds = false
    }

    internal required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    internal func setTitles(_ titles: [String]) {
        itemViews.forEach { $0.removeFromSuperview() }
        itemViews = titles.enumerated().map { index, title in
            let item = HomeTabItemView(title: title)
            item.addAction(UIAction { [weak self] _ in self?.onSelectItem?(index) }, for: .touchUpInside)
            stackView.addArrangedSubview(item)
            return item
        }
    }

    internal func setIcons(normal: [UIImage?], selected: [UIImage?]) {
        for (index, item) in itemViews.enumerated() {
            item.setImages(
                normal: index < normal.count ? normal[index] : nil,
                selected: index < selected.count ? selected[index] : nil
            )
        }
    }

    internal func setSelectedIndex(_ index: Int) {
        for (itemIndex, item) in itemViews.enumerated() {
            item.isSelected = itemIndex == index
        }
    }

    internal func applyStyle(
        background: UIColor,
        divider: UIColor,
        normalTitleColor: UIColor,
        selectedTitleColor: UIColor,
        titleFont: UIFont
    ) {
        backgroundColor = background
        dividerView.backgroundColor = divider
        for item in itemViews {
            item.applyStyle(normalTitleColor: normalTitleColor, selectedTitleColor: selectedTitleColor, titleFont: titleFont)
        }
    }

    /// 图标在 `coordinateSpace` 中的位置，供未读角标定位。
    internal func iconFrame(at index: Int, in coordinateSpace: UIView) -> CGRect? {
        guard itemViews.indices.contains(index) else { return nil }
        layoutIfNeeded()
        let frame = itemViews[index].iconFrame(in: coordinateSpace)
        return frame.width > 0 && frame.height > 0 ? frame : nil
    }
}

internal final class HomeTabItemView: UIControl {
    private static let iconSize: CGFloat = 28
    private static let topPadding: CGFloat = 6
    private static let iconTitleGap: CGFloat = 2

    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private var normalImage: UIImage?
    private var selectedImage: UIImage?
    private var normalTitleColor: UIColor = .label
    private var selectedTitleColor: UIColor = .label

    internal override var isSelected: Bool {
        didSet { refreshAppearance() }
    }

    internal init(title: String) {
        super.init(frame: .zero)
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.contentMode = .scaleAspectFit
        iconView.isUserInteractionEnabled = false
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.text = title
        titleLabel.textAlignment = .center
        titleLabel.isUserInteractionEnabled = false
        addSubview(iconView)
        addSubview(titleLabel)
        NSLayoutConstraint.activate([
            iconView.topAnchor.constraint(equalTo: topAnchor, constant: Self.topPadding),
            iconView.centerXAnchor.constraint(equalTo: centerXAnchor),
            iconView.widthAnchor.constraint(equalToConstant: Self.iconSize),
            iconView.heightAnchor.constraint(equalToConstant: Self.iconSize),
            titleLabel.topAnchor.constraint(equalTo: iconView.bottomAnchor, constant: Self.iconTitleGap),
            titleLabel.centerXAnchor.constraint(equalTo: centerXAnchor),
            titleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 2),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -2)
        ])
        isAccessibilityElement = true
        accessibilityLabel = title
        accessibilityTraits = .button
    }

    internal required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    internal func setImages(normal: UIImage?, selected: UIImage?) {
        normalImage = normal
        selectedImage = selected
        refreshAppearance()
    }

    internal func applyStyle(normalTitleColor: UIColor, selectedTitleColor: UIColor, titleFont: UIFont) {
        self.normalTitleColor = normalTitleColor
        self.selectedTitleColor = selectedTitleColor
        titleLabel.font = titleFont
        refreshAppearance()
    }

    internal func iconFrame(in coordinateSpace: UIView) -> CGRect {
        iconView.convert(iconView.bounds, to: coordinateSpace)
    }

    private func refreshAppearance() {
        iconView.image = isSelected ? (selectedImage ?? normalImage) : normalImage
        titleLabel.textColor = isSelected ? selectedTitleColor : normalTitleColor
        accessibilityTraits = isSelected ? [.button, .selected] : .button
    }
}
