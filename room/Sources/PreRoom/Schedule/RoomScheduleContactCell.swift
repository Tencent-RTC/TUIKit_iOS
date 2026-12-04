import AtomicXCore
import SnapKit
import UIKit

final class RoomScheduleContactCell: UITableViewCell {

    static let reuseIdentifier = "RoomScheduleContactCell"

    private let avatar = RoomAvatar()
    private let nameLabel = UILabel()
    private let checkButton = UIButton(type: .custom)
    private let removeButton = UIButton(type: .custom)

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        avatar.snp.makeConstraints { $0.size.equalTo(32) }
        nameLabel.font = .systemFont(ofSize: 13, weight: .medium)
        nameLabel.textColor = .roomKitFgPrimary
        nameLabel.lineBreakMode = .byTruncatingTail
        checkButton.layer.cornerRadius = 10
        checkButton.layer.borderWidth = 1.5
        checkButton.layer.borderColor = UIColor.roomKitFgPrimary.withAlphaComponent(0.22).cgColor
        checkButton.tintColor = .white
        checkButton.setImage(RoomKitResources.image(named: "roomkit_icon_check")?.withRenderingMode(.alwaysTemplate), for: .normal)
        checkButton.imageEdgeInsets = UIEdgeInsets(top: 4, left: 4, bottom: 4, right: 4)
        checkButton.isUserInteractionEnabled = false
        checkButton.snp.makeConstraints { $0.size.equalTo(20) }
        removeButton.setTitle(RoomKitResources.localizedString("roomkit.schedule_remove"), for: .normal)
        removeButton.titleLabel?.font = .systemFont(ofSize: 11)
        removeButton.setTitleColor(.roomKitFgPrimary, for: .normal)
        removeButton.backgroundColor = .roomKitBgHover
        removeButton.layer.cornerRadius = 14
        removeButton.contentEdgeInsets = UIEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        removeButton.isUserInteractionEnabled = false
        removeButton.snp.makeConstraints { $0.height.equalTo(28) }
        let highlightedView = UIView()
        highlightedView.backgroundColor = .roomKitBgHover
        selectedBackgroundView = highlightedView
        let stack = UIStackView(arrangedSubviews: [avatar, nameLabel, checkButton, removeButton])
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 10
        contentView.addSubview(stack)
        stack.snp.makeConstraints {
            $0.top.equalToSuperview().offset(8)
            $0.bottom.equalToSuperview().offset(-10)
            $0.leading.trailing.equalToSuperview().inset(16)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func bind(_ user: RoomUser, isSelected: Bool, isRemoveMode: Bool) {
        avatar.text = user.displayName
        avatar.url = user.avatarURL
        nameLabel.text = user.displayName
        checkButton.isHidden = isRemoveMode
        removeButton.isHidden = !isRemoveMode
        checkButton.backgroundColor = isSelected ? .roomKitAccent : .clear
        checkButton.layer.borderColor = (isSelected ? UIColor.roomKitAccent : UIColor.roomKitFgPrimary.withAlphaComponent(0.22)).cgColor
        checkButton.setImage(isSelected ? RoomKitResources.image(named: "roomkit_icon_check")?.withRenderingMode(.alwaysTemplate) : nil, for: .normal)
    }
}
