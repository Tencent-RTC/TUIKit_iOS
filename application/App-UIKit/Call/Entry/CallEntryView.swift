import Kingfisher
import SnapKit
import TUICallKit_Swift
import UIKit

final class CallEntryView: UIView {
    var onMoreSettingsTap: (() -> Void)?
    var onStartCallTap: (() -> Void)?

    private let state = CallEntryState.shared
    private var controller: EntryContactController?
    private var selection = CallEntrySelection()
    private var callAllowed = true

    private let rootStack = UIStackView()
    private let searchBox = UIView()
    private let idInput = EntryIDTextField()
    private let clearSearchButton = UIButton(type: .system)
    private let searchButton = UIButton(type: .system)
    private let selectedSection = UIStackView()
    private let remainLabel = UILabel()
    private let chipsBox = UIView()
    private let chipsScroll = UIScrollView()
    private let chipsView = SelectedChipsView()
    private var chipsHeightConstraint: Constraint?
    private var lastChipsHeight: CGFloat = -1
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let emptyView = EntryEmptyView()
    private let bottomStack = UIStackView()
    private let paramScroll = UIScrollView()
    private let paramStack = UIStackView()
    private let mediaButton = UIButton(type: .system)
    private let captionButton = UIButton(type: .system)
    private let resolutionButton = UIButton(type: .system)
    private let callButton = UIButton(type: .system)

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupViews()
        setupBindings()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateChipsHeight()
        updateEmptyFooterWidth()
    }

    func bind(controller: EntryContactController) {
        self.controller = controller
        selection = controller.selection
        controller.onUpdate = { [weak self] in self?.reloadFromState() }
        controller.onQueryConsumed = { [weak self] in
            self?.idInput.text = ""
            self?.updateSearchAppearance()
        }
        tableView.dataSource = self
        tableView.delegate = self
        reloadFromState()
    }

    func reloadFromState() {
        guard let controller else { return }
        let selected = selection.userIDs.map(controller.contactFor)
        selectedSection.isHidden = selected.isEmpty
        chipsView.setContacts(selected) { [weak controller] in controller?.remove($0) }
        remainLabel.attributedText = remainText(CallEntryState.maxCalleeIDs - selection.userIDs.count)
        updateChipsHeight()

        tableView.reloadData()
        updateEmptyState()

        let full = controller.isFull
        searchButton.isEnabled = !full
        setPlaceholder(full ? CallAccessText.entryIDPlaceholderFull : CallAccessText.entrySearchHint)
        updateSearchAppearance()
        renderParamChips()
        syncCallButton()
    }

    func setCallButtonEnabled(_ enabled: Bool) {
        callAllowed = enabled
        syncCallButton()
    }

    private func setupViews() {
        backgroundColor = CallAccessTheme.pageBackground
        rootStack.axis = .vertical
        rootStack.spacing = 0
        addSubview(rootStack)
        rootStack.snp.makeConstraints { make in
            make.edges.equalTo(safeAreaLayoutGuide).inset(UIEdgeInsets(top: 2, left: 16, bottom: 8, right: 16))
        }

        rootStack.addArrangedSubview(makeSearchRow())
        rootStack.setCustomSpacing(10, after: rootStack.arrangedSubviews[0])
        configureSelectedSection()
        rootStack.addArrangedSubview(selectedSection)
        rootStack.setCustomSpacing(10, after: selectedSection)

        tableView.register(EntryContactCell.self, forCellReuseIdentifier: EntryContactCell.reuseID)
        tableView.rowHeight = 58
        tableView.separatorStyle = .none
        tableView.keyboardDismissMode = .interactive
        tableView.backgroundColor = .clear
        tableView.showsVerticalScrollIndicator = true
        if #available(iOS 15.0, *) {
            tableView.sectionHeaderTopPadding = 0
        }
        rootStack.addArrangedSubview(tableView)
        rootStack.setCustomSpacing(20, after: tableView)

        configureBottomBar()
        rootStack.addArrangedSubview(bottomStack)
    }

    private func makeSearchRow() -> UIView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = 10
        row.snp.makeConstraints { make in make.height.equalTo(40) }

        searchBox.backgroundColor = CallAccessTheme.fill
        searchBox.layer.cornerRadius = 10
        let icon = UIImageView(image: UIImage(named: "callaccess_icon_search"))
        icon.contentMode = .center
        idInput.font = .systemFont(ofSize: 14)
        idInput.textColor = CallAccessTheme.text
        idInput.autocorrectionType = .no
        idInput.autocapitalizationType = .none
        idInput.returnKeyType = .search
        idInput.delegate = self
        idInput.onBatchPaste = { [weak self] text in self?.controller?.addIDs(text) }
        clearSearchButton.setTitle(CallAccessText.symbolClose, for: .normal)
        clearSearchButton.titleLabel?.font = .systemFont(ofSize: 13)
        clearSearchButton.setTitleColor(.white, for: .normal)
        clearSearchButton.backgroundColor = CallAccessTheme.arrow
        clearSearchButton.layer.cornerRadius = 9
        clearSearchButton.clipsToBounds = true
        clearSearchButton.accessibilityLabel = CallAccessText.entryClearInput
        clearSearchButton.isHidden = true
        [icon, idInput, clearSearchButton].forEach(searchBox.addSubview)
        icon.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(10)
            make.centerY.equalToSuperview()
            make.size.equalTo(17)
        }
        clearSearchButton.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-10)
            make.centerY.equalToSuperview()
            make.size.equalTo(18)
        }
        idInput.snp.makeConstraints { make in
            make.leading.equalTo(icon.snp.trailing).offset(8)
            make.trailing.equalTo(clearSearchButton.snp.leading).offset(-8)
            make.top.bottom.equalToSuperview()
        }

        searchButton.setTitle(CallAccessText.entrySearch, for: .normal)
        searchButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .medium)
        searchButton.setTitleColor(.white, for: .normal)
        searchButton.layer.cornerRadius = 10
        searchButton.clipsToBounds = true
        searchButton.contentEdgeInsets = UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 16)
        searchButton.setBackgroundImage(UIColor.solidImage(CallAccessTheme.brand), for: .normal)
        searchButton.setBackgroundImage(UIColor.solidImage(CallAccessTheme.brandHover), for: .highlighted)
        searchButton.setBackgroundImage(UIColor.solidImage(CallAccessTheme.ctaDisabled), for: .disabled)
        row.addArrangedSubview(searchBox)
        row.addArrangedSubview(searchButton)
        return row
    }

    private func configureSelectedSection() {
        selectedSection.axis = .vertical
        selectedSection.spacing = 8
        let header = UIStackView()
        header.axis = .horizontal
        header.alignment = .center
        header.snp.makeConstraints { make in make.height.equalTo(22) }
        remainLabel.font = .systemFont(ofSize: 12)
        remainLabel.textColor = CallAccessTheme.text2
        let clear = UIButton(type: .system)
        clear.setTitle(CallAccessText.entryClear, for: .normal)
        clear.titleLabel?.font = .systemFont(ofSize: 12)
        clear.setTitleColor(CallAccessTheme.brand, for: .normal)
        clear.addAction(UIAction { [weak self] _ in self?.controller?.clearSelection() }, for: .touchUpInside)
        header.addArrangedSubview(remainLabel)
        header.addArrangedSubview(clear)
        selectedSection.addArrangedSubview(header)

        chipsBox.backgroundColor = CallAccessTheme.fill
        chipsBox.layer.cornerRadius = 12
        chipsBox.clipsToBounds = true
        chipsScroll.showsVerticalScrollIndicator = false
        chipsScroll.alwaysBounceVertical = false
        chipsBox.addSubview(chipsScroll)
        chipsScroll.snp.makeConstraints { make in
            make.edges.equalToSuperview().inset(10)
            chipsHeightConstraint = make.height.equalTo(0).constraint
        }
        chipsBox.snp.makeConstraints { make in make.height.greaterThanOrEqualTo(52) }
        chipsScroll.addSubview(chipsView)
        chipsView.snp.makeConstraints { make in
            make.edges.equalTo(chipsScroll.contentLayoutGuide)
            make.width.equalTo(chipsScroll.frameLayoutGuide)
        }
        chipsView.onContentHeightChange = { [weak self] in self?.updateChipsHeight() }
        selectedSection.addArrangedSubview(chipsBox)
    }

    private func configureBottomBar() {
        bottomStack.axis = .vertical
        bottomStack.spacing = 0

        [mediaButton, captionButton, resolutionButton].forEach { button in
            button.titleLabel?.font = .systemFont(ofSize: 12)
            button.setTitleColor(CallAccessTheme.text, for: .normal)
            button.backgroundColor = .white
            button.layer.cornerRadius = 8
            button.layer.borderWidth = 1
            button.layer.borderColor = CallAccessTheme.lineStrong.cgColor
            button.contentEdgeInsets = UIEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
            button.snp.makeConstraints { make in make.height.equalTo(28) }
        }
        mediaButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.selection.media = self.selection.media == .video ? .audio : .video
            self.renderParamChips()
        }, for: .touchUpInside)
        resolutionButton.addAction(UIAction { [weak self] _ in self?.openResolutionPicker() }, for: .touchUpInside)
        captionButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.state.captionOn.toggle()
            TUICallKit.createInstance().enableAITranscriber(enable: self.state.captionOn)
            self.renderParamChips()
        }, for: .touchUpInside)

        let settings = UIButton(type: .custom)
        settings.setImage(UIImage(named: "callaccess_icon_settings")?.withRenderingMode(.alwaysOriginal), for: .normal)
        settings.backgroundColor = .white
        settings.layer.cornerRadius = 8
        settings.layer.borderWidth = 1
        settings.layer.borderColor = CallAccessTheme.lineStrong.cgColor
        settings.accessibilityLabel = CallAccessText.entryMoreSettings
        settings.addAction(UIAction { [weak self] _ in self?.onMoreSettingsTap?() }, for: .touchUpInside)
        settings.snp.makeConstraints { make in make.size.equalTo(CGSize(width: 30, height: 28)) }

        let spacer = UIView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        spacer.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        paramStack.axis = .horizontal
        paramStack.spacing = 8
        paramStack.alignment = .center
        [mediaButton, captionButton, resolutionButton, spacer, settings].forEach(paramStack.addArrangedSubview)
        paramScroll.showsHorizontalScrollIndicator = false
        paramScroll.addSubview(paramStack)
        paramStack.snp.makeConstraints { make in
            make.top.leading.trailing.equalTo(paramScroll.contentLayoutGuide)
            make.bottom.equalTo(paramScroll.contentLayoutGuide).offset(-10)
            make.height.equalTo(28)
            make.width.greaterThanOrEqualTo(paramScroll.frameLayoutGuide)
        }
        paramScroll.snp.makeConstraints { make in make.height.equalTo(38) }
        bottomStack.addArrangedSubview(paramScroll)

        callButton.setTitle(CallAccessText.entryStartCall, for: .normal)
        callButton.setTitleColor(.white, for: .normal)
        callButton.titleLabel?.font = .systemFont(ofSize: 17, weight: .semibold)
        callButton.layer.cornerRadius = 12
        callButton.clipsToBounds = true
        callButton.setBackgroundImage(UIColor.solidImage(CallAccessTheme.brand), for: .normal)
        callButton.setBackgroundImage(UIColor.solidImage(CallAccessTheme.brandHover), for: .highlighted)
        callButton.setBackgroundImage(UIColor.solidImage(CallAccessTheme.ctaDisabled), for: .disabled)
        callButton.snp.makeConstraints { make in make.height.equalTo(50) }
        callButton.addAction(UIAction { [weak self] _ in
            guard let self, !self.selection.userIDs.isEmpty else { return }
            self.onStartCallTap?()
        }, for: .touchUpInside)
        bottomStack.addArrangedSubview(callButton)
    }

    private func setupBindings() {
        idInput.addTarget(self, action: #selector(searchTextChanged), for: .editingChanged)
        idInput.addTarget(self, action: #selector(submitSearch), for: .editingDidEndOnExit)
        searchButton.addTarget(self, action: #selector(submitSearch), for: .touchUpInside)
        clearSearchButton.addTarget(self, action: #selector(clearSearch), for: .touchUpInside)
    }

    @objc private func searchTextChanged() {
        updateSearchAppearance()
    }

    @objc private func submitSearch() {
        controller?.submitSearch(idInput.text ?? "")
    }

    @objc private func clearSearch() {
        idInput.text = ""
        controller?.clearSearch()
        updateSearchAppearance()
        idInput.becomeFirstResponder()
    }

    private func setPlaceholder(_ text: String) {
        idInput.attributedPlaceholder = NSAttributedString(
            string: text,
            attributes: [.foregroundColor: CallAccessTheme.text3, .font: UIFont.systemFont(ofSize: 14)]
        )
    }

    private func updateSearchAppearance() {
        let typed = idInput.text?.isEmpty == false
        clearSearchButton.isHidden = !typed
        let active = idInput.isFirstResponder || typed
        searchBox.backgroundColor = active ? .white : CallAccessTheme.fill
        searchBox.layer.borderWidth = active ? 1.5 : 0
        searchBox.layer.borderColor = active ? CallAccessTheme.brand.cgColor : nil
    }

    private func renderParamChips() {
        let isVideo = selection.media == .video
        mediaButton.setTitle(
            String(format: CallAccessText.entryChipFormat, isVideo ? CallAccessText.entryVideoCall : CallAccessText.entryAudioCall),
            for: .normal
        )
        captionButton.setTitle(
            String(format: CallAccessText.entryCaptionFormat, state.captionOn ? CallAccessText.entryOn : CallAccessText.entryOff),
            for: .normal
        )
        captionButton.setTitleColor(state.captionOn ? CallAccessTheme.brand : CallAccessTheme.text, for: .normal)
        captionButton.layer.borderColor = (state.captionOn ? CallAccessTheme.brand : CallAccessTheme.lineStrong).cgColor
        resolutionButton.isHidden = !isVideo
        resolutionButton.setTitle(String(format: CallAccessText.entryChipFormat, selection.resolution.displayName), for: .normal)
    }

    private func openResolutionPicker() {
        guard let host = window else { return }
        endEditing(true)
        let sheet = CallAccessSheet(title: CallAccessText.entryResolution)
        let stack = UIStackView()
        stack.axis = .vertical
        let options = CallEntryState.Resolution.allCases
        for (index, option) in options.enumerated() {
            let row = CallAccessRowFactory.optionRow(
                title: option.displayName,
                isSelected: option == selection.resolution,
                showsSeparator: index < options.count - 1
            ) { [weak self, weak sheet] in
                self?.selection.resolution = option
                self?.renderParamChips()
                sheet?.dismiss()
            }
            stack.addArrangedSubview(row)
        }
        sheet.setContent(stack)
        sheet.present(in: host)
    }

    private func remainText(_ remain: Int) -> NSAttributedString {
        let number = String(max(0, remain))
        let text = String(format: CallAccessText.entryRemainFormat, number)
        let attributed = NSMutableAttributedString(
            string: text,
            attributes: [.font: UIFont.systemFont(ofSize: 12), .foregroundColor: CallAccessTheme.text2]
        )
        if let range = text.range(of: number) {
            attributed.addAttributes(
                [.foregroundColor: CallAccessTheme.brand, .font: UIFont.systemFont(ofSize: 12, weight: .semibold)],
                range: NSRange(range, in: text)
            )
        }
        return attributed
    }

    private func updateChipsHeight() {
        chipsView.setNeedsLayout()
        chipsView.layoutIfNeeded()
        let height = min(chipsView.contentHeight, 192)
        if lastChipsHeight != height {
            lastChipsHeight = height
            chipsHeightConstraint?.update(offset: height)
        }
    }

    private func updateEmptyState() {
        guard let controller else { return }
        let contacts = controller.visibleContacts
        if !contacts.isEmpty {
            tableView.tableFooterView = UIView()
            return
        }
        switch controller.resultMode {
        case .friendResults:
            emptyView.configure(
                title: CallAccessText.entryEmptyResults,
                subtitle: CallAccessText.entryEmptyResultsSub,
                action: nil,
                showsIcon: true
            )
        case .remoteID:
            tableView.tableFooterView = UIView()
            return
        case .friends:
            switch controller.loadState {
            case .loading:
                emptyView.configure(title: CallAccessText.entryLoading, subtitle: nil, action: nil, showsIcon: false)
            case .failed:
                emptyView.configure(
                    title: CallAccessText.entryLoadFailed,
                    subtitle: nil,
                    action: CallAccessText.entryRetry,
                    showsIcon: true
                ) { [weak controller] in controller?.reload() }
            case .ready:
                emptyView.configure(
                    title: CallAccessText.entryEmptyFriends,
                    subtitle: CallAccessText.entryEmptyFriendsSub,
                    action: nil,
                    showsIcon: true
                )
            }
        }
        emptyView.frame.size = CGSize(width: max(0, tableView.bounds.width), height: 190)
        tableView.tableFooterView = emptyView
    }

    private func updateEmptyFooterWidth() {
        guard tableView.tableFooterView === emptyView, tableView.bounds.width > 0 else { return }
        if abs(emptyView.frame.width - tableView.bounds.width) > 0.5 {
            emptyView.frame.size.width = tableView.bounds.width
            tableView.tableFooterView = emptyView
        }
    }

    private func syncCallButton() {
        callButton.isEnabled = callAllowed && !selection.userIDs.isEmpty
    }
}

extension CallEntryView: UITextFieldDelegate {
    func textFieldDidBeginEditing(_ textField: UITextField) {
        updateSearchAppearance()
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        updateSearchAppearance()
    }

    func textField(
        _ textField: UITextField,
        shouldChangeCharactersIn range: NSRange,
        replacementString string: String
    ) -> Bool {
        if textField.markedTextRange != nil {
            return true
        }
        let current = textField.text ?? ""
        guard let swiftRange = Range(range, in: current) else { return false }
        return current.replacingCharacters(in: swiftRange, with: string).count <= 32
    }
}

extension CallEntryView: UITableViewDataSource, UITableViewDelegate {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        controller?.visibleContacts.count ?? 0
    }

    func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        24
    }

    func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        let header = EntrySectionHeaderView()
        let count = controller?.visibleContacts.count ?? 0
        let isResult = controller?.resultMode != .friends
        header.configure(
            title: isResult ? CallAccessText.entrySearchResults : CallAccessText.entryFriends,
            count: isResult && count > 0 ? String(format: CallAccessText.entryMatchCount, String(count)) : nil
        )
        return header
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: EntryContactCell.reuseID, for: indexPath) as! EntryContactCell
        if let controller, let contact = controller.visibleContacts[safe: indexPath.row] {
            let isRemote = controller.resultMode == .remoteID
            cell.configure(
                contact,
                selected: controller.isSelected(contact.userID),
                isRemote: isRemote,
                added: isRemote && controller.isSelected(contact.userID),
                isFirst: indexPath.row == 0,
                isLast: indexPath.row == controller.visibleContacts.count - 1
            )
        }
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: false)
        guard let controller, let contact = controller.visibleContacts[safe: indexPath.row] else { return }
        if controller.resultMode == .remoteID {
            controller.addRemote(contact)
        } else {
            controller.toggle(contact)
        }
    }
}

