import AtomicXCore
import Combine
import SnapKit
import UIKit

public final class RoomScheduleListView: UIView {

    public weak var routerContext: RouterContext?

    private struct Section {
        let date: Date
        var rooms: [RoomInfo]
    }

    private let tableView = UITableView(frame: .zero, style: .plain)
    private let loadingView = RoomLoadingDotsView()
    private let emptyStack = UIStackView()
    private let emptyArt = UIImageView()
    private let emptyLabel = UILabel()
    private var cancellableSet = Set<AnyCancellable>()
    private var sections: [Section] = []
    private var rooms: [RoomInfo] = []
    private var isLoggedIn = LoginStore.shared.state.value.loginUserInfo != nil
    private var isLoading = false
    private var hasLoaded = false
    private var requestGeneration = 0

    public init() {
        super.init(frame: .zero)
        setupViews()
        setupConstraints()
        setupStyles()
        setupBindings()
        updateVisibility()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        requestGeneration += 1
        isLoading = false
        cancellableSet.removeAll()
        guard window != nil else {
            RoomKitThemeController.unregister(self)
            return
        }
        RoomKitThemeController.register(self) { [weak self] in self?.applyTheme() }
        applyTheme()
        setupBindings()
        refresh()
    }

    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        guard previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle else { return }
        applyTheme()
    }

    private func setupViews() {
        addSubview(tableView)
        addSubview(loadingView)
        emptyStack.addArrangedSubview(emptyArt)
        emptyStack.addArrangedSubview(emptyLabel)
        addSubview(emptyStack)
    }

    private func setupConstraints() {
        tableView.snp.makeConstraints { $0.edges.equalToSuperview() }
        loadingView.snp.makeConstraints { $0.center.equalToSuperview() }
        emptyStack.snp.makeConstraints {
            $0.centerX.equalToSuperview()
            $0.centerY.equalToSuperview().offset(-26)
            $0.leading.equalToSuperview().offset(20)
            $0.trailing.equalToSuperview().offset(-20)
        }
        emptyArt.snp.makeConstraints {
            $0.width.equalTo(emptyStack).multipliedBy(0.78).priority(.high)
            $0.width.lessThanOrEqualTo(232)
            $0.height.equalTo(emptyArt.snp.width).multipliedBy(0.5)
        }
    }

    private func setupStyles() {
        tableView.backgroundColor = .roomKitBgSurface
        tableView.separatorStyle = .none
        tableView.showsVerticalScrollIndicator = false
        if #available(iOS 15.0, *) {
            tableView.sectionHeaderTopPadding = 0
        }
        tableView.contentInset.bottom = 8
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 64
        tableView.register(RoomScheduleListCell.self, forCellReuseIdentifier: RoomScheduleListCell.reuseIdentifier)
        tableView.dataSource = self
        tableView.delegate = self
        emptyStack.axis = .vertical
        emptyStack.alignment = .center
        emptyStack.spacing = 12
        emptyArt.contentMode = .scaleAspectFit
        emptyArt.image = RoomKitResources.image(named: "roomkit_illustration_agenda_empty")
        emptyLabel.font = .systemFont(ofSize: 15)
        emptyLabel.textColor = .roomKitFgSecondary
        emptyLabel.textAlignment = .center
        emptyLabel.numberOfLines = 0
    }

    private func applyTheme() {
        RoomKitThemeController.apply(to: self)
        backgroundColor = .roomKitBgSurface
        tableView.backgroundColor = .roomKitBgSurface
        emptyLabel.textColor = .roomKitFgSecondary
        RoomKitThemeController.applyToHierarchy(self)
    }

    private func setupBindings() {
        LoginStore.shared.state.subscribe(
            StatePublisherSelector(projector: { $0.loginStatus == .logined ? $0.loginUserInfo : nil })
        ).receive(on: RunLoop.main).sink { [weak self] userInfo in
            guard let self else { return }
            let wasLoggedIn = self.isLoggedIn
            self.isLoggedIn = userInfo != nil
            if wasLoggedIn && !self.isLoggedIn {
                self.requestGeneration += 1
                self.isLoading = false
                self.hasLoaded = false
                self.rooms = []
                self.sections = []
                self.tableView.reloadData()
            }
            if !wasLoggedIn && self.isLoggedIn { self.refresh() }
            self.updateVisibility()
        }.store(in: &cancellableSet)
        RoomStore.shared.state.subscribe(
            StatePublisherSelector(keyPath: \RoomState.scheduledRoomList)
        ).receive(on: RunLoop.main).sink { [weak self] in self?.updateRooms($0) }.store(in: &cancellableSet)
    }

    private func refresh() {
        guard !isLoading, isLoggedIn else {
            updateVisibility()
            return
        }
        isLoading = true
        hasLoaded = false
        updateVisibility()
        let generation = requestGeneration
        var cursors = Set<String>()
        func loadPage(_ cursor: String?) {
            RoomStore.shared.getScheduledRoomList(cursor: cursor) { [weak self] result in
                DispatchQueue.main.async {
                    guard let self, self.window != nil, generation == self.requestGeneration else { return }
                    switch result {
                    case .success((_, let nextCursor)):
                        if !nextCursor.isEmpty && cursors.insert(nextCursor).inserted {
                            loadPage(nextCursor)
                        } else {
                            self.isLoading = false
                            self.hasLoaded = true
                            self.updateVisibility()
                        }
                    case .failure(let error):
                        self.isLoading = false
                        self.hasLoaded = true
                        self.updateVisibility()
                        ErrorLocalized.showError(code: error.code, message: error.message)
                    }
                }
            }
        }
        loadPage(nil)
    }

    private func updateRooms(_ roomList: [RoomInfo]) {
        let now = Int(Date().timeIntervalSince1970)
        rooms = roomList.filter { $0.roomStatus == .running || $0.scheduledEndTime > now }
            .sorted { $0.scheduledStartTime < $1.scheduledStartTime }
        if !rooms.isEmpty { hasLoaded = true }
        var newSections: [Section] = []
        for room in rooms {
            let date = Date(timeIntervalSince1970: TimeInterval(room.scheduledStartTime))
            let value = RoomScheduleUtil.dateValue(date)
            if let index = newSections.lastIndex(where: { RoomScheduleUtil.dateValue($0.date) == value }) {
                newSections[index].rooms.append(room)
            } else {
                newSections.append(Section(date: date, rooms: [room]))
            }
        }
        sections = newSections
        tableView.reloadData()
        updateVisibility()
    }

    private func updateVisibility() {
        let showLoading = isLoggedIn && (isLoading || !hasLoaded) && rooms.isEmpty
        let showList = isLoggedIn && !rooms.isEmpty
        loadingView.isHidden = !showLoading
        tableView.isHidden = !showList
        emptyStack.isHidden = showLoading || showList
        emptyLabel.text = RoomKitResources.localizedString(
            isLoggedIn ? "roomkit.calendar_empty_recent" : "roomkit.calendar_login_to_view")
    }

    private func openDetail(_ roomInfo: RoomInfo) {
        routerContext?.push(RoomScheduleDetailViewController(roomID: roomInfo.roomID), animated: true)
    }

    private func enterRoom(_ roomInfo: RoomInfo) {
        routerContext?.push(
            MeetingViewController(
                roomID: roomInfo.roomID,
                behavior: .join,
                config: RoomConnectConfig(autoEnableMicrophone: true, autoEnableCamera: false, autoEnableSpeaker: true)),
            animated: true)
    }
}

