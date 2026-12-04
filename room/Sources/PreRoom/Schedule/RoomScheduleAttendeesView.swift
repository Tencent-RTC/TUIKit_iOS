import AtomicXCore
import Combine
import SnapKit
import UIKit

final class RoomScheduleAttendeesView: UIView {

    weak var routerContext: RouterContext?

    private let roomID: String
    private let navigation = RoomScheduleNavigationBar()
    private let searchInput = UITextField()
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let emptyLabel = UILabel()
    private var roomInfo: RoomInfo?
    private var attendees: [RoomUser] = []
    private var visibleMembers: [RoomUser] = []
    private var cancellableSet = Set<AnyCancellable>()
    private var requestGeneration = 0
    private var isLoadingRoomInfo = false

    init(roomID: String) {
        self.roomID = roomID
        super.init(frame: .zero)
        setupViews()
        setupConstraints()
        setupStyles()
        setupBindings()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        requestGeneration += 1
        isLoadingRoomInfo = false
        cancellableSet.removeAll()
        guard window != nil else { return }
        setupStoreBindings()
        if roomInfo == nil { loadRoomInfo() }
    }

    private func setupViews() {
        addSubview(navigation)
        addSubview(searchInput)
        addSubview(tableView)
        addSubview(emptyLabel)
    }

    private func setupConstraints() {
        searchInput.snp.makeConstraints { $0.top.equalTo(navigation.snp.bottom).offset(12); $0.leading.trailing.equalToSuperview().inset(16); $0.height.equalTo(36) }
        tableView.snp.makeConstraints { $0.top.equalTo(searchInput.snp.bottom).offset(12); $0.leading.trailing.bottom.equalToSuperview() }
        emptyLabel.snp.makeConstraints { $0.centerX.equalToSuperview(); $0.top.equalTo(tableView).offset(72); $0.leading.trailing.equalToSuperview().inset(16) }
    }

    private func setupStyles() {
        backgroundColor = .roomKitBgSurface
        searchInput.font = .systemFont(ofSize: 13)
        searchInput.textColor = .roomKitFgPrimary
        searchInput.attributedPlaceholder = NSAttributedString(
            string: RoomKitResources.localizedString("roomkit.participants.search_placeholder"),
            attributes: [.foregroundColor: UIColor.roomKitFgTertiary])
        searchInput.backgroundColor = .roomKitBgCanvas
        searchInput.layer.cornerRadius = 8
        let searchContainer = UIView(frame: CGRect(x: 0, y: 0, width: 34, height: 36))
        let searchIcon = UIImageView(image: RoomKitResources.image(named: "roomkit_icon_search"))
        searchIcon.frame = CGRect(x: 12, y: 10, width: 16, height: 16)
        searchContainer.addSubview(searchIcon)
        searchInput.leftView = searchContainer
        searchInput.leftViewMode = .always
        searchInput.returnKeyType = .done
        searchInput.delegate = self
        searchInput.addTarget(self, action: #selector(handleSearchChanged), for: .editingChanged)
        tableView.backgroundColor = .roomKitBgSurface
        tableView.rowHeight = 48
        tableView.separatorInset = UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 16)
        tableView.keyboardDismissMode = .onDrag
        tableView.register(RoomScheduleAttendeeCell.self, forCellReuseIdentifier: RoomScheduleAttendeeCell.reuseIdentifier)
        tableView.dataSource = self
        emptyLabel.font = .systemFont(ofSize: 13)
        emptyLabel.textColor = .roomKitFgSecondary
        emptyLabel.textAlignment = .center
        emptyLabel.text = RoomKitResources.localizedString("roomkit.schedule_no_members")
        emptyLabel.isHidden = true
    }

    private func setupBindings() {
        navigation.backButton.addTarget(self, action: #selector(back), for: .touchUpInside)
    }

    private func setupStoreBindings() {
        RoomStore.shared.roomEventPublisher.receive(on: RunLoop.main).sink { [weak self] event in
            guard let self else { return }
            switch event {
            case .onScheduledRoomCancelled(let info, _), .onRemovedFromScheduledRoom(let info, _):
                if info.roomID == self.roomID {
                    (self.routerContext as? UIViewController)?.navigationController?.popToRootViewController(animated: true)
                }
            default:
                break
            }
        }.store(in: &cancellableSet)
    }

    private func loadRoomInfo() {
        guard !roomID.isEmpty, !isLoadingRoomInfo else { return }
        isLoadingRoomInfo = true
        requestGeneration += 1
        let generation = requestGeneration
        RoomStore.shared.getRoomInfo(roomID: roomID) { [weak self] result in
            DispatchQueue.main.async {
                guard let self, generation == self.requestGeneration else { return }
                self.isLoadingRoomInfo = false
                guard self.window != nil else { return }
                switch result {
                case .success(let info):
                    self.roomInfo = info
                    self.attendees = info.scheduleAttendees
                    self.updateMembers()
                    self.loadAttendees(generation)
                case .failure(let error): ErrorLocalized.showError(code: error.code, message: error.message)
                }
            }
        }
    }

    private func loadAttendees(_ generation: Int) {
        var allAttendees: [RoomUser] = []
        var cursors = Set<String>()
        func loadPage(_ cursor: String?) {
            RoomStore.shared.getScheduledAttendees(roomID: roomID, cursor: cursor) { [weak self] result in
                DispatchQueue.main.async {
                    guard let self, self.window != nil, generation == self.requestGeneration else { return }
                    switch result {
                    case .success((let users, let nextCursor)):
                        allAttendees.append(contentsOf: users)
                        if !nextCursor.isEmpty && cursors.insert(nextCursor).inserted {
                            loadPage(nextCursor)
                        } else {
                            var seen = Set<String>()
                            self.attendees = allAttendees.filter { seen.insert($0.userID).inserted }
                            self.updateMembers()
                        }
                    case .failure(let error): ErrorLocalized.showError(code: error.code, message: error.message)
                    }
                }
            }
        }
        loadPage(nil)
    }

    private func updateMembers() {
        guard let info = roomInfo else { return }
        let allMembers = [info.roomOwner] + attendees.filter { $0.userID != info.roomOwner.userID }
        let query = searchInput.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        visibleMembers = allMembers.filter { query.isEmpty || $0.displayName.localizedCaseInsensitiveContains(query) }
        navigation.title = RoomKitResources.localizedFormat("roomkit.schedule_participants_title", String(allMembers.count))
        emptyLabel.isHidden = !visibleMembers.isEmpty
        tableView.reloadData()
    }

    @objc private func handleSearchChanged() { updateMembers() }
    @objc private func back() { routerContext?.pop(animated: true) }
}

extension RoomScheduleAttendeesView: UITableViewDataSource, UITextFieldDelegate {

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { visibleMembers.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: RoomScheduleAttendeeCell.reuseIdentifier, for: indexPath)
        guard let memberCell = cell as? RoomScheduleAttendeeCell else { return cell }
        let user = visibleMembers[indexPath.row]
        memberCell.bind(user, isHost: user.userID == roomInfo?.roomOwner.userID)
        return memberCell
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }
}