private final class EntrySectionHeaderView: UIView {
    private let titleLabel = UILabel()
    private let countLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        titleLabel.font = .systemFont(ofSize: 12)
        titleLabel.textColor = CallAccessTheme.text2
        countLabel.font = .systemFont(ofSize: 12)
        countLabel.textColor = CallAccessTheme.text2
        addSubview(titleLabel)
        addSubview(countLabel)
        titleLabel.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(2)
            make.centerY.equalToSuperview()
        }
        countLabel.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-2)
            make.centerY.equalToSuperview()
            make.leading.greaterThanOrEqualTo(titleLabel.snp.trailing).offset(12)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(title: String, count: String?) {
        titleLabel.text = title
        countLabel.text = count
        countLabel.isHidden = count == nil
    }
}

private final class EntryEmptyView: UIView {
    private let icon = UIImageView(image: UIImage(named: "callaccess_icon_empty_person"))
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let actionButton = UIButton(type: .system)
    private var onAction: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        let stack = UIStackView(arrangedSubviews: [icon, titleLabel, subtitleLabel, actionButton])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 6
        stack.setCustomSpacing(10, after: icon)
        stack.setCustomSpacing(12, after: subtitleLabel)
        icon.contentMode = .center
        icon.snp.makeConstraints { make in make.size.equalTo(34) }
        titleLabel.font = .systemFont(ofSize: 14)
        titleLabel.textColor = CallAccessTheme.text2
        titleLabel.textAlignment = .center
        subtitleLabel.font = .systemFont(ofSize: 12)
        subtitleLabel.textColor = CallAccessTheme.text3
        subtitleLabel.textAlignment = .center
        subtitleLabel.numberOfLines = 0
        actionButton.titleLabel?.font = .systemFont(ofSize: 13)
        actionButton.setTitleColor(CallAccessTheme.brand, for: .normal)
        actionButton.addAction(UIAction { [weak self] _ in self?.onAction?() }, for: .touchUpInside)
        addSubview(stack)
        stack.snp.makeConstraints { make in
            make.centerY.equalToSuperview()
            make.leading.trailing.equalToSuperview().inset(24)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(title: String, subtitle: String?, action: String?, showsIcon: Bool, onAction: (() -> Void)? = nil) {
        titleLabel.text = title
        subtitleLabel.text = subtitle
        subtitleLabel.isHidden = subtitle == nil
        actionButton.setTitle(action, for: .normal)
        actionButton.isHidden = action == nil
        icon.isHidden = !showsIcon
        self.onAction = onAction
    }
}

private final class EntryTagLabel: UILabel {
    private let insets = UIEdgeInsets(top: 1, left: 7, bottom: 1, right: 7)

    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.inset(by: insets))
    }

    override var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        return CGSize(width: size.width + insets.left + insets.right, height: 18)
    }
}

