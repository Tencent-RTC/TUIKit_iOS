import AtomicXCore
import Combine
import Kingfisher
import SnapKit
import UIKit

final class VoiceLoungeGiftRankPanel: BottomSheetView {
    private let store: VoiceLoungeGiftRankStore
    private var cancellables = Set<AnyCancellable>()
    private var ranking: [VoiceLoungeGiftRankStore.Entry] = []
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let podium = PodiumView()
    private let selfBar = UIView()
    private let selfRow = RankCell(style: .default, reuseIdentifier: nil)
    private var selfListIndex: Int?
    private var reservedBottom: CGFloat = 0
    private var tableBottomConstraint: Constraint?
    private let emptyLabel = LiveText.voiceLounge(.body, tone: .tertiary, alignment: .center)

    override var sheetHeight: CGFloat { 560 }

    init(store: VoiceLoungeGiftRankStore) {
        self.store = store
        super.init(frame: .zero)
        setupViews()
        setupConstraints()
        setupStyles()
        setupBindings()
    }

    @available(*, unavailable) override init(frame: CGRect) {
        fatalError("init(frame:) is unavailable; use init(store:)")
    }

    func show() {
        render(store.ranking)
        present()
        store.refresh()
    }

    private func setupViews() {
        contentView.addSubview(emptyLabel)
        contentView.addSubview(podium)
        contentView.addSubview(tableView)
        contentView.addSubview(selfBar)
        selfBar.addSubview(selfRow)
    }

    private func setupConstraints() {
        emptyLabel.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.top.equalToSuperview().offset(120)
        }
        podium.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(60)
            make.leading.trailing.equalToSuperview()
            make.height.equalTo(176)
        }
        tableView.snp.makeConstraints { make in
            make.top.equalTo(podium.snp.bottom)
            make.leading.trailing.equalToSuperview()
            tableBottomConstraint = make.bottom.equalToSuperview().constraint
        }
        selfBar.snp.makeConstraints { make in
            make.leading.trailing.bottom.equalToSuperview()
            make.top.equalTo(selfRow)
        }
        selfRow.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview()
            make.height.equalTo(RankCell.height)
            make.bottom.equalTo(contentView.safeAreaLayoutGuide.snp.bottom).offset(-Self.selfBarBottomInset)
        }
    }

    private func setupStyles() {
        sheetTitle = .giftRank
        emptyLabel.text = .empty
        emptyLabel.isHidden = true
        tableView.backgroundColor = .clear
        tableView.separatorStyle = .none
        tableView.showsVerticalScrollIndicator = false
        tableView.rowHeight = RankCell.height
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(RankCell.self, forCellReuseIdentifier: RankCell.reuseIdentifier)
        selfBar.backgroundColor = UIColor.white.withAlphaComponent(0.06)
        selfRow.hidesSeparator = true
        selfBar.isHidden = true
    }

    private func setupBindings() {
        store.changes.sink { [weak self] in
            guard let self else { return }
            self.render(self.store.ranking)
        }.store(in: &cancellables)
    }

    private static let selfBarBottomInset: CGFloat = 12
    private static let podiumCount = 3

    private func render(_ ranking: [VoiceLoungeGiftRankStore.Entry]) {
        self.ranking = ranking
        emptyLabel.isHidden = !ranking.isEmpty
        tableView.isHidden = ranking.isEmpty
        podium.isHidden = ranking.isEmpty
        podium.bind(Array(ranking.prefix(Self.podiumCount)))
        bindSelf(ranking)
        tableView.reloadData()
        updateSelfBar()
    }

    private func bindSelf(_ ranking: [VoiceLoungeGiftRankStore.Entry]) {
        let selfID = LoginStore.shared.state.value.loginUserInfo?.userID ?? ""
        let index = selfID.isEmpty ? nil : ranking.firstIndex { $0.userID == selfID }
        if let index, index >= Self.podiumCount {
            selfListIndex = index - Self.podiumCount
            selfRow.bind(rank: index + 1, entry: ranking[index])
        } else {
            selfListIndex = nil
        }
        applyTableBottom()
    }

    private func applyTableBottom() {
        let reserved =
            selfListIndex == nil ? 0 : RankCell.height + Self.selfBarBottomInset + contentView.safeAreaInsets.bottom
        if reservedBottom != reserved {
            reservedBottom = reserved
            tableBottomConstraint?.update(inset: reserved)
        }
        tableView.contentInset.bottom = selfListIndex == nil ? 24 : 0
    }

    private func updateSelfBar() {
        guard let row = selfListIndex, tableView.bounds.height > 0 else {
            selfBar.isHidden = true
            return
        }
        let rect = tableView.rectForRow(at: IndexPath(row: row, section: 0))
        let top = tableView.contentOffset.y
        selfBar.isHidden = rect.minY >= top && rect.maxY <= top + tableView.bounds.height
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        applyTableBottom()
        updateSelfBar()
    }

}

