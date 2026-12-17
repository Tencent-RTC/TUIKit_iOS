import UIKit
import ImSDK_Plus
import AtomicXCore
import SnapKit

internal final class ChatMeetingInviteController: UIViewController, SystemNavigationBarPage {
    private enum Layout {
        static let spacing = TUIChatKitTheme.spacing
        static let tabHeight = CGFloat(spacing.titleSpacing + spacing.bubbleSpacing)
        static let allHeight = CGFloat(spacing.largeSpacing)
        static let inset = CGFloat(spacing.bubbleSpacing)
        static let checkSize = CGFloat(spacing.normalSpacing)
    }

    private enum Source { case group, contacts }

    var onConfirm: (([String]) -> Void)?
    private static let invitationBatchLimit = 20
    private let groupID: String?
    private var excluded: Set<String>
    private let accountGeneration = ChatMeetingCoordinator.shared.accountGeneration
    private var isCurrentAccount: Bool {
        accountGeneration == ChatMeetingCoordinator.shared.accountGeneration
    }
    private let currentUserID = LoginStore.shared.state.value.loginUserInfo?.userID
    private let recentUserIDs: [String]
    private let header = UIStackView()
    private let tabBar = UIView()
    private let groupTab = UIButton(type: .system)
    private let contactsTab = UIButton(type: .system)
    private let tabIndicator = UIView()
    private let search = ContactSearchBarView()
    private let peoplePicker = UserPickerView()
    private let selectAll = UIControl()
    private let selectAllCheck = SelectionCheckBox()
    private let selectAllLabel = UILabel()
    private let loadMore = UIButton(type: .system)
    private let status = UILabel()
    private let emptyLabel = UILabel()
    private let selectionBar = UserPickerSelectionBar(style: .prominent)
    private let closeButton = ExpandedHitButton(type: .system)
    private let searchButton = ExpandedHitButton(type: .system)
    private var source: Source
    private var members: [ChatMeetingPerson] = []
    private var contacts: [ChatMeetingPerson] = []
    private var selection: [ChatMeetingPerson] = []
    private var nextSequence: UInt64 = 0
    private var visitedSequences = Set<UInt64>()
    private var hasMore = true
    private var loadingMembers = false
    private var loadingContacts = false
    private var contactsLoaded = false
    private var sending = false
    private var searchVisible = false
    private var originalPopGestureEnabled: Bool?

    init(groupID: String?, excluded: Set<String>) {
        self.groupID = groupID
        self.excluded = excluded
        source = groupID == nil ? .contacts : .group
        recentUserIDs = ConversationListStore.create().state.value.conversationList
            .filter { $0.conversationID.hasPrefix("c2c_") && $0.lastMessage != nil }
            .sorted { ($0.lastMessage?.timestamp ?? 0) > ($1.lastMessage?.timestamp ?? 0) }
            .map { String($0.conversationID.dropFirst(4)) }
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = meetingText("SelectParticipants")
        view.backgroundColor = TUIChatKitTheme.colors.bgColorOperate
        setupNavigation()
        setupHeader()
        setupBottomBar()
        setupTable()
        rebuild()
        load()
    }

