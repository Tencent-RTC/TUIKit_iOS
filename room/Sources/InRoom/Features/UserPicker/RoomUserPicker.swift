import AtomicXCore
import Combine
import SnapKit
import UIKit

@MainActor
final class RoomUserPicker: NSObject {

    var onConfirm: (([RoomUser]) -> Void)?

    private let popup = RoomPopup()
    private let header = UIView()
    private let titleLabel = UILabel()
    private let cancelButton = UIButton(type: .custom)
    private let backButton = UIButton(type: .custom)
    private let confirmButton = UIButton(type: .custom)
    private let searchInput = UITextField()
    private let selectedSummary = UIView()
    private let selectedCountLabel = UILabel()
    private let selectedFacesScroll = UIScrollView()
    private let selectedFacesStack = UIStackView()
    private let selectedDivider = UIView()
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let emptyStack = UIStackView()
    private let emptyLabel = UILabel()

    private var cancellableSet = Set<AnyCancellable>()
    private var selected: [RoomUser] = []
    private var contacts: [RoomUser] = []
    private var visibleContacts: [RoomUser] = []
    private var isSelectedPage = false
    private var isOpen = false

    override init() {
        super.init()
        popup.handleAreaHeight = 12
        popup.heightFraction = 0.84
        popup.onDismiss = { [weak self] _ in self?.cleanup() }
        setupContent()
        RoomKitThemeController.bind(popup.contentView) { [weak self] in self?.applyTheme() }
        applyTheme()
    }

    func show(attendees: [RoomUser], in host: UIView) {
        guard !isOpen else { return }
        isOpen = true
        selected = attendees
        isSelectedPage = false
        searchInput.text = ""
        if let providedContacts = RoomKitManagerImpl.instance?.contactList {
            contacts = providedContacts.map { providedContact($0) }
        } else {
            observeFriendContacts()
        }
        popup.show(in: host)
        updateViews()
    }

    private func observeFriendContacts() {
        contacts = ContactStore.shared.state.value.friendList.map { contactUser($0) }
        ContactStore.shared.state.subscribe(
            StatePublisherSelector(keyPath: \ContactState.friendList)
        ).receive(on: RunLoop.main).sink { [weak self] in
            self?.contacts = $0.map { self?.contactUser($0) ?? RoomUser() }
            self?.updateList()
        }.store(in: &cancellableSet)
        ContactStore.shared.loadFriends { [weak self] result in
            if case .failure(let error) = result {
                DispatchQueue.main.async {
                    guard self?.isOpen == true else { return }
                    ErrorLocalized.showError(code: error.code, message: error.message)
                }
            }
        }
    }

    private func providedContact(_ contact: RoomKitContact) -> RoomUser {
        var user = RoomUser()
        let userName = contact.userName ?? ""
        user.userID = contact.userID
        user.userName = userName.isEmpty ? contact.userID : userName
        user.avatarURL = contact.avatarUrl ?? ""
        return user
    }

    func dismiss() {
        guard isOpen else { return }
        cleanup()
        popup.dismiss()
    }

