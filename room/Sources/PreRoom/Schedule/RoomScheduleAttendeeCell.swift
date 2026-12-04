import AtomicXCore
import SnapKit
import UIKit

final class RoomScheduleAttendeeCell: UITableViewCell {

    static let reuseIdentifier = "RoomScheduleAttendeeCell"
    private let avatar = RoomAvatar()
    private let nameLabel = UILabel()
    private let hostBadge = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        avatar.snp.makeConstraints { $0.size.equalTo(32) }
        nameLabel.font = .systemFont(ofSize: 13, weight: .medium)
        nameLabel.textColor = .roomKitFgPrimary
        nameLabel.lineBreakMode = .byTruncatingTail
        hostBadge.text = RoomKitResources.localizedString("roomkit.calendar_owner")
        hostBadge.font = .systemFont(ofSize: 11)
        hostBadge.textColor = .roomKitAccent
        hostBadge.backgroundColor = .roomKitAccentSoft
        hostBadge.textAlignment = .center
        hostBadge.layer.cornerRadius = 3
        hostBadge.layer.masksToBounds = true
        hostBadge.snp.makeConstraints { $0.width.equalTo(46); $0.height.equalTo(20) }
        let stack = UIStackView(arrangedSubviews: [avatar, nameLabel, hostBadge])
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 10
        contentView.addSubview(stack)
        stack.snp.makeConstraints { $0.top.bottom.equalToSuperview().inset(8); $0.leading.trailing.equalToSuperview().inset(16) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func bind(_ user: RoomUser, isHost: Bool) {
        avatar.text = user.displayName
        avatar.url = user.avatarURL
        nameLabel.text = user.displayName
        hostBadge.isHidden = !isHost
    }
}