extension VoiceLoungeGiftRankPanel: UITableViewDelegate {
    func scrollViewDidScroll(_ scrollView: UIScrollView) { updateSelfBar() }
}

extension VoiceLoungeGiftRankPanel: UITableViewDataSource {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        max(0, ranking.count - Self.podiumCount)
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: RankCell.reuseIdentifier, for: indexPath)
        let index = indexPath.row + Self.podiumCount
        if let cell = cell as? RankCell, index < ranking.count { cell.bind(rank: index + 1, entry: ranking[index]) }
        return cell
    }
}

private enum GiftRankMetrics {
    static let crownSize = CGSize(width: 34, height: 16)
    static let crownOverlap: CGFloat = 2
    static let badgeGap: CGFloat = 2
    static let ringWidth: CGFloat = 2.5
}

private final class PodiumView: UIView {
    private let slots: [PodiumSlot] = (1...3).map { PodiumSlot(rank: $0) }

    override init(frame: CGRect) {
        super.init(frame: frame)
        let firstTop = 10 + GiftRankMetrics.crownSize.height + GiftRankMetrics.crownOverlap
        addSlot(slots[1], centerOffset: -104, top: 52, width: 100)
        addSlot(slots[0], centerOffset: 0, top: firstTop, width: 110)
        addSlot(slots[2], centerOffset: 104, top: 52, width: 100)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func bind(_ top3: [VoiceLoungeGiftRankStore.Entry]) {
        for (index, slot) in slots.enumerated() { slot.bind(index < top3.count ? top3[index] : nil) }
    }

    private func addSlot(_ slot: PodiumSlot, centerOffset: CGFloat, top: CGFloat, width: CGFloat) {
        addSubview(slot)
        slot.snp.makeConstraints { make in
            make.centerX.equalToSuperview().offset(centerOffset)
            make.top.equalToSuperview().offset(top)
            make.width.equalTo(width)
        }
    }
}

private final class PodiumSlot: UIView {
    private let rank: Int
    private let crownView = UIImageView(
        image: LiveKitResources.image(named: "livekit_voicelounge_crown")?.withRenderingMode(.alwaysTemplate))
    private let avatarView = UIImageView()
    private let ringView = UIView()
    private let badge = UILabel()
    private let badgeHolder = UIView()
    private let nameLabel = UILabel()
    private let coinsLabel = UILabel()

    private var avatarSize: CGFloat { rank == 1 ? 72 : 60 }
    private var badgeSize: CGFloat { rank == 1 ? 28 : 24 }

    // 外径比头像多两倍描边再少 0.5pt，让头像边缘盖住描边内沿，避免抗锯齿产生缝隙。
    private var ringSize: CGFloat { avatarSize + 2 * GiftRankMetrics.ringWidth - 0.5 }