private final class EntryContactCell: UITableViewCell {
    static let reuseID = "EntryContactCell"
    private let avatar = UIImageView()
    private let nameLabel = UILabel()
    private let idLabel = UILabel()
    private let friendLabel = EntryTagLabel()
    private let checkView = UIView()
    private let checkIcon = UIImageView(image: UIImage(named: "callaccess_icon_check"))
    private let actionLabel = UILabel()
    private let accessoryStack = UIStackView()
    private let separator = UIView()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundColor = .clear
        contentView.backgroundColor = .white
        contentView.clipsToBounds = true
        avatar.layer.cornerRadius = 19
        avatar.clipsToBounds = true
        avatar.contentMode = .scaleAspectFill
        avatar.backgroundColor = CallAccessTheme.pageBackground
        nameLabel.font = .systemFont(ofSize: 15)
        nameLabel.textColor = CallAccessTheme.text
        idLabel.font = .systemFont(ofSize: 12)
        idLabel.textColor = CallAccessTheme.text2
        friendLabel.text = CallAccessText.entryFriendTag
        friendLabel.font = .systemFont(ofSize: 10)
        friendLabel.textColor = CallAccessTheme.brand
        friendLabel.backgroundColor = CallAccessTheme.brandSoft
        friendLabel.textAlignment = .center
        friendLabel.layer.cornerRadius = 9
        friendLabel.clipsToBounds = true
        checkView.layer.cornerRadius = 10
        checkView.layer.borderWidth = 1.5
        checkView.clipsToBounds = true
        checkIcon.contentMode = .center
        actionLabel.textAlignment = .center
        separator.backgroundColor = CallAccessTheme.line