    private func setupNavigation() {
        let colors = TUIChatKitTheme.colors
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = colors.bgColorTopBar
        appearance.titleTextAttributes = [.foregroundColor: colors.textColorPrimary,
                                          .font: TUIChatKitTheme.fonts.body4Medium]
        navigationItem.standardAppearance = appearance
        navigationItem.scrollEdgeAppearance = appearance
        navigationItem.hidesBackButton = true
        closeButton.setImage(UIImage(systemName: "xmark"), for: .normal)
        closeButton.tintColor = colors.textColorPrimary
        closeButton.accessibilityLabel = LocalizedChatString("Cancel")
        closeButton.addTarget(self, action: #selector(cancel), for: .touchUpInside)
        searchButton.setImage(UIImage(systemName: "magnifyingglass"), for: .normal)
        searchButton.tintColor = colors.textColorPrimary
        searchButton.accessibilityLabel = meetingText("SearchParticipants")
        searchButton.addTarget(self, action: #selector(toggleSearch), for: .touchUpInside)
        for button in [closeButton, searchButton] {
            button.frame = CGRect(x: 0, y: 0, width: 28, height: 44)
            button.minimumHitSize = CGSize(width: 44, height: 44)
        }
        let closeItem = UIBarButtonItem(customView: closeButton)
        let searchItem = UIBarButtonItem(customView: searchButton)
        for item in [closeItem, searchItem] {
            if item.responds(to: NSSelectorFromString("setHidesSharedBackground:")) {
                item.setValue(true, forKey: "hidesSharedBackground")
            }
        }
        navigationItem.leftBarButtonItem = closeItem
        navigationItem.rightBarButtonItem = searchItem
    }

    private func setupHeader() {
        let colors = TUIChatKitTheme.colors
        header.axis = .vertical
        view.addSubview(header)
        header.snp.makeConstraints {
            $0.top.equalTo(view.safeAreaLayoutGuide)
            $0.leading.trailing.equalToSuperview()
        }
        header.addArrangedSubview(tabBar)
        tabBar.isHidden = groupID == nil
        tabBar.backgroundColor = colors.bgColorOperate
        tabBar.snp.makeConstraints { $0.height.equalTo(Layout.tabHeight).priority(.high) }
        groupTab.setTitle(meetingText("GroupPeople"), for: .normal)
        contactsTab.setTitle(meetingText("OtherContacts"), for: .normal)
        groupTab.isEnabled = groupID != nil
        groupTab.addTarget(self, action: #selector(showGroup), for: .touchUpInside)
        contactsTab.addTarget(self, action: #selector(showContacts), for: .touchUpInside)
        for button in [groupTab, contactsTab] {
            button.titleLabel?.font = TUIChatKitTheme.fonts.caption1Regular
            tabBar.addSubview(button)
        }
        groupTab.snp.makeConstraints {
            $0.leading.top.bottom.equalToSuperview()
            $0.width.equalToSuperview().multipliedBy(0.5)
        }
        contactsTab.snp.makeConstraints {
            $0.trailing.top.bottom.equalToSuperview()
            $0.leading.equalTo(groupTab.snp.trailing)
        }
        let verticalDivider = UIView()
        verticalDivider.backgroundColor = colors.strokeColorPrimary
        tabBar.addSubview(verticalDivider)
        verticalDivider.snp.makeConstraints {
            $0.center.equalToSuperview()
            $0.width.equalTo(0.5)
            $0.height.equalTo(Layout.checkSize)
        }
        let bottomDivider = UIView()
        bottomDivider.backgroundColor = colors.strokeColorPrimary
        tabBar.addSubview(bottomDivider)
        bottomDivider.snp.makeConstraints {
            $0.leading.trailing.bottom.equalToSuperview()
            $0.height.equalTo(0.5)
        }
        tabIndicator.backgroundColor = colors.textColorLink
        tabBar.addSubview(tabIndicator)
        header.addArrangedSubview(search)
        search.containerInsets = UIEdgeInsets(top: 8, left: Layout.inset, bottom: 8, right: Layout.inset)
        search.placeholder = meetingText("SearchLoaded")
        search.onQueryChange = { [weak self] _ in self?.rebuild() }
        search.isHidden = true
        header.addArrangedSubview(selectAll)
        selectAll.snp.makeConstraints { $0.height.equalTo(Layout.allHeight) }
        selectAll.addTarget(self, action: #selector(toggleAll), for: .touchUpInside)
        selectAll.addSubview(selectAllCheck)
        selectAll.addSubview(selectAllLabel)
        selectAllCheck.snp.makeConstraints {
            $0.leading.equalToSuperview().offset(Layout.inset)
            $0.centerY.equalToSuperview()
            $0.width.height.equalTo(Layout.checkSize)
        }
        selectAllLabel.font = TUIChatKitTheme.fonts.body4Regular
        selectAllLabel.textColor = colors.textColorPrimary
        selectAllLabel.isUserInteractionEnabled = false
        selectAllLabel.snp.makeConstraints {
            $0.leading.equalTo(selectAllCheck.snp.trailing).offset(Layout.inset)
            $0.trailing.equalToSuperview().inset(Layout.inset)
            $0.centerY.equalToSuperview()
        }
        selectAll.isAccessibilityElement = true
        selectAll.accessibilityTraits = [.button]
        status.font = TUIChatKitTheme.fonts.caption3Regular
        status.textColor = colors.textColorSecondary
        status.numberOfLines = 0
        status.textAlignment = .center
        header.addArrangedSubview(status)
        status.isHidden = true
    }

    private func setupBottomBar() {
        view.addSubview(selectionBar)
        selectionBar.snp.makeConstraints { $0.leading.trailing.bottom.equalToSuperview() }
        selectionBar.onConfirm = { [weak self] in self?.confirm() }
        selectionBar.onRemove = { [weak self] item in
            guard let self, let person = self.selection.first(where: { $0.id == item.userID }) else { return }
            self.toggle(person)
        }
    }

    private func setupTable() {
        let colors = TUIChatKitTheme.colors
        view.addSubview(peoplePicker)
        peoplePicker.snp.makeConstraints {
            $0.top.equalTo(header.snp.bottom)
            $0.leading.trailing.equalTo(view.safeAreaLayoutGuide)
            $0.bottom.equalTo(selectionBar.snp.top)
        }
        peoplePicker.onItemTap = { [weak self] id in
            guard let self, let person = self.visiblePeople.first(where: { $0.id == id }) else { return }
            self.toggle(person)
        }
        loadMore.frame = CGRect(x: 0, y: 0, width: 320, height: 48)
        loadMore.titleLabel?.font = TUIChatKitTheme.fonts.caption2Regular
        loadMore.setTitleColor(colors.textColorLink, for: .normal)
        loadMore.addTarget(self, action: #selector(load), for: .touchUpInside)
        emptyLabel.font = TUIChatKitTheme.fonts.caption2Regular
        emptyLabel.textColor = colors.textColorSecondary
        emptyLabel.textAlignment = .center
        emptyLabel.numberOfLines = 0
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if originalPopGestureEnabled == nil {
            originalPopGestureEnabled = navigationController?.interactivePopGestureRecognizer?.isEnabled
        }
        navigationController?.setNavigationBarHidden(false, animated: animated)
        rebuild()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        search.hideKeyboard()
        if let enabled = originalPopGestureEnabled {
            navigationController?.interactivePopGestureRecognizer?.isEnabled = enabled
        }
        if let next = navigationController?.topViewController, next !== self {
            navigationController?.setNavigationBarHidden(!(next is SystemNavigationBarPage), animated: animated)
        }
    }

    @objc private func showGroup() { changeSource(.group) }
    @objc private func showContacts() { changeSource(.contacts) }

    private func changeSource(_ next: Source) {
        guard !sending, next != source, next != .group || groupID != nil else { return }
        source = next
        status.text = nil
        rebuild()
        peoplePicker.scrollToTop()
        load()
    }

    @objc private func toggleSearch() {
        guard !sending else { return }
        searchVisible.toggle()
        search.isHidden = !searchVisible
        if searchVisible {
            view.layoutIfNeeded()
            search.showKeyboard()
        } else {
            search.hideKeyboard()
            search.clearQuery()
        }
    }

    @objc private func load() {
        guard !sending, isCurrentAccount else { return }
        if source == .group {
            guard let groupID, hasMore, !loadingMembers else { return }
            loadingMembers = true
            rebuild()
            V2TIMManager.sharedInstance().getGroupMemberList(groupID, filter: 0, nextSeq: nextSequence,
                succ: { [weak self] sequence, page in
                    DispatchQueue.main.async {
                        guard let self, self.isCurrentAccount else { return }
                        self.loadingMembers = false
                        self.hasMore = sequence != 0 && sequence != self.nextSequence
                            && !self.visitedSequences.contains(sequence)
                        self.visitedSequences.insert(sequence)
                        self.nextSequence = sequence
                        let added = (page ?? []).compactMap { info -> ChatMeetingPerson? in
                            guard let id = info.userID, !id.isEmpty else { return nil }
                            let name = [info.nameCard, info.nickName, id].compactMap { $0 }
                                .first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? id
                            return ChatMeetingPerson(id: id, name: name, avatar: info.faceURL ?? "")
                        }
                        self.members = self.merged(self.members, with: added)
                        self.status.text = nil
                        self.rebuild()
                        if self.source == .group, self.hasMore { self.load() }
                    }
                }, fail: { [weak self] _, _ in self?.loadFailed(.group) })
        } else {
            guard !contactsLoaded, !loadingContacts else { return }
            loadingContacts = true
            rebuild()
            V2TIMManager.sharedInstance().getFriendList(succ: { [weak self] friends in
                DispatchQueue.main.async {
                    guard let self, self.isCurrentAccount else { return }
                    self.loadingContacts = false
                    self.contactsLoaded = true
                    let added = (friends ?? []).compactMap { friend -> ChatMeetingPerson? in
                        guard let id = friend.userID, !id.isEmpty else { return nil }
                        let name = [friend.friendRemark, friend.userFullInfo?.nickName, id].compactMap { $0 }
                            .first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? id
                        return ChatMeetingPerson(id: id, name: name, avatar: friend.userFullInfo?.faceURL ?? "")
                    }
                    self.contacts = self.merged([], with: added)
                    self.status.text = nil
                    self.rebuild()
                }
            }, fail: { [weak self] _, _ in self?.loadFailed(.contacts) })
        }
    }

    private func merged(_ previous: [ChatMeetingPerson], with added: [ChatMeetingPerson]) -> [ChatMeetingPerson] {
        let updated = Dictionary(added.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        selection = selection.map { updated[$0.id] ?? $0 }
        return ChatMeetingPerson.ordered(previous + added, preserving: [])
    }

    private func loadFailed(_ failedSource: Source) {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isCurrentAccount else { return }
            if failedSource == .group { self.loadingMembers = false } else { self.loadingContacts = false }
            if self.source == failedSource { self.status.text = meetingText("QueryFailed") }
            self.rebuild()
        }
    }

    private var visiblePeople: [ChatMeetingPerson] {
        let people = source == .group ? members : contacts
        let query = search.currentText.trimmingCharacters(in: .whitespacesAndNewlines)
        return people.filter {
            query.isEmpty || $0.displayName().localizedCaseInsensitiveContains(query)
                || $0.id.localizedCaseInsensitiveContains(query)
        }.sorted { $0.displayName().localizedStandardCompare($1.displayName()) == .orderedAscending }
    }

    private func isLocked(_ person: ChatMeetingPerson) -> Bool {
        excluded.contains(person.id) || person.id == currentUserID
    }

    private func rebuild() {
        guard isViewLoaded else { return }
        let colors = TUIChatKitTheme.colors
        let people = visiblePeople
        let byID = Dictionary(people.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let recent = Array(recentUserIDs.compactMap { byID[$0] }.prefix(5))
        let recentIDs = Set(recent.map(\.id))
        let grouped = Dictionary(grouping: people.filter { !recentIDs.contains($0.id) }) { person -> String in
            let latin = person.displayName().applyingTransform(.toLatin, reverse: false) ?? person.displayName()
            let folded = latin.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            guard let first = folded.uppercased().first, first >= "A", first <= "Z" else { return "#" }
            return String(first)
        }
        func pickerItem(_ person: ChatMeetingPerson) -> UserPickerItem {
            UserPickerItem(userID: person.id, avatarURL: person.avatar, title: person.displayName(),
                           isDisabled: isLocked(person))
        }
        var sections: [UserPickerView.Section] = []
        if !recent.isEmpty {
            sections.append(.init(indexTitle: "☆", title: meetingText("RecentContacts"),
                                  items: recent.map(pickerItem), headerIcon: UIImage(systemName: "clock")))
        }
        sections += grouped.keys.sorted { $0 == "#" ? false : $1 == "#" ? true : $0 < $1 }
            .map { .init(indexTitle: $0, title: $0, items: (grouped[$0] ?? []).map(pickerItem)) }
        let selectedIDs = Set(selection.map(\.id))
        let checkedIDs = selectedIDs.union(people.filter { isLocked($0) }.map(\.id))
        peoplePicker.displaySections(sections, checkedIDs: checkedIDs, showsIndex: search.currentText.isEmpty,
                                     allowsItemInteraction: !sending)
        groupTab.setTitleColor(source == .group ? colors.textColorLink : colors.textColorPrimary, for: .normal)
        contactsTab.setTitleColor(source == .contacts ? colors.textColorLink : colors.textColorPrimary, for: .normal)
        groupTab.isEnabled = groupID != nil && !sending
        contactsTab.isEnabled = !sending
        tabIndicator.snp.remakeConstraints {
            $0.bottom.equalToSuperview()
            $0.height.equalTo(2)
            $0.leading.trailing.equalTo(source == .group ? groupTab : contactsTab)
        }
        let selectable = people.filter { !isLocked($0) }
        selectAllCheck.isChecked = !people.isEmpty && selectable.allSatisfy { selectedIDs.contains($0.id) }
        selectAllCheck.isLocked = sending || selectable.isEmpty
        let countKey = source == .group && hasMore ? "SelectAllLoadedFormat" : "SelectAllFormat"
        selectAllLabel.text = String(format: meetingText(countKey), people.count)
        selectAll.accessibilityLabel = selectAllLabel.text
        selectAll.accessibilityValue = "\(selection.count)"
        selectAll.isEnabled = !sending && !selectable.isEmpty
        let loading = source == .group ? loadingMembers : loadingContacts
        let more = source == .group ? hasMore : !contactsLoaded
        loadMore.setTitle(meetingText(loading ? "Checking" : "LoadMore"), for: .normal)
        loadMore.isEnabled = more && !loading && !sending
        emptyLabel.text = meetingText(loading ? "Checking" : "EmptyParticipants")
        peoplePicker.setSupplementaryViews(footer: more ? loadMore : nil, emptyBackground: people.isEmpty ? emptyLabel : nil)
        status.isHidden = status.text?.isEmpty != false
        search.isUserInteractionEnabled = !sending
        closeButton.isEnabled = !sending
        searchButton.isEnabled = !sending
        navigationItem.hidesBackButton = sending
        let title = sending ? "\(meetingText("Sending"))(\(selection.count))"
            : String(format: meetingText("ConfirmSelectionFormat"), selection.count)
        selectionBar.update(items: selection.map(pickerItem), title: title,
                            isEnabled: !selection.isEmpty && !sending, allowsRemoval: !sending)
        if navigationController?.topViewController === self, let enabled = originalPopGestureEnabled {
            navigationController?.interactivePopGestureRecognizer?.isEnabled = !sending && enabled
        }
    }

    private func toggle(_ person: ChatMeetingPerson) {
        guard !sending, !isLocked(person), isCurrentAccount else { return }
        if let index = selection.firstIndex(where: { $0.id == person.id }) {
            selection.remove(at: index)
        } else if selection.count < Self.invitationBatchLimit {
            selection.append(person)
        } else {
            showLimit()
        }
        rebuild()
    }

    @objc private func toggleAll() {
        guard !sending, isCurrentAccount else { return }
        let people = visiblePeople.filter { !isLocked($0) }
        let selectedIDs = Set(selection.map(\.id))
        let remaining = people.filter { !selectedIDs.contains($0.id) }
        if remaining.isEmpty {
            let ids = Set(people.map(\.id))
            selection.removeAll { ids.contains($0.id) }
        } else {
            let capacity = Self.invitationBatchLimit - selection.count
            selection.append(contentsOf: remaining.prefix(capacity))
            if remaining.count > capacity { showLimit() }
        }
        rebuild()
    }

    private func showLimit() { status.text = String(format: meetingText("LimitFormat"), Self.invitationBatchLimit) }

    private func confirm() {
        guard !sending, !selection.isEmpty, isCurrentAccount, let onConfirm else { return }
        search.hideKeyboard()
        sending = true
        rebuild()
        onConfirm(selection.map(\.id))
    }

    func updateExcluded(_ ids: Set<String>) {
        guard excluded != ids else { return }
        excluded = ids
        if !sending { selection.removeAll { ids.contains($0.id) } }
        if isViewLoaded { rebuild() }
    }

    func invalidate() {
        sending = false
        close()
    }

    func finishSending(failedIDs: Set<String>) {
        guard isCurrentAccount else { invalidate(); return }
        sending = false
        if failedIDs.isEmpty {
            close()
        } else {
            selection = selection.filter { failedIDs.contains($0.id) && !isLocked($0) }
            status.text = String(format: meetingText("PartialFailureFormat"), failedIDs.count)
            rebuild()
        }
    }

    @objc private func cancel() {
        if !sending { close() }
    }

    private func close() {
        onConfirm = nil
        viewIfLoaded?.endEditing(true)
        guard let navigation = navigationController,
              let index = navigation.viewControllers.firstIndex(where: { $0 === self }), index > 0 else { return }
        if navigation.topViewController === self {
            navigation.popViewController(animated: true)
        } else {
            navigation.setViewControllers(navigation.viewControllers.filter { $0 !== self }, animated: false)
        }
    }
}
