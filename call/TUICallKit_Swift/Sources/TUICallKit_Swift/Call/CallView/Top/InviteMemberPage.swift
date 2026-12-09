import AtomicXCore
import Combine
import ImSDK_Plus
import SnapKit
import UIKit

final class InviteMemberPage: UIView {

    var onClose: (() -> Void)?

    private enum Source {
        case friends
        case groupMembers
    }

    fileprivate struct Row {
        let userID: String
        let displayName: String
        let avatarURL: String?
        let showsFriendTag: Bool

        var key: String { userID.lowercased() }
    }

    private struct Section {
        let title: String
        let countText: String
        let rows: [Row]
    }

    private let source: Source
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let searchField = UITextField()
    private let searchBox = UIView()
    private let clearButton = UIButton(type: .system)
    private let stateLabel = UILabel()
    private let retryButton = UIButton(type: .system)
    private let activityIndicator = UIActivityIndicatorView(style: .medium)
    private let submitButton = UIButton(type: .system)
    private let footerView = UIView()
    private var footerBottomConstraint: Constraint?
    private var submitBottomConstraint: Constraint?
    private var sections: [Section] = []
    private var contactRows: [Row] = []
    private var pickedRows: [String: Row] = [:]
    private var pickedOrder: [String] = []
    private var submittedQuery = ""
    private var searchedRow: Row?
    private var isLoading = false
    private var isSearching = false
    private var loadFailed = false
    private var isClosed = false
    private var loadToken = 0
    private var searchToken = 0
    private var memberStore: GroupMemberStore?
    private var cancellables = Set<AnyCancellable>()