    init(rank: Int) {
        self.rank = rank
        super.init(frame: .zero)
        setupViews()
        setupConstraints()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func bind(_ entry: VoiceLoungeGiftRankStore.Entry?) {
        if let entry {
            avatarView.kf.setImage(
                with: URL(string: entry.avatarURL),
                placeholder: LiveKitResources.image(named: "livekit_livelist_default_avatar"))
            nameLabel.text = entry.name
            coinsLabel.text = "\(entry.coins)"
            isHidden = false
        } else {
            isHidden = true
        }
    }

    static func rankColor(_ rank: Int) -> UIColor {
        switch rank {
        case 1: return UIColor(red: 1.0, green: 0.82, blue: 0.3, alpha: 1)
        case 2: return UIColor(red: 0.78, green: 0.82, blue: 0.9, alpha: 1)
        default: return UIColor(red: 0.84, green: 0.6, blue: 0.4, alpha: 1)
        }
    }

    private func setupViews() {
        let color = PodiumSlot.rankColor(rank)

        ringView.layer.borderWidth = GiftRankMetrics.ringWidth
        ringView.layer.borderColor = color.cgColor
        ringView.layer.cornerRadius = ringSize / 2
        addSubview(ringView)

        avatarView.contentMode = .scaleAspectFill
        avatarView.clipsToBounds = true
        avatarView.layer.cornerRadius = avatarSize / 2
        avatarView.backgroundColor = VoiceLoungeColor.overlayBase
        addSubview(avatarView)

        badge.text = "\(rank)"
        badge.applyRankStyle(size: rank == 1 ? 14 : 12, weight: .bold, color: .white, alignment: .center)
        badge.backgroundColor = color
        badge.layer.cornerRadius = badgeSize / 2
        badge.layer.masksToBounds = true
        badgeHolder.backgroundColor = UIColor(red: 0.094, green: 0.086, blue: 0.125, alpha: 1)
        badgeHolder.layer.cornerRadius = badgeSize / 2 + GiftRankMetrics.badgeGap
        addSubview(badgeHolder)
        badgeHolder.addSubview(badge)

        if rank == 1 {
            crownView.tintColor = Self.rankColor(1)
            crownView.contentMode = .scaleToFill
            addSubview(crownView)
        }

        nameLabel.applyRankStyle(size: 14, weight: .semibold, color: .white, alignment: .center)
        nameLabel.numberOfLines = 1
        nameLabel.lineBreakMode = .byTruncatingTail
        addSubview(nameLabel)

        coinsLabel.applyRankStyle(size: 12, color: UIColor.white.withAlphaComponent(0.55), alignment: .center)
        addSubview(coinsLabel)
    }

    private func setupConstraints() {
        ringView.snp.makeConstraints { make in
            make.top.centerX.equalToSuperview()
            make.size.equalTo(ringSize)
        }
        avatarView.snp.makeConstraints { make in
            make.center.equalTo(ringView)
            make.size.equalTo(avatarSize)
        }
        badgeHolder.snp.makeConstraints { make in
            make.trailing.equalTo(ringView).offset(4 + GiftRankMetrics.badgeGap)
            make.bottom.equalTo(ringView).offset(-6 + GiftRankMetrics.badgeGap)
            make.size.equalTo(badgeSize + 2 * GiftRankMetrics.badgeGap)
        }
        badge.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.size.equalTo(badgeSize)
        }
        if rank == 1 {
            crownView.snp.makeConstraints { make in
                make.centerX.equalTo(ringView)
                make.bottom.equalTo(ringView.snp.top).offset(GiftRankMetrics.crownOverlap)
                make.size.equalTo(GiftRankMetrics.crownSize)
            }
        }
        nameLabel.snp.makeConstraints { make in
            make.top.equalTo(ringView.snp.bottom).offset(8)
            make.centerX.equalToSuperview()
            make.width.equalTo(avatarSize)
        }
        coinsLabel.snp.makeConstraints { make in
            make.top.equalTo(nameLabel.snp.bottom).offset(2)
            make.leading.trailing.bottom.equalToSuperview()
        }
    }
}

private enum RankCellMetrics {
    static let avatarSize: CGFloat = 44
    static let horizontalInset: CGFloat = 20
    static let textSize: CGFloat = 15
}

private final class RankCell: UITableViewCell {
    static let reuseIdentifier = "VoiceLoungeGiftRankCell"
    static let height: CGFloat = 68

