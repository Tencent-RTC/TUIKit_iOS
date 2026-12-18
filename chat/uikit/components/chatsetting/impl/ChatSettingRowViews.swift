import Foundation
import UIKit
import SnapKit

// MARK: - Row Views（规格对齐 Android SettingRowNavigate / SettingRowToggle / ActionItem 行）

final class ChatSettingRowView: UIControl {
    enum Accessory {
        case none
        case arrow
        case edit
    }

    override var isEnabled: Bool {
        didSet { isUserInteractionEnabled = isEnabled }
    }

    private static let horizontalPadding: CGFloat = MetricsScheme.screenPaddingH

    private static let verticalPadding: CGFloat = 12

    private static let rowMinHeight: CGFloat = MetricsScheme.settingCellH

    private static let accessorySize: CGFloat = 16

    private static let accessoryLeadingGap: CGFloat = CGFloat(SpacingScheme.smallSpacing)

    private static let titleTrailingGap: CGFloat = CGFloat(SpacingScheme.bubbleSpacing)

    private let titleLabel = UILabel()

    private let valueLabel = UILabel()

    private let accessoryImageView = UIImageView()

    private var valueTrailingToAccessory: Constraint?

    private var valueTrailingToSuperview: Constraint?

    init(title: String, value: String = "", accessory: Accessory = .arrow) {
        super.init(frame: .zero)
        constructViewHierarchy()
        activateConstraints()
        setupViewStyle()
        titleLabel.text = title
        update(value: value, accessory: accessory)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setTitle(_ title: String) {
        titleLabel.text = title
    }

    func update(value: String, accessory: Accessory) {
        valueLabel.text = value
        if accessory == .none {
            valueTrailingToAccessory?.deactivate()
            valueTrailingToSuperview?.activate()
        } else {
            valueTrailingToSuperview?.deactivate()
            valueTrailingToAccessory?.activate()
        }
        switch accessory {
        case .none:
            accessoryImageView.isHidden = true
        case .arrow:
            accessoryImageView.isHidden = false
            accessoryImageView.image = AtomicXChatResources.image(named: "contact_info_arrow_right")?
                .withRenderingMode(.alwaysTemplate)
        case .edit:
            accessoryImageView.isHidden = false
            accessoryImageView.image = AtomicXChatResources.image(named: "group_setting_edit_icon")?
                .withRenderingMode(.alwaysTemplate)
        }
    }

    private func constructViewHierarchy() {
        addSubview(titleLabel)
        addSubview(valueLabel)
        addSubview(accessoryImageView)
    }

    private func activateConstraints() {
        snp.makeConstraints { make in
            make.height.greaterThanOrEqualTo(Self.rowMinHeight)
        }
        titleLabel.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(Self.horizontalPadding)
            make.top.equalToSuperview().offset(Self.verticalPadding)
            make.bottom.equalToSuperview().offset(-Self.verticalPadding)
            make.centerY.equalToSuperview()
        }
        accessoryImageView.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-Self.horizontalPadding)
            make.centerY.equalToSuperview()
            make.width.height.equalTo(Self.accessorySize)
        }
        valueLabel.snp.makeConstraints { make in
            make.leading.greaterThanOrEqualTo(titleLabel.snp.trailing).offset(Self.titleTrailingGap)
            valueTrailingToAccessory = make.trailing.equalTo(accessoryImageView.snp.leading).offset(-Self.accessoryLeadingGap).constraint
            valueTrailingToSuperview = make.trailing.equalToSuperview().offset(-Self.horizontalPadding).constraint
            make.centerY.equalToSuperview()
        }
        valueTrailingToSuperview?.deactivate()
        titleLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        valueLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    private func setupViewStyle() {
        let colors = TUIChatKitTheme.colors
        backgroundColor = colors.listColorDefault
        titleLabel.font = FontScheme.fontBody
        titleLabel.textColor = colors.textColorPrimary
        valueLabel.font = FontScheme.fontSubBody
        valueLabel.textColor = colors.textColorSecondary
        valueLabel.textAlignment = LanguageHelper.isRTL ? .left : .right
        valueLabel.lineBreakMode = .byTruncatingTail
        accessoryImageView.tintColor = colors.textColorTertiary
        accessoryImageView.contentMode = .scaleAspectFit
    }
}