        let infoStack = UIStackView(arrangedSubviews: [nameLabel, idLabel])
        infoStack.axis = .vertical
        infoStack.spacing = 2
        nameLabel.snp.makeConstraints { make in make.height.equalTo(20) }
        idLabel.snp.makeConstraints { make in make.height.equalTo(16) }
        accessoryStack.axis = .horizontal
        accessoryStack.spacing = 10
        accessoryStack.alignment = .center
        [friendLabel, checkView, actionLabel].forEach(accessoryStack.addArrangedSubview)
        checkView.addSubview(checkIcon)
        checkIcon.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.size.equalTo(12)
        }
        [avatar, infoStack, accessoryStack, separator].forEach(contentView.addSubview)
        avatar.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(12)
            make.centerY.equalToSuperview()
            make.size.equalTo(38)
        }
        accessoryStack.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-12)
            make.centerY.equalToSuperview()
        }
        checkView.snp.makeConstraints { make in make.size.equalTo(20) }
        infoStack.snp.makeConstraints { make in
            make.leading.equalTo(avatar.snp.trailing).offset(10)
            make.trailing.lessThanOrEqualTo(accessoryStack.snp.leading).offset(-10)
            make.centerY.equalToSuperview()
        }
        infoStack.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        separator.snp.makeConstraints { make in
            make.top.leading.trailing.equalToSuperview()
            make.height.equalTo(CallAccessTheme.hairline)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func prepareForReuse() {
        super.prepareForReuse()
        avatar.kf.cancelDownloadTask()
        avatar.image = entryDefaultAvatar
    }

    func configure(
        _ contact: EntryContact,
        selected: Bool,
        isRemote: Bool,
        added: Bool,
        isFirst: Bool,
        isLast: Bool
    ) {
        nameLabel.text = contact.displayName
        idLabel.text = String(format: CallAccessText.entryUserIDFormat, contact.userID)
        friendLabel.isHidden = isRemote || !contact.isFriend
        checkView.isHidden = isRemote
        actionLabel.isHidden = !isRemote
        actionLabel.text = added ? CallAccessText.entryAdded : CallAccessText.entryAdd
        actionLabel.font = .systemFont(ofSize: added ? 13 : 14, weight: added ? .regular : .semibold)
        actionLabel.textColor = added ? CallAccessTheme.text3 : CallAccessTheme.brand
        checkIcon.isHidden = !selected
        checkView.backgroundColor = selected ? CallAccessTheme.brand : .clear
        checkView.layer.borderColor = (selected ? CallAccessTheme.brand : CallAccessTheme.arrow).cgColor
        separator.isHidden = isFirst
        var corners: CACornerMask = []
        if isFirst { corners.formUnion([.layerMinXMinYCorner, .layerMaxXMinYCorner]) }
        if isLast { corners.formUnion([.layerMinXMaxYCorner, .layerMaxXMaxYCorner]) }
        contentView.layer.maskedCorners = corners
        contentView.layer.cornerRadius = corners.isEmpty ? 0 : 12
        avatar.setEntryAvatar(contact.avatarURL)
    }
}