    private let rankLabel = UILabel()
    private let avatar = UIImageView()
    private let nameLabel = UILabel()
    private let coinsLabel = UILabel()
    private let separator = UIView()

    var hidesSeparator = false { didSet { separator.isHidden = hidesSeparator } }

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundColor = .clear
        selectionStyle = .none
        setupViews()
        setupConstraints()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func bind(rank: Int, entry: VoiceLoungeGiftRankStore.Entry) {
        rankLabel.text = "\(rank)"
        nameLabel.text = entry.name
        coinsLabel.text = "\(entry.coins)"
        avatar.kf.cancelDownloadTask()
        avatar.kf.setImage(
            with: URL(string: entry.avatarURL),
            placeholder: LiveKitResources.image(named: "livekit_livelist_default_avatar"))
    }

    private func setupViews() {
        rankLabel.applyRankStyle(
            size: RankCellMetrics.textSize, weight: .medium, color: UIColor.white.withAlphaComponent(0.5),
            alignment: .center, monospacedDigits: true)
        contentView.addSubview(rankLabel)

        avatar.contentMode = .scaleAspectFill
        avatar.clipsToBounds = true
        avatar.layer.cornerRadius = RankCellMetrics.avatarSize / 2
        avatar.backgroundColor = VoiceLoungeColor.overlayBase
        contentView.addSubview(avatar)

        nameLabel.applyRankStyle(size: RankCellMetrics.textSize, weight: .medium, color: .white, alignment: .natural)
        nameLabel.numberOfLines = 1
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        contentView.addSubview(nameLabel)

        coinsLabel.applyRankStyle(
            size: RankCellMetrics.textSize, weight: .medium, color: UIColor.white.withAlphaComponent(0.8),
            alignment: .right, monospacedDigits: true)
        coinsLabel.setContentHuggingPriority(.required, for: .horizontal)
        coinsLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        contentView.addSubview(coinsLabel)

        separator.backgroundColor = VoiceLoungeColor.overlayHair
        contentView.addSubview(separator)
    }

    private func setupConstraints() {
        rankLabel.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(RankCellMetrics.horizontalInset)
            make.centerY.equalToSuperview()
            make.width.equalTo(24)
        }
        avatar.snp.makeConstraints { make in
            make.leading.equalTo(rankLabel.snp.trailing).offset(10)
            make.centerY.equalToSuperview()
            make.size.equalTo(RankCellMetrics.avatarSize)
        }
        nameLabel.snp.makeConstraints { make in
            make.leading.equalTo(avatar.snp.trailing).offset(12)
            make.centerY.equalToSuperview()
            make.trailing.lessThanOrEqualTo(coinsLabel.snp.leading).offset(-10)
        }
        coinsLabel.snp.makeConstraints { make in
            make.trailing.equalToSuperview().inset(RankCellMetrics.horizontalInset)
            make.centerY.equalToSuperview()
        }
        separator.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(RankCellMetrics.horizontalInset)
            make.trailing.equalToSuperview().offset(-RankCellMetrics.horizontalInset)
            make.bottom.equalToSuperview()
            make.height.equalTo(1 / UIScreen.main.scale)
        }
    }
}

private extension UILabel {
    func applyRankStyle(
        size: CGFloat, weight: UIFont.Weight = .regular, color: UIColor, alignment: NSTextAlignment,
        monospacedDigits: Bool = false
    ) {
        font =
            monospacedDigits
            ? .monospacedDigitSystemFont(ofSize: size, weight: weight) : .systemFont(ofSize: size, weight: weight)
        textColor = color
        textAlignment = alignment
    }
}

private extension String {
    static var empty: String { LiveKitResources.localizedString("tuilivekit.voiceroom.rank.empty") }
    static var giftRank: String { LiveKitResources.localizedString("tuilivekit.voiceroom.room.gift_rank") }
}
