import AtomicXCore
import SnapKit
import UIKit

final class RoomScheduledRoomCell: UITableViewCell {

    static let reuseIdentifier = "RoomScheduledRoomCell"
    var onEnter: (() -> Void)?

    private let startTimeLabel = UILabel()
    private let statusLabel = UILabel()
    private let nameLabel = UILabel()
    private let hostBadge = UILabel()
    private let hostDot = UIView()
    private let timeRangeLabel = UILabel()
    private let roomDot = UIView()
    private let roomIDLabel = UILabel()
    private let enterButton = UIButton(type: .custom)

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundColor = .roomKitBgSurface
        contentView.backgroundColor = .roomKitBgSurface
        let timeStack = UIStackView(arrangedSubviews: [startTimeLabel, statusLabel])
        timeStack.axis = .vertical
        timeStack.alignment = .center
        timeStack.spacing = 2
        startTimeLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        statusLabel.font = .systemFont(ofSize: 11, weight: .semibold)
        nameLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        nameLabel.textColor = .roomKitFgPrimary
        nameLabel.lineBreakMode = .byTruncatingTail
        hostBadge.font = .systemFont(ofSize: 10, weight: .semibold)
        hostBadge.textColor = .roomKitAccent
        hostBadge.text = RoomKitResources.localizedString("roomkit.calendar_owner")
        hostBadge.backgroundColor = .roomKitAccentSoft
        hostBadge.layer.cornerRadius = 8
        hostBadge.layer.masksToBounds = true
        hostBadge.textAlignment = .center
        hostBadge.snp.makeConstraints {
            $0.width.equalTo(ceil(hostBadge.intrinsicContentSize.width) + 10)
            $0.height.equalTo(16)
        }
        [hostDot, roomDot].forEach {
            $0.backgroundColor = .roomKitFgTertiary.withAlphaComponent(0.55)
            $0.layer.cornerRadius = 1
            $0.snp.makeConstraints { $0.size.equalTo(2) }
        }
        [timeRangeLabel, roomIDLabel].forEach {
            $0.font = .systemFont(ofSize: 11)
            $0.textColor = .roomKitFgTertiary
            $0.lineBreakMode = .byTruncatingTail
        }
        timeRangeLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        let metaStack = UIStackView(arrangedSubviews: [hostBadge, hostDot, timeRangeLabel, roomDot, roomIDLabel])
        metaStack.axis = .horizontal
        metaStack.alignment = .center
        metaStack.spacing = 6
        let mainStack = UIStackView(arrangedSubviews: [nameLabel, metaStack])
        mainStack.axis = .vertical
        mainStack.spacing = 4
        enterButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
        enterButton.setTitle(RoomKitResources.localizedString("roomkit.calendar_enter"), for: .normal)
        enterButton.layer.cornerRadius = 15
        enterButton.contentEdgeInsets = UIEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
        enterButton.addTarget(self, action: #selector(handleEnter), for: .touchUpInside)
        enterButton.snp.makeConstraints { $0.height.equalTo(30); $0.width.greaterThanOrEqualTo(56) }
        let rowStack = UIStackView(arrangedSubviews: [timeStack, mainStack, enterButton])
        rowStack.axis = .horizontal
        rowStack.alignment = .center
        rowStack.spacing = 10
        timeStack.snp.makeConstraints { $0.width.equalTo(48) }
        contentView.addSubview(rowStack)
        rowStack.snp.makeConstraints {
            $0.top.bottom.equalToSuperview().inset(12)
            $0.leading.trailing.equalToSuperview().inset(16)
            $0.height.greaterThanOrEqualTo(40)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func bind(_ roomInfo: RoomInfo, isOwner: Bool) {
        let start = Date(timeIntervalSince1970: TimeInterval(roomInfo.scheduledStartTime))
        let end = Date(timeIntervalSince1970: TimeInterval(roomInfo.scheduledEndTime))
        let isRunning = roomInfo.roomStatus == .running
        startTimeLabel.text = ScheduleFormatter.formatTime(start)
        statusLabel.text = RoomKitResources.localizedString(isRunning ? "roomkit.calendar_status_live" : "roomkit.calendar_status_soon")
        nameLabel.text = roomInfo.roomName
        hostBadge.isHidden = !isOwner
        hostDot.isHidden = !isOwner
        timeRangeLabel.text = "\(ScheduleFormatter.formatTime(start))–\(ScheduleFormatter.formatTime(end))"
        roomIDLabel.text = roomInfo.roomID
        startTimeLabel.textColor = isRunning ? .roomKitAccent : .roomKitFgPrimary
        statusLabel.textColor = isRunning ? .roomKitAccent : .roomKitFgTertiary
        statusLabel.font = .systemFont(ofSize: 11, weight: isRunning ? .bold : .semibold)
        enterButton.setTitleColor(isRunning ? .roomKitAccent : .roomKitFgSecondary, for: .normal)
        enterButton.backgroundColor = isRunning ? .roomKitAccentSoft : .roomKitBgSurface2
        enterButton.titleLabel?.font = .systemFont(ofSize: 13, weight: isRunning ? .semibold : .medium)
    }

    @objc private func handleEnter() { onEnter?() }
}
