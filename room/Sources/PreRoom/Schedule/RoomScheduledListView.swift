import AtomicXCore
import Combine
import SnapKit
import UIKit

public final class RoomScheduledListView: UIView {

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
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        requestGeneration += 1
        isLoading = false
        cancellableSet.removeAll()
        guard window != nil else { return }
        setupBindings()
        refresh()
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
        tableView.sectionHeaderTopPadding = 0
        tableView.contentInset.bottom = 8
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 64
        tableView.register(RoomScheduledRoomCell.self, forCellReuseIdentifier: RoomScheduledRoomCell.reuseIdentifier)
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
            let value = ScheduleTime.dateValue(date)
            if let index = newSections.lastIndex(where: { ScheduleTime.dateValue($0.date) == value }) {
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
        routerContext?.push(RoomScheduledDetailViewController(roomID: roomInfo.roomID), animated: true)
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

extension RoomScheduledListView: UITableViewDataSource, UITableViewDelegate {

    public func numberOfSections(in tableView: UITableView) -> Int { sections.count }

    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        sections[section].rooms.count
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(
            withIdentifier: RoomScheduledRoomCell.reuseIdentifier, for: indexPath)
        guard let roomCell = cell as? RoomScheduledRoomCell else { return cell }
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
        label.text = ScheduleFormatter.formatDateGroup(sections[section].date)
        view.addSubview(label)
        label.snp.makeConstraints {
            $0.leading.trailing.equalToSuperview().inset(16)
            $0.top.equalToSuperview().offset(section == 0 ? 10 : 19)
            $0.bottom.equalToSuperview().offset(-2)
        }
        return view
    }
}