private final class SelectedChipsView: UIView {
    private let spacing: CGFloat = 8
    private let chipHeight: CGFloat = 32
    private(set) var contentHeight: CGFloat = 0
    var onContentHeightChange: (() -> Void)?

    func setContacts(_ contacts: [EntryContact], onRemove: @escaping (String) -> Void) {
        subviews.forEach { $0.removeFromSuperview() }
        contacts.forEach { contact in addSubview(SelectedChipView(contact: contact, onRemove: onRemove)) }
        setNeedsLayout()
        invalidateIntrinsicContentSize()
    }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: contentHeight)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0 else { return }
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rows = subviews.isEmpty ? 0 : 1
        for chip in subviews {
            let fitting = chip.systemLayoutSizeFitting(
                CGSize(width: UIView.layoutFittingCompressedSize.width, height: chipHeight),
                withHorizontalFittingPriority: .fittingSizeLevel,
                verticalFittingPriority: .required
            )
            let width = min(fitting.width, bounds.width)
            if x > 0, x + width > bounds.width {
                x = 0
                y += chipHeight + spacing
                rows += 1
            }
            chip.frame = CGRect(x: x, y: y, width: width, height: chipHeight)
            x += width + spacing
        }
        let height = subviews.isEmpty ? 0 : CGFloat(rows) * chipHeight + CGFloat(max(0, rows - 1)) * spacing
        if height != contentHeight {
            contentHeight = height
            invalidateIntrinsicContentSize()
            onContentHeightChange?()
        }
    }
}