    override init(frame: CGRect) {
        let call = CallStore.shared.state.value.activeCall
        source = call.chatGroupId.isEmpty ? .friends : .groupMembers
        super.init(frame: frame)
        setupViews()
        bindStores()
        loadRows()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func setupViews() {
        backgroundColor = CallKitTheme.sheetGrey

        let backButton = UIButton(type: .system)
        let backImage = CallKitResources.image(named: "callkit_icon_back")?.withRenderingMode(.alwaysTemplate)
        backButton.setImage(backImage, for: .normal)
        if backImage == nil { backButton.setTitle("‹", for: .normal) }
        backButton.titleLabel?.font = .systemFont(ofSize: 34, weight: .regular)
        backButton.tintColor = CallKitTheme.brand
        backButton.accessibilityLabel = CallKitResources.text("callkit.invite.back")
        backButton.addTarget(self, action: #selector(close), for: .touchUpInside)

        let titleLabel = UILabel()
        titleLabel.text = CallKitResources.text("callkit.invite.title")
        titleLabel.font = .systemFont(ofSize: 17, weight: .semibold)
        titleLabel.textColor = CallKitTheme.sheetText
        titleLabel.textAlignment = .center

        let spacer = UIView()
        let navigationBar = UIStackView(arrangedSubviews: [backButton, titleLabel, spacer])
        navigationBar.axis = .horizontal
        navigationBar.alignment = .center
        addSubview(navigationBar)
        navigationBar.snp.makeConstraints { make in
            make.top.equalTo(safeAreaLayoutGuide.snp.top)
            make.leading.trailing.equalTo(safeAreaLayoutGuide).inset(12)
            make.height.equalTo(48)
        }
        backButton.snp.makeConstraints { make in make.width.equalTo(44) }
        spacer.snp.makeConstraints { make in make.width.equalTo(44) }

        searchBox.layer.cornerRadius = 10
        searchBox.backgroundColor = UIColor(hex: 0xEEF0F4)
        let searchIcon = UIImageView(image: CallKitResources.image(named: "callkit_icon_search")?.withRenderingMode(.alwaysTemplate))
        searchIcon.tintColor = CallKitTheme.sheetText2
        searchIcon.contentMode = .scaleAspectFit
        searchField.font = .systemFont(ofSize: 14)
        searchField.textColor = CallKitTheme.sheetText
        searchField.attributedPlaceholder = NSAttributedString(
            string: CallKitResources.text("callkit.invite.search_placeholder"),
            attributes: [.foregroundColor: CallKitTheme.sheetText3]
        )
        searchField.returnKeyType = .search
        searchField.autocorrectionType = .no
        searchField.autocapitalizationType = .none
        searchField.clearButtonMode = .never
        searchField.delegate = self
        searchField.addTarget(self, action: #selector(queryChanged), for: .editingChanged)
        clearButton.setTitle("×", for: .normal)
        clearButton.titleLabel?.font = .systemFont(ofSize: 16, weight: .medium)
        clearButton.setTitleColor(.white, for: .normal)
        clearButton.backgroundColor = CallKitTheme.sheetText2
        clearButton.layer.cornerRadius = 9
        clearButton.accessibilityLabel = CallKitResources.text("callkit.invite.clear_search")
        clearButton.addTarget(self, action: #selector(clearSearch), for: .touchUpInside)
        clearButton.isHidden = true
        [searchIcon, searchField, clearButton].forEach { searchBox.addSubview($0) }
        searchIcon.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(10)
            make.centerY.equalToSuperview()
            make.size.equalTo(18)
        }
        searchField.snp.makeConstraints { make in
            make.leading.equalTo(searchIcon.snp.trailing).offset(8)
            make.top.bottom.equalToSuperview()
        }
        clearButton.snp.makeConstraints { make in
            make.leading.equalTo(searchField.snp.trailing).offset(4)
            make.trailing.equalToSuperview().offset(-7)
            make.centerY.equalToSuperview()
            make.size.equalTo(28)
        }

        let searchButton = UIButton(type: .system)
        searchButton.setTitle(CallKitResources.text("callkit.invite.search"), for: .normal)
        searchButton.setTitleColor(.white, for: .normal)
        searchButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .medium)
        searchButton.backgroundColor = CallKitTheme.brand
        searchButton.layer.cornerRadius = 10
        searchButton.contentEdgeInsets = UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 16)
        searchButton.addTarget(self, action: #selector(submitSearch), for: .touchUpInside)
        [searchBox, searchButton].forEach { addSubview($0) }
        searchBox.snp.makeConstraints { make in
            make.top.equalTo(navigationBar.snp.bottom).offset(2)
            make.leading.equalTo(safeAreaLayoutGuide.snp.leading).offset(16)
            make.height.equalTo(40)
        }
        searchButton.snp.makeConstraints { make in
            make.leading.equalTo(searchBox.snp.trailing).offset(10)
            make.trailing.equalTo(safeAreaLayoutGuide.snp.trailing).offset(-16)
            make.centerY.height.equalTo(searchBox)
        }

        tableView.dataSource = self
        tableView.delegate = self
        tableView.rowHeight = 62
        tableView.sectionHeaderTopPadding = 0
        tableView.backgroundColor = .clear
        tableView.separatorStyle = .none
        tableView.keyboardDismissMode = .onDrag
        tableView.contentInset = UIEdgeInsets(top: 0, left: 0, bottom: 12, right: 0)
        tableView.register(InviteMemberCell.self, forCellReuseIdentifier: "InviteMemberCell")

        addSubview(footerView)
        footerView.backgroundColor = .white
        let footerLine = UIView()
        footerLine.backgroundColor = CallKitTheme.sheetLine
        submitButton.setTitle(CallKitResources.text("callkit.invite.confirm"), for: .normal)
        submitButton.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        submitButton.layer.cornerRadius = 12
        submitButton.addTarget(self, action: #selector(submitInvitation), for: .touchUpInside)
        [footerLine, submitButton].forEach { footerView.addSubview($0) }
        footerLine.snp.makeConstraints { make in
            make.top.leading.trailing.equalToSuperview()
            make.height.equalTo(1)
        }
        submitButton.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(10)
            make.leading.trailing.equalTo(safeAreaLayoutGuide).inset(16)
            make.height.equalTo(48)
            submitBottomConstraint = make.bottom.equalToSuperview().offset(-25).constraint
        }

        [tableView, stateLabel, activityIndicator, retryButton].forEach { addSubview($0) }
        tableView.snp.makeConstraints { make in
            make.top.equalTo(searchBox.snp.bottom).offset(12)
            make.leading.trailing.equalTo(safeAreaLayoutGuide)
        }
        footerView.snp.makeConstraints { make in
            make.top.equalTo(tableView.snp.bottom)
            make.leading.trailing.equalToSuperview()
            footerBottomConstraint = make.bottom.equalToSuperview().constraint
        }
        stateLabel.font = .systemFont(ofSize: 13)
        stateLabel.textColor = CallKitTheme.sheetText3
        stateLabel.textAlignment = .center
        stateLabel.numberOfLines = 0
        stateLabel.snp.makeConstraints { make in
            make.centerY.equalTo(tableView).offset(-24)
            make.leading.trailing.equalTo(safeAreaLayoutGuide).inset(28)
        }
        activityIndicator.snp.makeConstraints { make in
            make.centerX.equalTo(tableView)
            make.bottom.equalTo(stateLabel.snp.top).offset(-12)
        }
        retryButton.setTitle(CallKitResources.text("callkit.invite.retry"), for: .normal)
        retryButton.setTitleColor(CallKitTheme.brand, for: .normal)
        retryButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .medium)
        retryButton.addTarget(self, action: #selector(loadRows), for: .touchUpInside)
        retryButton.snp.makeConstraints { make in
            make.centerX.equalTo(tableView)
            make.top.equalTo(stateLabel.snp.bottom).offset(12)
            make.height.equalTo(36)
        }

        NotificationCenter.default.addObserver(self, selector: #selector(keyboardWillChange(_:)), name: UIResponder.keyboardWillChangeFrameNotification, object: nil)
        syncSearchAppearance()
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        submitBottomConstraint?.update(offset: -(safeAreaInsets.bottom + 25))
    }

    private func bindStores() {
        switch source {
        case .friends:
            ContactStore.shared.state
                .subscribe(StatePublisherSelector { $0.friendList.map { "\($0.userID)|\($0.nickname ?? "")" }.joined(separator: ",") })
                .removeDuplicates()
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in
                    self?.reloadContacts()
                    self?.rebuild()
                }
                .store(in: &cancellables)
        case .groupMembers:
            let groupID = CallStore.shared.state.value.activeCall.chatGroupId
            let store = GroupMemberStore.create(groupID: groupID)
            memberStore = store
            store.state
                .subscribe(StatePublisherSelector { $0.memberList.map(\.userID).joined(separator: ",") })
                .removeDuplicates()
                .receive(on: RunLoop.main)
                .sink { [weak self] _ in
                    self?.reloadContacts()
                    self?.rebuild()
                }
                .store(in: &cancellables)
        }
        CallStore.shared.state
            .subscribe(StatePublisherSelector { $0.allParticipants.map { "\($0.id):\($0.status.rawValue)" }.joined(separator: ",") })
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.rebuild() }
            .store(in: &cancellables)
    }

    @objc private func loadRows() {
        loadToken += 1
        let token = loadToken
        isLoading = contactRows.isEmpty
        loadFailed = false
        rebuild()
        switch source {
        case .friends:
            ContactStore.shared.loadFriends { [weak self] result in
                DispatchQueue.main.async {
                    self?.finishLoad(result, token: token)
                }
            }
        case .groupMembers:
            memberStore?.loadMembers { [weak self] result in
                DispatchQueue.main.async {
                    self?.finishLoad(result, token: token)
                }
            }
        }
    }

    private func finishLoad(_ result: Result<Void, ErrorInfo>, token: Int) {
        guard !isClosed, token == loadToken else { return }
        isLoading = false
        reloadContacts()
        if case .failure(let error) = result {
            CallKitLog.warning("invite contacts load failed: code=\(error.code) message=\(error.message)")
            loadFailed = contactRows.isEmpty
        }
        rebuild()
    }

    private func reloadContacts() {
        let selfID = LoginStore.shared.state.value.loginUserInfo?.userID.lowercased() ?? ""
        switch source {
        case .friends:
            contactRows = ContactStore.shared.state.value.friendList.filter { $0.userID.lowercased() != selfID }.map { info in
                Row(userID: info.userID,
                    displayName: info.nickname?.isEmpty == false ? info.nickname! : info.userID,
                    avatarURL: info.avatarURL,
                    showsFriendTag: true)
            }
        case .groupMembers:
            guard let memberStore else { return }
            contactRows = memberStore.state.value.memberList.filter { $0.userID.lowercased() != selfID }.map { member in
                let name = [member.nameCard, member.nickname].compactMap { $0 }.first { !$0.isEmpty } ?? member.userID
                return Row(userID: member.userID, displayName: name, avatarURL: member.avatarURL, showsFriendTag: false)
            }
        }
        if !contactRows.isEmpty {
            isLoading = false
            loadFailed = false
        }
    }

    private func busyMap() -> [String: CallParticipantStatus] {
        CallStore.shared.state.value.allParticipants.reduce(into: [:]) { result, participant in
            result[participant.id.lowercased()] = participant.status
        }
    }

    private func isSelf(_ text: String) -> Bool {
        guard let info = LoginStore.shared.state.value.loginUserInfo else { return false }
        let key = text.lowercased()
        if key == info.userID.lowercased() { return true }
        let nickname = info.nickname?.lowercased() ?? ""
        return !nickname.isEmpty && key == nickname
    }

    private func dismissSearchResult() {
        searchToken += 1
        submittedQuery = ""
        searchedRow = nil
        isSearching = false
        rebuild()
    }

    private func occupiedCount() -> Int {
        CallStore.shared.state.value.allParticipants.count + pickedOrder.count
    }

    private func extraRows() -> [Row] {
        let contactIDs = Set(contactRows.map(\.key))
        return pickedOrder.compactMap { key in
            guard !contactIDs.contains(key), let row = pickedRows[key] else { return nil }
            return Row(userID: row.userID, displayName: row.displayName, avatarURL: row.avatarURL, showsFriendTag: false)
        }
    }

    private func sortedContacts() -> [Row] {
        let busy = busyMap()
        let pickedIndex = Dictionary(uniqueKeysWithValues: pickedOrder.enumerated().map { ($0.element, $0.offset) })
        return contactRows.enumerated().sorted { left, right in
            let leftBusy = busy[left.element.key] != nil
            let rightBusy = busy[right.element.key] != nil
            if leftBusy != rightBusy { return leftBusy }
            let leftPick = pickedIndex[left.element.key]
            let rightPick = pickedIndex[right.element.key]
            if (leftPick == nil) != (rightPick == nil) { return leftPick != nil }
            if let leftPick, let rightPick, leftPick != rightPick { return leftPick < rightPick }
            return left.offset < right.offset
        }.map(\.element)
    }

    private func matches(_ query: String) -> [Row] {
        let key = query.lowercased()
        let localRows = contactRows.filter { $0.displayName.lowercased().contains(key) || $0.key.contains(key) }
            + extraRows().filter { $0.displayName.lowercased().contains(key) || $0.key.contains(key) }
        guard let searchedRow, searchedRow.key == key, !localRows.contains(where: { $0.key == key }) else {
            return localRows
        }
        return localRows + [searchedRow]
    }

    private func rebuild() {
        guard !isClosed else { return }
        let query = submittedQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if query.isEmpty {
            let extras = extraRows()
            let contacts = sortedContacts()
            let count = String(format: CallKitResources.text("callkit.invite.selected_count"), occupiedCount())
            let countText = occupiedCount() >= 9 ? count + CallKitResources.text("callkit.invite.limit_suffix") : count
            sections = []
            if !extras.isEmpty {
                sections.append(Section(title: CallKitResources.text("callkit.invite.other_ids"), countText: countText, rows: extras))
            }
            if !contacts.isEmpty {
                let titleKey = source == .friends ? "callkit.invite.friend_list" : "callkit.invite.member_list"
                sections.append(Section(title: CallKitResources.text(titleKey), countText: sections.isEmpty ? countText : "", rows: contacts))
            }
        } else {
            let rows = matches(query)
            let countText = String(format: CallKitResources.text("callkit.invite.match_count"), rows.count)
            sections = rows.isEmpty ? [] : [Section(title: CallKitResources.text("callkit.invite.search_results"), countText: countText, rows: rows)]
        }
        tableView.reloadData()
        syncStateView()
        submitButton.isEnabled = !pickedOrder.isEmpty
        submitButton.backgroundColor = pickedOrder.isEmpty ? CallKitTheme.sheetGrey : CallKitTheme.brand
        submitButton.setTitleColor(pickedOrder.isEmpty ? CallKitTheme.sheetText3 : .white, for: .normal)
    }

    private func syncStateView() {
        let hasRows = sections.contains { !$0.rows.isEmpty }
        tableView.isHidden = !hasRows
        activityIndicator.isHidden = !(isLoading || isSearching)
        if isLoading || isSearching { activityIndicator.startAnimating() } else { activityIndicator.stopAnimating() }
        retryButton.isHidden = !loadFailed
        stateLabel.isHidden = hasRows || (isLoading || isSearching) && !loadFailed
        if loadFailed {
            stateLabel.isHidden = false
            stateLabel.text = CallKitResources.text("callkit.invite.load_failed")
        } else if isLoading || isSearching {
            stateLabel.isHidden = false
            stateLabel.text = CallKitResources.text("callkit.invite.loading")
        } else if !hasRows {
            stateLabel.isHidden = false
            if !submittedQuery.isEmpty {
                stateLabel.text = CallKitResources.text("callkit.invite.no_results")
            } else {
                stateLabel.text = CallKitResources.text(source == .friends ? "callkit.invite.empty_friends" : "callkit.invite.empty_members")
            }
        }
    }

    @objc private func queryChanged() {
        clearButton.isHidden = searchField.text?.isEmpty != false
        syncSearchAppearance()
    }

    private func syncSearchAppearance() {
        let active = searchField.isFirstResponder || searchField.text?.isEmpty == false
        searchBox.backgroundColor = active ? .white : UIColor(hex: 0xEEF0F4)
        searchBox.layer.borderWidth = active ? 1.5 : 0
        searchBox.layer.borderColor = active ? CallKitTheme.brand.cgColor : nil
    }

    @objc private func clearSearch() {
        searchToken += 1
        searchField.text = ""
        submittedQuery = ""
        searchedRow = nil
        isSearching = false
        clearButton.isHidden = true
        syncSearchAppearance()
        rebuild()
    }

    @objc private func submitSearch() {
        let query = searchField.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !query.isEmpty else {
            clearSearch()
            CallKitToast.show(CallKitResources.text("callkit.invite.need_query"))
            return
        }
        if containsIDSeparator(query) {
            addManualIDs(query)
            return
        }
        if isSelf(query) {
            dismissSearchResult()
            CallKitToast.show(CallKitResources.text("callkit.invite.cannot_call_self"))
            return
        }
        if busyMap()[query.lowercased()] != nil, matches(query).isEmpty {
            showBusyToast(userID: query)
            return
        }
        searchToken += 1
        submittedQuery = query
        searchedRow = nil
        isSearching = false
        rebuild()
        if matches(query).isEmpty {
            searchRegisteredUser(query, token: searchToken)
        }
    }

    private func searchRegisteredUser(_ query: String, token: Int) {
        isSearching = true
        rebuild()
        V2TIMManager.sharedInstance().getUsersInfo([query], succ: { [weak self] profiles in
            let profile = profiles?.first { $0.userID?.lowercased() == query.lowercased() && Self.isRegistered($0) }
            DispatchQueue.main.async {
                self?.finishUserSearch(token: token, profile: profile, lookupSucceeded: true)
            }
        }, fail: { [weak self] code, message in
            CallKitLog.warning("invite user search failed: code=\(code) message=\(message ?? "")")
            DispatchQueue.main.async {
                self?.finishUserSearch(token: token, profile: nil, lookupSucceeded: code == Self.userNotFoundCode)
            }
        })
    }

    private func finishUserSearch(token: Int, profile: V2TIMUserFullInfo?, lookupSucceeded: Bool) {
        guard !isClosed, token == searchToken else { return }
        isSearching = false
        if let profile, let userID = profile.userID {
            searchedRow = Row(userID: userID,
                              displayName: profile.nickName?.isEmpty == false ? profile.nickName! : userID,
                              avatarURL: profile.faceURL,
                              showsFriendTag: false)
            rebuild()
        } else {
            searchedRow = nil
            rebuild()
            if lookupSucceeded {
                dismissSearchResult()
                CallKitToast.show(CallKitResources.text("callkit.invite.user_unregistered"))
            } else {
                CallKitToast.show(CallKitResources.text("callkit.invite.network_failed"))
            }
        }
    }

    private static let userNotFoundCode: Int32 = 70107

    private static func isRegistered(_ profile: V2TIMUserFullInfo) -> Bool {
        guard let userID = profile.userID else { return false }
        return !userID.isEmpty
    }

    private func containsIDSeparator(_ text: String) -> Bool {
        text.range(of: #"[\\s,，;；、]"#, options: .regularExpression) != nil
    }

    private func parseIDs(_ raw: String) -> [String] {
        var seen = Set<String>()
        return raw.components(separatedBy: CharacterSet(charactersIn: " \t\r\n,，;；、"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    private func addManualIDs(_ raw: String) {
        let ids = parseIDs(raw)
        guard !ids.isEmpty else { return }
        if ids.contains(where: { isSelf($0) }) {
            dismissSearchResult()
            CallKitToast.show(CallKitResources.text("callkit.invite.cannot_call_self"))
            return
        }
        let unknownIDs = ids.filter { id in !contactRows.contains { $0.key == id.lowercased() } }
            .filter { busyMap()[$0.lowercased()] == nil && pickedRows[$0.lowercased()] == nil }
        guard !unknownIDs.isEmpty else {
            applyManualIDs(ids, unregistered: [])
            return
        }
        searchToken += 1
        let token = searchToken
        V2TIMManager.sharedInstance().getUsersInfo(unknownIDs, succ: { [weak self] profiles in
            let registered = Set((profiles ?? []).filter { Self.isRegistered($0) }.compactMap { $0.userID?.lowercased() })
            let unregistered = unknownIDs.filter { !registered.contains($0.lowercased()) }
            DispatchQueue.main.async {
                guard let self, !self.isClosed, token == self.searchToken else { return }
                self.applyManualIDs(ids, unregistered: unregistered)
            }
        }, fail: { [weak self] code, message in
            CallKitLog.warning("invite ids lookup failed: code=\(code) message=\(message ?? "")")
            DispatchQueue.main.async {
                guard let self, !self.isClosed, token == self.searchToken else { return }
                if code == Self.userNotFoundCode {
                    self.applyManualIDs(ids, unregistered: unknownIDs)
                } else {
                    CallKitToast.show(CallKitResources.text("callkit.invite.network_failed"))
                }
            }
        })
    }

    private func applyManualIDs(_ ids: [String], unregistered: [String]) {
        let unregisteredKeys = Set(unregistered.map { $0.lowercased() })
        let busy = busyMap()
        var limitHit = false
        var skipped: [Row] = []
        for userID in ids where !unregisteredKeys.contains(userID.lowercased()) {
            let key = userID.lowercased()
            let row = contactRows.first(where: { $0.key == key })
                ?? Row(userID: userID, displayName: userID, avatarURL: nil, showsFriendTag: false)
            if busy[key] != nil || pickedRows[key] != nil {
                skipped.append(row)
                continue
            }
            guard occupiedCount() < 9 else {
                limitHit = true
                continue
            }
            pickedRows[key] = row
            pickedOrder.append(key)
        }
        clearSearch()
        if limitHit {
            CallKitToast.show(CallKitResources.text("callkit.invite.limit"))
        } else if !unregistered.isEmpty {
            CallKitToast.show(String(format: CallKitResources.text("callkit.invite.ids_unregistered"),
                                     unregistered.joined(separator: "、")))
        } else if let skipped = skipped.first {
            CallKitToast.show(String(format: CallKitResources.text("callkit.invite.skipped"), skipped.displayName))
        }
    }

    private func togglePick(_ row: Row) {
        if busyMap()[row.key] != nil {
            showBusyToast(userID: row.displayName)
            return
        }
        if let index = pickedOrder.firstIndex(of: row.key) {
            pickedOrder.remove(at: index)
            pickedRows.removeValue(forKey: row.key)
            rebuild()
            return
        }
        guard occupiedCount() < 9 else {
            CallKitToast.show(CallKitResources.text("callkit.invite.limit"))
            return
        }
        pickedRows[row.key] = row
        pickedOrder.append(row.key)
        if !submittedQuery.isEmpty {
            clearSearch()
        } else {
            rebuild()
        }
    }

    private func showBusyToast(userID: String) {
        CallKitToast.show(String(format: CallKitResources.text("callkit.invite.in_call"), userID))
    }

    @objc private func submitInvitation() {
        let picked = pickedOrder.compactMap { pickedRows[$0] }
        guard !picked.isEmpty else { return }
        let busy = busyMap()
        let invitees = picked.filter { busy[$0.key] == nil }
        guard !invitees.isEmpty else {
            let names = picked.map(\.displayName).joined(separator: "、")
            CallKitToast.show(String(format: CallKitResources.text("callkit.invite.skipped_all"), names))
            return
        }
        close()
        CallStore.shared.invite(participantIds: invitees.map(\.userID), params: nil) { result in
            DispatchQueue.main.async {
                if case .failure = result {
                    CallKitToast.show(CallKitResources.text("callkit.invite.failed"))
                }
            }
        }
    }

    @objc private func close() {
        guard !isClosed else { return }
        isClosed = true
        loadToken += 1
        searchToken += 1
        endEditing(true)
        cancellables.removeAll()
        onClose?()
    }

    @objc private func keyboardWillChange(_ notification: Notification) {
        guard let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
        let converted = convert(frame, from: nil)
        let overlap = max(0, bounds.maxY - converted.minY)
        footerBottomConstraint?.update(offset: -overlap)
        let bottomInset = overlap > 0 ? 25 : safeAreaInsets.bottom + 25
        submitBottomConstraint?.update(offset: -bottomInset)
        let duration = notification.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double ?? 0.25
        UIView.animate(withDuration: duration) { self.layoutIfNeeded() }
    }

    private func avatar(for urlString: String?, into imageView: UIImageView, tag: String) {
        if let cached = CallKitAvatarLoader.cachedImage(from: urlString) {
            imageView.image = cached
            return
        }
        imageView.image = CallKitResources.image(named: "callkit_default_avatar")
        CallKitAvatarLoader.image(from: urlString) { [weak imageView] image in
            guard let image, let imageView, imageView.accessibilityHint == tag else { return }
            imageView.image = image
        }
    }
}

extension InviteMemberPage: UITextFieldDelegate {

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        guard textField.markedTextRange == nil else { return false }
        submitSearch()
        return true
    }

    func textFieldDidBeginEditing(_ textField: UITextField) {
        syncSearchAppearance()
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        syncSearchAppearance()
    }
}

extension InviteMemberPage: UITableViewDataSource, UITableViewDelegate {

    func numberOfSections(in tableView: UITableView) -> Int {
        sections.count
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        sections[section].rows.count
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        28
    }

    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        let data = sections[section]
        let view = UIView()
        let title = UILabel()
        title.text = data.title
        title.font = .systemFont(ofSize: 12)
        title.textColor = CallKitTheme.sheetText2
        let count = UILabel()
        count.text = data.countText
        count.font = .systemFont(ofSize: 12)
        count.textColor = CallKitTheme.sheetText3
        [title, count].forEach { view.addSubview($0) }
        title.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(18)
            make.trailing.lessThanOrEqualTo(count.snp.leading).offset(-8)
            make.centerY.equalToSuperview().offset(2)
        }
        count.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-18)
            make.centerY.equalTo(title)
        }
        return view
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "InviteMemberCell", for: indexPath)
        guard let inviteCell = cell as? InviteMemberCell else { return cell }
        let data = sections[indexPath.section]
        let row = data.rows[indexPath.row]
        let corners: UIRectCorner = switch (indexPath.row == 0, indexPath.row == data.rows.count - 1) {
        case (true, true): [.topLeft, .topRight, .bottomLeft, .bottomRight]
        case (true, false): [.topLeft, .topRight]
        case (false, true): [.bottomLeft, .bottomRight]
        default: []
        }
        inviteCell.configure(row: row,
                             isPicked: pickedRows[row.key] != nil,
                             isBusy: busyMap()[row.key] != nil,
                             corners: corners,
                             showsSeparator: indexPath.row < data.rows.count - 1)
        inviteCell.avatarImageView.accessibilityHint = row.userID
        avatar(for: row.avatarURL, into: inviteCell.avatarImageView, tag: row.userID)
        return inviteCell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        togglePick(sections[indexPath.section].rows[indexPath.row])
    }
}

