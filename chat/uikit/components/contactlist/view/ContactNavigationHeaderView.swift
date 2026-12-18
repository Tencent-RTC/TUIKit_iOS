import Foundation
import UIKit
import Combine
import SnapKit

final class ContactNavigationRowView: UIView {
    var onTap: (() -> Void)?

    private static let rowHeight: CGFloat = MetricsScheme.contactItemH

    private static let horizontalPadding: CGFloat = CGFloat(SpacingScheme.bubbleSpacing)

    private static let iconSize: CGFloat = MetricsScheme.contactAvatar

    private static let iconTextSpacing: CGFloat = CGFloat(SpacingScheme.iconIconSpacing)

    private static let badgeSize: CGFloat = MetricsScheme.badgeH

    private static let badgeMaxCount = 99

    private let iconView = UIImageView()

    private let titleLabel = UILabel()

    private let badgeLabel = UILabel()

    init(title: String, icon: UIImage?) {
        super.init(frame: .zero)
        iconView.image = icon
        titleLabel.text = title
        constructViewHierarchy()
        activateConstraints(hasIcon: icon != nil)
        bindInteraction()
        setupViewStyle()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func updateBadge(_ count: Int) {
        if count > 0 {
            badgeLabel.text = count > Self.badgeMaxCount ? "\(Self.badgeMaxCount)+" : "\(count)"
            badgeLabel.isHidden = false
        } else {
            badgeLabel.isHidden = true
        }
    }

    private func constructViewHierarchy() {
        addSubview(iconView)
        addSubview(titleLabel)
        addSubview(badgeLabel)
    }

    private func activateConstraints(hasIcon: Bool) {
        snp.makeConstraints { make in
            make.height.equalTo(Self.rowHeight)
        }
        if hasIcon {
            iconView.snp.makeConstraints { make in
                make.leading.equalToSuperview().offset(Self.horizontalPadding)
                make.centerY.equalToSuperview()
                make.width.height.equalTo(Self.iconSize)
            }
            titleLabel.snp.makeConstraints { make in
                make.leading.equalTo(iconView.snp.trailing).offset(Self.iconTextSpacing)
                make.centerY.equalToSuperview()
            }
        } else {
            iconView.isHidden = true
            titleLabel.snp.makeConstraints { make in
                make.leading.equalToSuperview().offset(Self.horizontalPadding)
                make.centerY.equalToSuperview()
            }
        }
        badgeLabel.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-Self.horizontalPadding)
            make.centerY.equalToSuperview()
            make.width.height.equalTo(Self.badgeSize)
        }
    }

    private func bindInteraction() {
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        addGestureRecognizer(tap)
    }

    private func setupViewStyle() {
        let colors = TUIChatKitTheme.colors
        backgroundColor = colors.listColorDefault
        titleLabel.font = FontScheme.fontBody
        titleLabel.textColor = colors.textColorPrimary
        badgeLabel.font = FontScheme.fontCaption
        badgeLabel.textColor = colors.textColorButton
        badgeLabel.backgroundColor = colors.buttonColorHangupDefault
        badgeLabel.textAlignment = .center
        badgeLabel.layer.cornerRadius = Self.badgeSize / 2
        badgeLabel.layer.masksToBounds = true
        badgeLabel.isHidden = true
    }

    @objc private func handleTap() {
        onTap?()
    }
}

final class ContactNavigationHeaderView: UIView {
    private static let dividerHeight: CGFloat = MetricsScheme.hairline

    private static let dividerLeadingInset: CGFloat = 68

    private let stackView = UIStackView()

    private var badgeCancellables = Set<AnyCancellable>()

    init() {
        super.init(frame: .zero)
        constructViewHierarchy()
        activateConstraints()
        setupViewStyle()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // Built-in entries drawn as a brand-colored tile with a white glyph; the tile follows the primary color.
    private static let brandTileIconNames: Set<String> = ["contact_my_group"]

    func setItems(_ items: [ContactCustomItem]) {
        badgeCancellables.removeAll()
        stackView.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (index, item) in items.enumerated() {
            var icon = AtomicXChatResources.image(named: item.iconName)
            if Self.brandTileIconNames.contains(item.iconName) {
                icon = icon?.tintedKeepingWhite(TUIChatKitTheme.colors.buttonColorPrimaryDefault)
            }
            let row = ContactNavigationRowView(title: item.title, icon: icon)
            row.onTap = item.onClick
            if let badgeCount = item.badgeCount {
                badgeCount
                    .receive(on: DispatchQueue.main)
                    .sink { [weak row] count in
                        row?.updateBadge(count)
                    }
                    .store(in: &badgeCancellables)
            }
            stackView.addArrangedSubview(row)
            if index < items.count - 1 {
                stackView.addArrangedSubview(makeDivider())
            }
        }
    }

    private func constructViewHierarchy() {
        stackView.axis = .vertical
        stackView.spacing = 0
        addSubview(stackView)
    }

    private func makeDivider() -> UIView {
        let divider = UIView()
        divider.backgroundColor = TUIChatKitTheme.colors.strokeColorSecondary
        divider.snp.makeConstraints { make in
            make.height.equalTo(Self.dividerHeight)
        }
        let insetWrapper = UIView()
        insetWrapper.addSubview(divider)
        divider.snp.makeConstraints { make in
            make.top.bottom.trailing.equalToSuperview()
            make.leading.equalToSuperview().offset(Self.dividerLeadingInset)
        }
        return insetWrapper
    }

    private func activateConstraints() {
        stackView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
    }

    private func setupViewStyle() {
        backgroundColor = TUIChatKitTheme.colors.listColorDefault
    }
}