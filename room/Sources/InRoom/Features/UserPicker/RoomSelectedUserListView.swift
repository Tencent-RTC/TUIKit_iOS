import AtomicXCore
import SnapKit
import UIKit

final class RoomSelectedUserListView: UIView {

    private let popup = RoomPopup()
    private let navigation = RoomNavigationBar()
    private let searchInput = UITextField()
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let emptyLabel = UILabel()

    private let members: [RoomUser]
    private let hostID: String

    private var visibleMembers: [RoomUser] = []
    private var listHeightConstraint: Constraint?
    private let listBottomSpacing = 28

    init(members: [RoomUser], hostID: String) {
        self.members = members
        self.hostID = hostID
        super.init(frame: .zero)
        popup.showsHandleBar = false
        popup.heightFraction = 1
        popup.closeOnMask = false
        popup.dragDismiss = false
        popup.panelBorderWidth = 0
        popup.panelBackgroundColor = .roomKitBgCanvas
        popup.onDismiss = { [weak self] _ in self?.removeFromSuperview() }
        setupViews()
        setupConstraints()
        setupStyles()
        setupBindings()
        updateMembers()
    }

    func show(in host: UIView) {
        popup.contentView.addSubview(self)
        snp.makeConstraints { $0.edges.equalToSuperview() }
        popup.show(in: host)
    }

    func dismiss() { popup.dismiss() }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupViews() {
        addSubview(navigation)
        addSubview(searchInput)
        addSubview(tableView)
        addSubview(emptyLabel)
    }

    private func setupConstraints() {
        searchInput.snp.makeConstraints { $0.top.equalTo(navigation.snp.bottom).offset(12); $0.leading.trailing.equalToSuperview().inset(16); $0.height.equalTo(36) }
        tableView.snp.makeConstraints {
            $0.top.equalTo(searchInput.snp.bottom).offset(12)
            $0.leading.trailing.equalToSuperview().inset(16)
            $0.bottom.lessThanOrEqualToSuperview()
            listHeightConstraint = $0.height.equalTo(0).priority(.high).constraint
        }
        emptyLabel.snp.makeConstraints { $0.top.equalTo(searchInput.snp.bottom).offset(60); $0.leading.trailing.equalToSuperview().inset(16) }
    }

    private func setupStyles() {
        backgroundColor = .roomKitBgCanvas
        searchInput.font = .systemFont(ofSize: 13)
        searchInput.textColor = .roomKitFgPrimary
        searchInput.attributedPlaceholder = NSAttributedString(
            string: RoomKitResources.localizedString("roomkit.participants.search_placeholder"),
            attributes: [.foregroundColor: UIColor.roomKitFgTertiary])
        searchInput.backgroundColor = .roomKitBgSurface
        searchInput.layer.cornerRadius = 18
        let searchContainer = UIView(frame: CGRect(x: 0, y: 0, width: 32, height: 36))
        let searchIcon = UIImageView(image: RoomKitResources.image(named: "roomkit_icon_search_tertiary"))
        searchIcon.frame = CGRect(x: 12, y: 11, width: 14, height: 14)
        searchContainer.addSubview(searchIcon)
        searchInput.leftView = searchContainer
        searchInput.leftViewMode = .always
        searchInput.returnKeyType = .done
        searchInput.delegate = self
        searchInput.addTarget(self, action: #selector(handleSearchChanged), for: .editingChanged)
        tableView.backgroundColor = .clear
        tableView.rowHeight = 60
        tableView.separatorStyle = .none
        tableView.layer.cornerRadius = 12
        tableView.layer.masksToBounds = true
        tableView.keyboardDismissMode = .onDrag
        tableView.register(RoomSelectedUserListCell.self, forCellReuseIdentifier: RoomSelectedUserListCell.reuseIdentifier)
        tableView.dataSource = self
        emptyLabel.font = .systemFont(ofSize: 13)
        emptyLabel.textColor = .roomKitFgTertiary
        emptyLabel.textAlignment = .center
        emptyLabel.text = RoomKitResources.localizedString("roomkit.selected_user_list_empty")
        emptyLabel.isHidden = true
    }

    private func setupBindings() {
        navigation.backButton.addTarget(self, action: #selector(back), for: .touchUpInside)
    }

    private func updateMembers() {
        let query = searchInput.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        visibleMembers = members.filter { query.isEmpty || $0.displayName.localizedCaseInsensitiveContains(query) }
        navigation.title = RoomKitResources.localizedFormat("roomkit.selected_user_list_title", String(members.count))
        emptyLabel.isHidden = !visibleMembers.isEmpty
        tableView.isHidden = visibleMembers.isEmpty
        tableView.reloadData()
        listHeightConstraint?.update(offset: visibleMembers.count * 60 + listBottomSpacing)
    }

    @objc private func handleSearchChanged() { updateMembers() }

    @objc private func back() { dismiss() }
}

extension RoomSelectedUserListView: UITableViewDataSource, UITextFieldDelegate {

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { visibleMembers.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: RoomSelectedUserListCell.reuseIdentifier, for: indexPath)
        guard let memberCell = cell as? RoomSelectedUserListCell else { return cell }
        let user = visibleMembers[indexPath.row]
        memberCell.bind(user, isHost: user.userID == hostID)
        return memberCell
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }
}

final class RoomSelectedUserListCell: UITableViewCell {

    static let reuseIdentifier = "RoomSelectedUserListCell"
    private let avatar = RoomAvatar()
    private let nameLabel = UILabel()
    private let hostBadge = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundColor = .roomKitBgSurface
        avatar.snp.makeConstraints { $0.size.equalTo(36) }
        nameLabel.font = .systemFont(ofSize: 15)
        nameLabel.textColor = .roomKitFgPrimary
        nameLabel.lineBreakMode = .byTruncatingTail
        hostBadge.text = RoomKitResources.localizedString("roomkit.common.host")
        hostBadge.font = .systemFont(ofSize: 10, weight: .semibold)
        hostBadge.textColor = .roomKitAccent
        hostBadge.backgroundColor = .roomKitAccentSoft
        hostBadge.textAlignment = .center
        hostBadge.layer.cornerRadius = 8
        hostBadge.layer.masksToBounds = true
        hostBadge.snp.makeConstraints { $0.width.equalTo(ceil(hostBadge.intrinsicContentSize.width) + 12); $0.height.equalTo(18) }
        let stack = UIStackView(arrangedSubviews: [avatar, nameLabel, hostBadge, UIView()])
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 12
        contentView.addSubview(stack)
        stack.snp.makeConstraints { $0.top.bottom.equalToSuperview().inset(8); $0.leading.trailing.equalToSuperview().inset(16) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func bind(_ user: RoomUser, isHost: Bool) {
        avatar.text = user.displayName
        avatar.url = user.avatarURL
        nameLabel.text = user.displayName
        hostBadge.isHidden = !isHost
    }
}