private final class InviteMemberCell: UITableViewCell {

    let avatarImageView = UIImageView()
    private let cardView = UIView()
    private let nameLabel = UILabel()
    private let idLabel = UILabel()
    private let tagLabel = UILabel()
    private let tagContainer = UIView()
    private let tickView = InviteTickView()
    private let separator = UIView()
    private var corners: UIRectCorner = []

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundColor = .clear
        contentView.backgroundColor = .clear
        cardView.backgroundColor = .white
        cardView.clipsToBounds = true
        avatarImageView.layer.cornerRadius = 19
        avatarImageView.clipsToBounds = true
        avatarImageView.contentMode = .scaleAspectFill
        nameLabel.font = .systemFont(ofSize: 15)
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        idLabel.font = .systemFont(ofSize: 11)
        idLabel.textColor = CallKitTheme.sheetText3
        idLabel.lineBreakMode = .byTruncatingTail
        tagLabel.font = .systemFont(ofSize: 10)
        tagLabel.text = CallKitResources.text("callkit.invite.friend_tag")
        tagContainer.layer.cornerRadius = 9
        tagContainer.setContentHuggingPriority(.required, for: .horizontal)
        tagContainer.setContentCompressionResistancePriority(.required, for: .horizontal)
        tagLabel.setContentHuggingPriority(.required, for: .horizontal)
        tagLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        tagContainer.addSubview(tagLabel)
        tagLabel.snp.makeConstraints { make in
            make.edges.equalToSuperview().inset(UIEdgeInsets(top: 0, left: 7, bottom: 0, right: 7))
            make.height.equalTo(18)
        }
        let infoStack = UIStackView(arrangedSubviews: [nameLabel, idLabel])
        infoStack.axis = .vertical
        infoStack.spacing = 2
        infoStack.setContentHuggingPriority(UILayoutPriority(1), for: .horizontal)
        let rowStack = UIStackView(arrangedSubviews: [avatarImageView, infoStack, tagContainer, tickView])
        rowStack.axis = .horizontal
        rowStack.alignment = .center
        rowStack.spacing = 10
        separator.backgroundColor = CallKitTheme.sheetLine
        contentView.addSubview(cardView)
        [rowStack, separator].forEach { cardView.addSubview($0) }
        cardView.snp.makeConstraints { make in
            make.edges.equalToSuperview().inset(UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 16))
        }
        rowStack.snp.makeConstraints { make in
            make.edges.equalToSuperview().inset(UIEdgeInsets(top: 8, left: 12, bottom: 8, right: 12))
        }
        avatarImageView.snp.makeConstraints { make in make.size.equalTo(38) }
        tickView.snp.makeConstraints { make in make.size.equalTo(20) }
        separator.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(60)
            make.trailing.bottom.equalToSuperview()
            make.height.equalTo(1)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        cardView.layer.cornerRadius = corners.isEmpty ? 0 : 12
        cardView.layer.maskedCorners = CACornerMask(rawValue: corners.rawValue)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        avatarImageView.accessibilityHint = nil
    }

    func configure(row: InviteMemberPage.Row, isPicked: Bool, isBusy: Bool, corners: UIRectCorner, showsSeparator: Bool) {
        self.corners = corners
        nameLabel.text = row.displayName
        idLabel.text = "User ID: \(row.userID)"
        tagContainer.isHidden = !row.showsFriendTag
        nameLabel.textColor = isBusy ? CallKitTheme.sheetText3 : CallKitTheme.sheetText
        tagLabel.textColor = isBusy ? CallKitTheme.sheetText3 : CallKitTheme.brand
        tagContainer.backgroundColor = isBusy ? CallKitTheme.sheetTagBackground : CallKitTheme.brand.withAlphaComponent(0.12)
        avatarImageView.alpha = isBusy ? 0.5 : 1
        tickView.configure(isPicked: isPicked || isBusy, isBusy: isBusy)
        separator.isHidden = !showsSeparator
        setNeedsLayout()
    }
}

private final class InviteTickView: UIView {

    private let checkLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        layer.borderWidth = 1.5
        checkLabel.text = "✓"
        checkLabel.font = .systemFont(ofSize: 12, weight: .bold)
        checkLabel.textAlignment = .center
        addSubview(checkLabel)
        checkLabel.snp.makeConstraints { make in make.edges.equalToSuperview() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.width / 2
    }

    func configure(isPicked: Bool, isBusy: Bool) {
        let fill = isBusy ? CallKitTheme.sheetText3 : CallKitTheme.brand
        backgroundColor = isPicked ? fill : .clear
        layer.borderColor = isPicked ? fill.cgColor : UIColor(hex: 0xDCDFE3).cgColor
        checkLabel.textColor = isPicked ? .white : .clear
    }
}