final class ChatSettingToggleRowView: UIView {
    var onToggle: ((Bool) -> Void)?

    private static let horizontalPadding: CGFloat = MetricsScheme.screenPaddingH

    private static let verticalPadding: CGFloat = 12

    private static let rowMinHeight: CGFloat = MetricsScheme.settingCellH

    private let titleLabel = UILabel()

    private let toggle = ChatSwitch()

    init(title: String, isOn: Bool = false) {
        super.init(frame: .zero)
        constructViewHierarchy()
        activateConstraints()
        setupViewStyle()
        titleLabel.text = title
        toggle.setOn(isOn, animated: false)
        toggle.addTarget(self, action: #selector(handleToggleChanged), for: .valueChanged)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func setOn(_ isOn: Bool) {
        toggle.setOn(isOn, animated: false)
    }

    private func constructViewHierarchy() {
        addSubview(titleLabel)
        addSubview(toggle)
    }

    private func activateConstraints() {
        titleLabel.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(Self.horizontalPadding)
            make.top.equalToSuperview().offset(Self.verticalPadding)
            make.bottom.equalToSuperview().offset(-Self.verticalPadding)
            make.centerY.equalToSuperview()
        }
        toggle.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-Self.horizontalPadding)
            make.centerY.equalToSuperview()
            make.leading.greaterThanOrEqualTo(titleLabel.snp.trailing).offset(Self.horizontalPadding)
        }
        snp.makeConstraints { make in
            make.height.greaterThanOrEqualTo(Self.rowMinHeight)
        }
    }

    private func setupViewStyle() {
        let colors = TUIChatKitTheme.colors
        backgroundColor = colors.listColorDefault
        titleLabel.font = FontScheme.fontBody
        titleLabel.textColor = colors.textColorPrimary
    }

    @objc private func handleToggleChanged() {
        onToggle?(toggle.isOn)
    }
}

final class ChatSettingActionRowView: UIControl {
    private static let verticalPadding: CGFloat = 15

    private static let rowMinHeight: CGFloat = MetricsScheme.settingCellH

    private let titleLabel = UILabel()

    init(title: String, textColor: UIColor) {
        super.init(frame: .zero)
        addSubview(titleLabel)
        snp.makeConstraints { make in
            make.height.greaterThanOrEqualTo(Self.rowMinHeight)
        }
        titleLabel.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.top.equalToSuperview().offset(Self.verticalPadding)
            make.bottom.equalToSuperview().offset(-Self.verticalPadding)
        }
        backgroundColor = TUIChatKitTheme.colors.listColorDefault
        titleLabel.font = FontScheme.fontBody
        titleLabel.textColor = textColor
        titleLabel.text = title
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

// MARK: - Section Helpers

private let chatSettingSectionSpacerHeight: CGFloat = MetricsScheme.groupGap

private let chatSettingRowDividerHeight: CGFloat = MetricsScheme.hairline

func makeChatSettingSectionSpacer() -> UIView {
    let spacer = UIView()
    spacer.backgroundColor = TUIChatKitTheme.colors.bgColorDefault
    spacer.snp.makeConstraints { make in
        make.height.equalTo(chatSettingSectionSpacerHeight)
    }
    return spacer
}

func makeChatSettingRowDivider() -> UIView {
    let container = UIView()
    container.backgroundColor = TUIChatKitTheme.colors.listColorDefault
    let divider = UIView()
    divider.backgroundColor = TUIChatKitTheme.colors.strokeColorPrimary
    container.addSubview(divider)
    container.snp.makeConstraints { make in
        make.height.equalTo(chatSettingRowDividerHeight)
    }
    divider.snp.makeConstraints { make in
        make.top.bottom.trailing.equalToSuperview()
        make.leading.equalToSuperview().offset(MetricsScheme.screenPaddingH)
    }
    return container
}