extension RoomScheduleListView: UITableViewDataSource, UITableViewDelegate {

    public func numberOfSections(in tableView: UITableView) -> Int { sections.count }

    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        sections[section].rooms.count
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(
            withIdentifier: RoomScheduleListCell.reuseIdentifier, for: indexPath)
        guard let roomCell = cell as? RoomScheduleListCell else { return cell }
        let room = sections[indexPath.section].rooms[indexPath.row]
        let isOwner = room.roomOwner.userID == LoginStore.shared.state.value.loginUserInfo?.userID
        roomCell.bind(room, isOwner: isOwner)
        roomCell.onEnter = { [weak self] in self?.enterRoom(room) }
        return roomCell
    }

    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        openDetail(sections[indexPath.section].rooms[indexPath.row])
    }

    public func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        section == 0 ? 30 : 39
    }

    public func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        let view = UIView()
        view.backgroundColor = .roomKitBgSurface
        if section > 0 {
            let divider = UIView()
            divider.backgroundColor = .roomKitInfoLine
            view.addSubview(divider)
            divider.snp.makeConstraints {
                $0.top.leading.trailing.equalToSuperview().inset(UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 16))
                $0.height.equalTo(1)
            }
        }
        let label = UILabel()
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.textColor = .roomKitFgTertiary
        label.text = RoomScheduleUtil.formatDateGroup(sections[section].date)
        view.addSubview(label)
        label.snp.makeConstraints {
            $0.leading.trailing.equalToSuperview().inset(16)
            $0.top.equalToSuperview().offset(section == 0 ? 10 : 19)
            $0.bottom.equalToSuperview().offset(-2)
        }
        return view
    }
}

final class RoomScheduleListCell: UITableViewCell {

    static let reuseIdentifier = "RoomScheduleListCell"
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
        hostBadge.text = RoomKitResources.localizedString("roomkit.common.host")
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
        mainStack.alignment = .leading
        mainStack.spacing = 4
        enterButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .medium)
        enterButton.setTitle(RoomKitResources.localizedString("roomkit.calendar_enter"), for: .normal)
        enterButton.layer.cornerRadius = 15
        enterButton.contentEdgeInsets = UIEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
        enterButton.addTarget(self, action: #selector(handleEnter), for: .touchUpInside)
        enterButton.snp.makeConstraints { $0.height.equalTo(30); $0.width.greaterThanOrEqualTo(56) }
        enterButton.setContentHuggingPriority(.required, for: .horizontal)
        enterButton.setContentCompressionResistancePriority(.required, for: .horizontal)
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
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func bind(_ roomInfo: RoomInfo, isOwner: Bool) {
        let start = Date(timeIntervalSince1970: TimeInterval(roomInfo.scheduledStartTime))
        let end = Date(timeIntervalSince1970: TimeInterval(roomInfo.scheduledEndTime))
        let isRunning = roomInfo.roomStatus == .running
        startTimeLabel.text = RoomScheduleUtil.formatTime(start)
        statusLabel.text = RoomKitResources.localizedString(isRunning ? "roomkit.calendar_status_live" : "roomkit.calendar_status_soon")
        nameLabel.text = roomInfo.roomName
        hostBadge.isHidden = !isOwner
        hostDot.isHidden = !isOwner
        timeRangeLabel.text = "\(RoomScheduleUtil.formatTime(start))–\(RoomScheduleUtil.formatTime(end))"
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