    private func setupContent() {
        cancelButton.setTitle(RoomKitResources.localizedString("roomkit.common.cancel"), for: .normal)
        cancelButton.setTitleColor(.roomKitFgSecondary, for: .normal)
        cancelButton.titleLabel?.font = .systemFont(ofSize: 13)
        cancelButton.contentEdgeInsets = UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 16)
        cancelButton.addTarget(self, action: #selector(handleCancel), for: .touchUpInside)
        backButton.setImage(RoomKitResources.image(named: "roomkit_icon_back_small"), for: .normal)
        backButton.tintColor = .roomKitFgSecondary
        backButton.addTarget(self, action: #selector(handleCancel), for: .touchUpInside)
        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.textColor = .roomKitFgPrimary
        titleLabel.textAlignment = .center
        confirmButton.setTitleColor(.roomKitAccent, for: .normal)
        confirmButton.titleLabel?.font = .systemFont(ofSize: 13, weight: .semibold)
        confirmButton.contentEdgeInsets = UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 16)
        confirmButton.addTarget(self, action: #selector(handleConfirm), for: .touchUpInside)
        [cancelButton, backButton, titleLabel, confirmButton].forEach(header.addSubview)
        header.snp.makeConstraints { $0.height.equalTo(44) }
        cancelButton.snp.makeConstraints { $0.leading.top.bottom.equalToSuperview() }
        backButton.snp.makeConstraints { $0.leading.equalToSuperview().offset(16); $0.centerY.equalToSuperview(); $0.size.equalTo(16) }
        titleLabel.snp.makeConstraints { $0.center.equalToSuperview() }
        confirmButton.snp.makeConstraints { $0.trailing.top.bottom.equalToSuperview() }
        searchInput.font = .systemFont(ofSize: 13)
        searchInput.textColor = .roomKitFgPrimary
        searchInput.attributedPlaceholder = NSAttributedString(
            string: RoomKitResources.localizedString("roomkit.participants.search_placeholder"),
            attributes: [.foregroundColor: UIColor.roomKitFgTertiary])
        searchInput.backgroundColor = .roomKitBgSurface
        searchInput.layer.cornerRadius = 18
        searchInput.layer.borderWidth = 1
        searchInput.layer.masksToBounds = true
        searchInput.leftViewMode = .always
        searchInput.leftView = searchIconView()
        searchInput.returnKeyType = .done
        searchInput.delegate = self
        searchInput.addTarget(self, action: #selector(handleSearchChanged), for: .editingChanged)
        searchInput.addTarget(self, action: #selector(handleSearchFocusChanged), for: [.editingDidBegin, .editingDidEnd])
        searchInput.snp.makeConstraints { $0.height.equalTo(36) }
        selectedCountLabel.font = .systemFont(ofSize: 13)
        selectedCountLabel.textColor = .roomKitFgSecondary
        selectedFacesStack.axis = .horizontal
        selectedFacesStack.alignment = .center
        selectedFacesStack.spacing = 6
        selectedFacesScroll.showsHorizontalScrollIndicator = false
        selectedFacesScroll.addSubview(selectedFacesStack)
        selectedFacesStack.snp.makeConstraints {
            $0.leading.top.bottom.equalToSuperview()
            $0.height.equalToSuperview()
            $0.trailing.equalToSuperview().priority(.low)
        }
        let chevron = UIImageView(image: RoomKitResources.image(named: "roomkit_icon_chevron_right_tertiary"))
        chevron.snp.makeConstraints { $0.size.equalTo(16) }
        [selectedCountLabel, selectedFacesScroll, chevron].forEach(selectedSummary.addSubview)
        selectedCountLabel.snp.makeConstraints { $0.leading.centerY.equalToSuperview() }
        selectedFacesScroll.snp.makeConstraints {
            $0.leading.equalTo(selectedCountLabel.snp.trailing).offset(10)
            $0.trailing.equalTo(chevron.snp.leading).offset(-10)
            $0.top.bottom.equalToSuperview()
        }
        chevron.snp.makeConstraints { $0.trailing.centerY.equalToSuperview() }
        selectedSummary.snp.makeConstraints { $0.height.equalTo(52) }
        let summaryTap = UITapGestureRecognizer(target: self, action: #selector(handleSelectedSummary))
        selectedSummary.addGestureRecognizer(summaryTap)
        selectedDivider.backgroundColor = .roomKitBorder
        selectedDivider.snp.makeConstraints { $0.height.equalTo(1) }
        tableView.backgroundColor = .roomKitBgSurface
        tableView.separatorStyle = .none
        tableView.rowHeight = 50
        tableView.keyboardDismissMode = .onDrag
        tableView.register(RoomUserPickerCell.self, forCellReuseIdentifier: RoomUserPickerCell.reuseIdentifier)
        tableView.dataSource = self
        tableView.delegate = self
        emptyLabel.font = .systemFont(ofSize: 13)
        emptyLabel.textColor = .roomKitFgTertiary
        emptyStack.axis = .vertical
        emptyStack.alignment = .center
        emptyStack.addArrangedSubview(emptyLabel)
        popup.contentView.addSubview(header)
        popup.contentView.addSubview(searchInput)
        popup.contentView.addSubview(selectedSummary)
        popup.contentView.addSubview(selectedDivider)
        popup.contentView.addSubview(tableView)
        popup.contentView.addSubview(emptyStack)
        header.snp.makeConstraints { $0.top.leading.trailing.equalToSuperview() }
        searchInput.snp.makeConstraints {
            $0.top.equalTo(header.snp.bottom).offset(4)
            $0.leading.trailing.equalToSuperview().inset(16)
        }
        selectedSummary.snp.makeConstraints {
            $0.top.equalTo(searchInput.snp.bottom).offset(4)
            $0.leading.trailing.equalToSuperview().inset(16)
        }
        selectedDivider.snp.makeConstraints {
            $0.top.equalTo(selectedSummary.snp.bottom)
            $0.leading.trailing.equalToSuperview().inset(16)
        }
        tableView.contentInset.bottom = 8
        emptyStack.snp.makeConstraints { $0.top.equalTo(tableView).offset(4); $0.leading.trailing.equalToSuperview(); $0.height.equalTo(160) }
        layoutList()
    }

    private func layoutList() {
        tableView.snp.remakeConstraints {
            $0.top.equalTo(isSelectedPage ? header.snp.bottom : selectedDivider.snp.bottom).offset(4)
            $0.leading.trailing.bottom.equalToSuperview()
        }
    }

    private func searchIconView() -> UIView {
        let container = UIView(frame: CGRect(x: 0, y: 0, width: 32, height: 36))
        let image = UIImageView(image: RoomKitResources.image(named: "roomkit_icon_search_tertiary"))
        image.frame = CGRect(x: 12, y: 11, width: 14, height: 14)
        container.addSubview(image)
        return container
    }

    private func applyTheme() {
        RoomKitThemeController.performUpdate(in: popup) {
            titleLabel.textColor = .roomKitFgPrimary
            searchInput.textColor = .roomKitFgPrimary
            searchInput.backgroundColor = .roomKitBgSurface
            searchInput.attributedPlaceholder = NSAttributedString(
                string: RoomKitResources.localizedString("roomkit.participants.search_placeholder"),
                attributes: [.foregroundColor: UIColor.roomKitFgTertiary]
            )
            selectedCountLabel.textColor = .roomKitFgSecondary
            selectedDivider.backgroundColor = .roomKitBorder
            tableView.backgroundColor = .roomKitBgSurface
            emptyLabel.textColor = .roomKitFgSecondary
            let borderColor: UIColor = searchInput.isFirstResponder ? .roomKitBorderStrong : .roomKitBorder
            searchInput.layer.borderColor = borderColor.resolvedColor(with: popup.traitCollection).cgColor
        }
    }

    @objc private func handleSearchFocusChanged() {
        applyTheme()
    }

    private func updateViews() {
        backButton.isHidden = !isSelectedPage
        cancelButton.contentEdgeInsets.left = isSelectedPage ? 34 : 16
        cancelButton.setTitle(RoomKitResources.localizedString(
            isSelectedPage ? "roomkit.common.back" : "roomkit.common.cancel"), for: .normal)
        titleLabel.text = isSelectedPage
            ? RoomKitResources.localizedFormat("roomkit.user_picker_selected_count", String(selected.count))
            : RoomKitResources.localizedString("roomkit.user_picker_pick_contacts")
        confirmButton.isHidden = isSelectedPage
        confirmButton.setTitle(
            selected.isEmpty
                ? RoomKitResources.localizedString("roomkit.common.confirm")
                : RoomKitResources.localizedFormat("roomkit.user_picker_confirm_with_count", String(selected.count)),
            for: .normal)
        searchInput.isHidden = isSelectedPage
        layoutList()
        updateSelectedSummary()
        updateList()
    }

    private func updateSelectedSummary() {
        let visible = !selected.isEmpty && !isSelectedPage
        selectedSummary.isHidden = !visible
        selectedDivider.isHidden = !visible
        selectedSummary.snp.updateConstraints { $0.height.equalTo(visible ? 52 : 0) }
        selectedCountLabel.text = RoomKitResources.localizedFormat("roomkit.user_picker_selected_count", String(selected.count))
        selectedFacesStack.setAvatars(selected, size: 28)
        selectedSummary.layoutIfNeeded()
        selectedFacesScroll.setContentOffset(
            CGPoint(x: max(0, selectedFacesScroll.contentSize.width - selectedFacesScroll.bounds.width), y: 0),
            animated: false)
    }

    private func updateList() {
        let query = searchInput.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        visibleContacts = isSelectedPage ? selected : contacts.filter {
            query.isEmpty || $0.displayName.localizedCaseInsensitiveContains(query)
        }
        tableView.reloadData()
        emptyStack.isHidden = !visibleContacts.isEmpty
        emptyLabel.text = RoomKitResources.localizedString(
            query.isEmpty ? "roomkit.user_picker_no_contacts" : "roomkit.user_picker_search_empty")
    }

    private func handleContact(_ user: RoomUser) {
        if let index = selected.firstIndex(where: { $0.userID == user.userID }) {
            selected.remove(at: index)
        } else if !isSelectedPage {
            selected.append(user)
        }
        if isSelectedPage && selected.isEmpty { isSelectedPage = false }
        updateViews()
    }

    private func contactUser(_ contact: ContactInfo) -> RoomUser {
        var user = RoomUser()
        user.userID = contact.userID
        user.userName = [contact.friendRemark, contact.nickname].compactMap { $0 }.first { !$0.isEmpty } ?? contact.userID
        user.avatarURL = contact.avatarURL ?? ""
        return user
    }

    private func cleanup() {
        isOpen = false
        cancellableSet.removeAll()
    }

    @objc private func handleCancel() {
        if isSelectedPage {
            isSelectedPage = false
            updateViews()
        } else {
            dismiss()
        }
    }

    @objc private func handleConfirm() {
        if isSelectedPage {
            isSelectedPage = false
            updateViews()
            return
        }
        onConfirm?(selected)
        dismiss()
    }

    @objc private func handleSelectedSummary() {
        searchInput.resignFirstResponder()
        isSelectedPage = true
        updateViews()
    }

    @objc private func handleSearchChanged() { updateList() }
}

extension RoomUserPicker: UITableViewDataSource, UITableViewDelegate, UITextFieldDelegate {

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { visibleContacts.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: RoomUserPickerCell.reuseIdentifier, for: indexPath)
        guard let contactCell = cell as? RoomUserPickerCell else { return cell }
        let user = visibleContacts[indexPath.row]
        contactCell.bind(user, isSelected: selected.contains { $0.userID == user.userID }, isRemoveMode: isSelectedPage)
        return contactCell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        handleContact(visibleContacts[indexPath.row])
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }
}

final class RoomUserPickerCell: UITableViewCell {

    static let reuseIdentifier = "RoomUserPickerCell"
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
        removeButton.setTitle(RoomKitResources.localizedString("roomkit.user_picker_remove"), for: .normal)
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
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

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