private final class SelectedChipView: UIView {
    init(contact: EntryContact, onRemove: @escaping (String) -> Void) {
        super.init(frame: .zero)
        backgroundColor = .white
        layer.cornerRadius = 16
        clipsToBounds = true
        let avatar = UIImageView()
        avatar.layer.cornerRadius = 12
        avatar.clipsToBounds = true
        avatar.contentMode = .scaleAspectFill
        avatar.backgroundColor = CallAccessTheme.pageBackground
        avatar.setEntryAvatar(contact.avatarURL)
        let name = UILabel()
        name.text = contact.displayName
        name.font = .systemFont(ofSize: 13)
        name.textColor = CallAccessTheme.text
        name.lineBreakMode = .byTruncatingTail
        let remove = UIButton(type: .system)
        remove.setTitle(CallAccessText.symbolClose, for: .normal)
        remove.titleLabel?.font = .systemFont(ofSize: 14)
        remove.setTitleColor(CallAccessTheme.text3, for: .normal)
        remove.accessibilityLabel = String(format: CallAccessText.entryRemoveFormat, contact.displayName)
        remove.addAction(UIAction { _ in onRemove(contact.userID) }, for: .touchUpInside)
        [avatar, name, remove].forEach(addSubview)
        avatar.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(4)
            make.centerY.equalToSuperview()
            make.size.equalTo(24)
        }
        remove.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-6)
            make.centerY.equalToSuperview()
            make.size.equalTo(16)
        }
        name.snp.makeConstraints { make in
            make.leading.equalTo(avatar.snp.trailing).offset(6)
            make.trailing.equalTo(remove.snp.leading).offset(-6)
            make.centerY.equalToSuperview()
            make.width.lessThanOrEqualTo(84)
        }
        snp.makeConstraints { make in make.height.equalTo(32) }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

private final class EntryIDTextField: UITextField {
    var onBatchPaste: ((String) -> Void)?

    override func paste(_ sender: Any?) {
        let text = UIPasteboard.general.string ?? ""
        if CallEntryState.containsSeparator(text) {
            onBatchPaste?(text)
            return
        }
        super.paste(sender)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

private let entryDefaultAvatar = UIImage(named: "callaccess_default_avatar")

private extension UIImageView {
    func setEntryAvatar(_ urlString: String?) {
        guard let urlString, !urlString.isEmpty, let url = URL(string: urlString) else {
            kf.cancelDownloadTask()
            image = entryDefaultAvatar
            return
        }
        kf.setImage(with: url, placeholder: entryDefaultAvatar)
    }
}
