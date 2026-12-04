import AtomicXCore
import Combine
import SnapKit
import UIKit

final class RoomScheduleUserPicker: NSObject {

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
    }

    func show(attendees: [RoomUser], in host: UIView) {
        guard !isOpen else { return }
        isOpen = true
        selected = attendees
        isSelectedPage = false
        searchInput.text = ""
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
        popup.show(in: host)
        updateViews()
    }

    func dismiss() {
        guard isOpen else { return }
        cleanup()
        popup.dismiss()
    }

    private func setupContent() {
        cancelButton.setTitle(RoomKitResources.localizedString("roomkit.schedule_cancel"), for: .normal)
        cancelButton.setTitleColor(.roomKitFgSecondary, for: .normal)
        cancelButton.titleLabel?.font = .systemFont(ofSize: 13)
        cancelButton.contentEdgeInsets = UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 16)
        cancelButton.addTarget(self, action: #selector(handleCancel), for: .touchUpInside)
        backButton.setImage(RoomKitResources.image(named: "roomkit_icon_back"), for: .normal)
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
        searchInput.layer.borderColor = UIColor.roomKitBorder.cgColor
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
        tableView.register(RoomScheduleContactCell.self, forCellReuseIdentifier: RoomScheduleContactCell.reuseIdentifier)
        tableView.dataSource = self
        tableView.delegate = self
        let emptyArt = UIImageView(image: RoomKitResources.image(named: "roomkit_illustration_agenda_empty"))
        emptyArt.contentMode = .scaleAspectFit
        emptyArt.snp.makeConstraints { $0.size.equalTo(CGSize(width: 120, height: 96)) }
        emptyLabel.font = .systemFont(ofSize: 14)
        emptyLabel.textColor = .roomKitFgSecondary
        emptyStack.axis = .vertical
        emptyStack.alignment = .center
        emptyStack.spacing = 10
        emptyStack.addArrangedSubview(emptyArt)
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
        emptyStack.snp.makeConstraints { $0.center.equalTo(tableView) }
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

    @objc private func handleSearchFocusChanged() {
        searchInput.layer.borderColor = (searchInput.isFirstResponder ? UIColor.roomKitBorderStrong : UIColor.roomKitBorder).cgColor
    }

    private func updateViews() {
        backButton.isHidden = !isSelectedPage
        cancelButton.contentEdgeInsets.left = isSelectedPage ? 34 : 16
        cancelButton.setTitle(RoomKitResources.localizedString(
            isSelectedPage ? "roomkit.pre_room_back" : "roomkit.schedule_cancel"), for: .normal)
        titleLabel.text = isSelectedPage
            ? RoomKitResources.localizedFormat("roomkit.schedule_selected_count", String(selected.count))
            : RoomKitResources.localizedString("roomkit.schedule_pick_contacts")
        confirmButton.isHidden = isSelectedPage
        confirmButton.setTitle(
            selected.isEmpty
                ? RoomKitResources.localizedString("roomkit.schedule_done")
                : RoomKitResources.localizedFormat("roomkit.schedule_confirm_with_count", String(selected.count)),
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
        selectedCountLabel.text = RoomKitResources.localizedFormat("roomkit.schedule_selected_count", String(selected.count))
        selectedFacesStack.arrangedSubviews.forEach {
            selectedFacesStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        selected.forEach { user in
            let avatar = RoomAvatar()
            avatar.text = user.displayName
            avatar.url = user.avatarURL
            avatar.snp.makeConstraints { $0.size.equalTo(28) }
            selectedFacesStack.addArrangedSubview(avatar)
        }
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
            query.isEmpty ? "roomkit.schedule_no_contacts" : "roomkit.schedule_attendee_empty")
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

extension RoomScheduleUserPicker: UITableViewDataSource, UITableViewDelegate, UITextFieldDelegate {

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { visibleContacts.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: RoomScheduleContactCell.reuseIdentifier, for: indexPath)
        guard let contactCell = cell as? RoomScheduleContactCell else { return cell }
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
