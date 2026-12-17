import UIKit
import SnapKit
import Combine
import AtomicXCore

public final class TranscriptListView: UIView {

    private let roomID: String
    private let searchInput = UITextField()
    private let tableView = UITableView(frame: .zero, style: .plain)
    private let emptyView = UIView()
    private let emptyText = UILabel()
    private let emptyImage = UIImageView()
    private let emptyStack = UIStackView()
    private let toolbar = UIStackView()
    private let root = UIStackView()
    private let jumpButton = UIButton(type: .custom)
    private lazy var copyButton = makeToolbarButton("roomkit_icon_copy")
    private lazy var settingsButton = makeToolbarButton("roomkit_icon_settings")
    private var storeCancellables = Set<AnyCancellable>()
    private var messages: [TranscriberMessage] = []
    private var displayedMessages: [TranscriberMessage] = []
    private var searchWords = ""

    public init(roomID: String) {
        self.roomID = roomID
        super.init(frame: .zero)
        setupViews()
        setupConstraints()
        setupStyles()
        setupBindings()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { applyTheme() }
    }

    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        guard previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle else { return }
        applyTheme()
    }

    func prepareForReuse() {
        storeCancellables.removeAll()
    }

    private func setupViews() {
        let titleLabel = UILabel()
        titleLabel.text = RoomKitResources.localizedString("roomkit_caption_entry")
        titleLabel.textColor = .roomKitFgPrimary
        titleLabel.font = .systemFont(ofSize: 15, weight: .bold)
        let header = UIStackView(arrangedSubviews: [titleLabel])
        header.layoutMargins = UIEdgeInsets(top: 4, left: 16, bottom: 12, right: 16)
        header.isLayoutMarginsRelativeArrangement = true

        let searchIcon = UIImageView(
            frame: CGRect(x: 12, y: 9, width: 14, height: 14)
        )
        searchIcon.image = RoomKitResources.image(named:"roomkit_icon_search")?.withRenderingMode(.alwaysTemplate)
        searchIcon.tintColor = .roomKitFgTertiary
        searchIcon.contentMode = .scaleAspectFit
        let searchIconContainer = UIView(frame: CGRect(x: 0, y: 0, width: 32, height: 32))
        searchIconContainer.isUserInteractionEnabled = false
        searchIconContainer.addSubview(searchIcon)
        searchInput.leftView = searchIconContainer
        searchInput.leftViewMode = .always
        toolbar.addArrangedSubview(searchInput)
        toolbar.addArrangedSubview(copyButton)
        toolbar.addArrangedSubview(settingsButton)
        toolbar.axis = .horizontal
        toolbar.alignment = .center
        toolbar.spacing = 4
        toolbar.setCustomSpacing(0, after: copyButton)
        toolbar.layoutMargins = UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 10)
        toolbar.isLayoutMarginsRelativeArrangement = true

        emptyImage.image = RoomKitResources.image(named:"roomkit_icon_caption")?.withRenderingMode(.alwaysTemplate)
        emptyImage.tintColor = .roomKitFgTertiary
        emptyImage.contentMode = .scaleAspectFit
        emptyImage.alpha = 0.5
        emptyText.text = RoomKitResources.localizedString("roomkit_transcription_empty_hint")
        emptyText.textColor = .roomKitFgTertiary
        emptyText.font = .systemFont(ofSize: 11)
        emptyText.textAlignment = .center
        emptyText.numberOfLines = 0
        emptyStack.addArrangedSubview(emptyImage)
        emptyStack.addArrangedSubview(emptyText)
        emptyStack.axis = .vertical
        emptyStack.spacing = 8
        emptyStack.alignment = .center
        emptyView.addSubview(emptyStack)

        tableView.register(TranscriptCell.self, forCellReuseIdentifier: "TranscriptCell")
        jumpButton.setImage(RoomKitResources.image(named: "roomkit_icon_collapse")?.withRenderingMode(.alwaysTemplate), for: .normal)
        jumpButton.imageView?.contentMode = .scaleAspectFit
        jumpButton.tintColor = .roomKitFgIcon

        root.addArrangedSubview(header)
        root.addArrangedSubview(toolbar)
        root.addArrangedSubview(tableView)
        root.axis = .vertical
        addSubview(root)
        addSubview(emptyView)
        addSubview(jumpButton)
    }

    private func setupConstraints() {
        toolbar.snp.makeConstraints { $0.height.equalTo(44) }
        searchInput.snp.makeConstraints { $0.height.equalTo(32) }
        copyButton.snp.makeConstraints { $0.size.equalTo(32) }
        settingsButton.snp.makeConstraints { $0.size.equalTo(32) }
        copyButton.imageView?.snp.makeConstraints { $0.size.equalTo(16) }
        settingsButton.imageView?.snp.makeConstraints { $0.size.equalTo(16) }
        emptyStack.snp.makeConstraints { $0.center.equalToSuperview() }
        emptyImage.snp.makeConstraints { $0.size.equalTo(26) }
        jumpButton.imageView?.snp.makeConstraints { $0.size.equalTo(14) }
        root.snp.makeConstraints { $0.edges.equalToSuperview() }
        emptyView.snp.makeConstraints {
            $0.edges.equalTo(tableView)
        }
        jumpButton.snp.makeConstraints {
            $0.trailing.equalToSuperview().offset(-16)
            $0.bottom.equalToSuperview().offset(-20)
            $0.size.equalTo(28)
        }
    }

    private func setupStyles() {
        backgroundColor = .roomKitBgSurface
        searchInput.font = .systemFont(ofSize: 11)
        searchInput.textColor = .roomKitFgPrimary
        searchInput.attributedPlaceholder = NSAttributedString(
            string: RoomKitResources.localizedString("roomkit_caption_search_native"),
            attributes: [
                .font: UIFont.systemFont(ofSize: 11),
                .foregroundColor: UIColor.roomKitFgTertiary,
            ]
        )
        searchInput.backgroundColor = .roomKitBgSurface
        searchInput.layer.cornerRadius = 16
        searchInput.layer.borderWidth = 1
        searchInput.tintColor = .roomKitAccent
        searchInput.inputAccessoryView = makeKeyboardToolbar()
        tableView.backgroundColor = .clear
        tableView.separatorStyle = .none
        tableView.scrollsToTop = false
        tableView.contentInset = UIEdgeInsets(top: 8, left: 0, bottom: 4, right: 0)
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 96
        tableView.keyboardDismissMode = .onDrag
        jumpButton.backgroundColor = .roomKitBgSurface
        jumpButton.layer.cornerRadius = 14
        jumpButton.layer.borderWidth = 1
        jumpButton.layer.shadowOpacity = 1
        jumpButton.layer.shadowRadius = 4
        jumpButton.layer.shadowOffset = CGSize(width: 0, height: 2)
        emptyView.backgroundColor = .roomKitBgSurface
        emptyView.isHidden = true
        jumpButton.isHidden = true
        applyTheme()
    }

    @objc private func applyTheme() {
        RoomKitThemeController.performUpdate(in: self) {
            searchInput.attributedPlaceholder = NSAttributedString(
                string: RoomKitResources.localizedString("roomkit_caption_search_native"),
                attributes: [
                    .font: UIFont.systemFont(ofSize: 11),
                    .foregroundColor: UIColor.roomKitFgTertiary,
                ]
            )
            searchInput.layer.borderColor = UIColor.roomKitBorder.resolvedColor(with: traitCollection).cgColor
            jumpButton.layer.borderColor = UIColor.roomKitBorder.resolvedColor(with: traitCollection).cgColor
            jumpButton.layer.shadowColor = UIColor.roomKitTranscriptJumpShadow.resolvedColor(with: traitCollection).cgColor
            updateEmptyText()
            updateVisibleCells()
        }
    }

    private func setupBindings() {
        RoomKitThemeController.bind(self) { [weak self] in self?.applyTheme() }
        tableView.dataSource = self
        tableView.delegate = self
        searchInput.addTarget(self, action: #selector(updateSearch), for: .editingChanged)
        copyButton.addTarget(self, action: #selector(copyTranscript), for: .touchUpInside)
        settingsButton.addTarget(self, action: #selector(showSettings), for: .touchUpInside)
        jumpButton.addTarget(self, action: #selector(scrollToLatest), for: .touchUpInside)
        AITranscriberStore.create(roomID: roomID).state
            .subscribe(StatePublisherSelector(keyPath: \TranscriberState.realtimeMessageList))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] messages in
                self?.messages = messages
                self?.updateMessages()
            }
            .store(in: &storeCancellables)
    }

    private func makeToolbarButton(_ icon: String) -> UIButton {
        let button = UIButton(type: .custom)
        button.setImage(RoomKitResources.image(named:icon)?.withRenderingMode(.alwaysTemplate), for: .normal)
        button.imageView?.contentMode = .scaleAspectFit
        button.tintColor = .roomKitFgSecondary
        return button
    }

    private func makeKeyboardToolbar() -> UIToolbar {
        let toolbar = UIToolbar(frame: CGRect(x: 0, y: 0, width: 0, height: 44))
        toolbar.items = [
            UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil),
            UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(dismissKeyboard)),
        ]
        return toolbar
    }

    private func updateMessages(scrollToTop: Bool = false) {
        let nextMessages = messages.filter { matches($0) }
        let hasSameStructure = nextMessages.map(\.segmentId) == displayedMessages.map(\.segmentId)
        displayedMessages = nextMessages
        let isAtBottom = tableView.contentOffset.y >= tableView.contentSize.height - tableView.bounds.height - 1
        let isEmpty = displayedMessages.isEmpty
        emptyView.isHidden = !isEmpty
        updateEmptyText()
        copyButton.accessibilityLabel = RoomKitResources.localizedString(
            searchWords.isEmpty ? "roomkit_transcription_copy_all" : "roomkit_transcription_copy_results"
        )
        if hasSameStructure {
            updateVisibleCells()
            UIView.performWithoutAnimation {
                tableView.beginUpdates()
                tableView.endUpdates()
            }
        } else {
            tableView.reloadData()
        }
        if scrollToTop, !searchWords.isEmpty, !displayedMessages.isEmpty {
            tableView.scrollToRow(at: IndexPath(row: 0, section: 0), at: .top, animated: false)
        } else if isAtBottom, searchWords.isEmpty, !displayedMessages.isEmpty {
            tableView.layoutIfNeeded()
            scrollToLatest()
        }
        tableView.layoutIfNeeded()
        updateJumpVisibility()
    }

    private func updateEmptyText() {
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.minimumLineHeight = 18.7
        paragraphStyle.maximumLineHeight = 18.7
        paragraphStyle.alignment = .center
        emptyText.attributedText = NSAttributedString(
            string: RoomKitResources.localizedString(
                searchWords.isEmpty ? "roomkit_transcription_empty_hint" : "roomkit_transcription_no_match"
            ),
            attributes: [
                .font: UIFont.systemFont(ofSize: 11),
                .foregroundColor: UIColor.roomKitFgTertiary,
                .paragraphStyle: paragraphStyle,
            ]
        )
    }

    private func updateJumpVisibility() {
        let visibleBottom = tableView.contentOffset.y + tableView.bounds.height
        let contentBottom = tableView.contentSize.height + tableView.contentInset.bottom
        let canScrollDown = !displayedMessages.isEmpty && visibleBottom < contentBottom - 1
        jumpButton.isHidden = !canScrollDown
    }

    @objc private func scrollToLatest() {
        guard !displayedMessages.isEmpty else { return }
        tableView.scrollToRow(at: IndexPath(row: displayedMessages.count - 1, section: 0), at: .bottom, animated: true)
    }

    private func updateVisibleCells() {
        for case let cell as TranscriptCell in tableView.visibleCells {
            guard let indexPath = tableView.indexPath(for: cell), indexPath.row < displayedMessages.count else { continue }
            cell.bind(message: displayedMessages[indexPath.row], roomID: roomID, highlighted: highlighted)
        }
    }

    private func matches(_ message: TranscriberMessage) -> Bool {
        guard !searchWords.isEmpty else { return true }
        return message.sourceText.range(of: searchWords, options: .caseInsensitive) != nil
            || message.translationTexts.values.contains {
                $0.range(of: searchWords, options: .caseInsensitive) != nil
            }
    }

    private func highlighted(_ text: String) -> NSAttributedString {
        let attributed = NSMutableAttributedString(string: text)
        guard !searchWords.isEmpty, !text.isEmpty else { return attributed }
        let pattern = NSRegularExpression.escapedPattern(for: searchWords)
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return attributed }
        let range = NSRange(location: 0, length: (text as NSString).length)
        regex.enumerateMatches(in: text, range: range) { match, _, _ in
            guard let match else { return }
            attributed.addAttribute(.backgroundColor, value: UIColor.roomKitAccentBorder, range: match.range)
        }
        return attributed
    }

    @objc private func updateSearch() {
        searchWords = searchInput.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        updateMessages(scrollToTop: true)
    }

    @objc private func copyTranscript() {
        let text = displayedMessages.map { message in
            let name = message.speakerUserName.isEmpty ? message.speakerUserId : message.speakerUserName
            let translationText = translatedText(message, roomID: roomID)
            let translationSuffix = translationText.isEmpty ? "" : "\n\(translationText)"
            return "[\(transcriptTime(message.timestamp))] \(name)：\(message.sourceText)\(translationSuffix)"
        }.joined(separator: "\n")
        UIPasteboard.general.string = text
        let key = searchWords.isEmpty ? "roomkit_transcription_copied_all" : "roomkit_transcription_copied_results"
        RoomToast.show(RoomKitResources.localizedFormat(key, "\(displayedMessages.count)"))
    }

    @objc private func showSettings() {
        let content = TranscriptSettingsView(roomID: roomID)
        let popup = RoomPopup()
        popup.onDismiss = { [weak popup] _ in
            popup?.removeFromSuperview()
        }
        popup.contentView.addSubview(content)
        content.snp.makeConstraints {
            $0.edges.equalToSuperview()
            $0.height.equalTo(UIScreen.main.bounds.height * 0.60)
        }
        popup.show(in: self)
    }

    @objc private func dismissKeyboard() {
        searchInput.resignFirstResponder()
    }

}

extension TranscriptListView: UITableViewDataSource, UITableViewDelegate {

    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        displayedMessages.count
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "TranscriptCell", for: indexPath) as! TranscriptCell
        let message = displayedMessages[indexPath.row]
        cell.bind(message: message, roomID: roomID, highlighted: highlighted)
        return cell
    }

    public func scrollViewDidScroll(_ scrollView: UIScrollView) {
        updateJumpVisibility()
    }
}

private final class TranscriptCell: UITableViewCell {

    private let avatar = RoomAvatar()
    private let name = UILabel()
    private let time = UILabel()
    private let headerStack = UIStackView()
    private let rowStack = UIStackView()
    private let bubbleView = UIView()
    private let source = UILabel()
    private let sourceLoading = RoomLoadingDotsView()
    private let translation = UILabel()
    private let translationLoading = RoomLoadingDotsView()
    private let translationContainer = UIStackView()
    private let translationDivider = UIView()
    private let contentStack = UIStackView()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        setupViews()
        setupConstraints()
        setupStyles()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        bubbleView.applyRoomKitCornerRadii(topLeft: 4, topRight: 12, bottomLeft: 12, bottomRight: 12)
    }

    func bind(
        message: TranscriberMessage,
        roomID: String,
        highlighted: (String) -> NSAttributedString
    ) {
        avatar.text = message.speakerUserName.isEmpty ? message.speakerUserId : message.speakerUserName
        name.text = avatar.text
        time.text = transcriptTime(message.timestamp)
        let isTranscribing = !message.isCompleted
        source.attributedText = formattedText(source, text: message.sourceText, lineHeight: 20.15, highlighted: highlighted)
        sourceLoading.isHidden = !isTranscribing
        let translationText = translatedText(message, roomID: roomID)
        let showTranslation = !translationText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        translationDivider.isHidden = !showTranslation
        translationContainer.isHidden = !showTranslation
        translation.attributedText = formattedText(translation, text: translationText, lineHeight: 16.5, highlighted: highlighted)
        translationLoading.isHidden = !showTranslation || !isTranscribing
    }

    private func formattedText(
        _ label: UILabel,
        text: String,
        lineHeight: CGFloat,
        highlighted: (String) -> NSAttributedString
    ) -> NSAttributedString {
        let mutableText = NSMutableAttributedString(attributedString: highlighted(text))
        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.minimumLineHeight = lineHeight
        paragraphStyle.maximumLineHeight = lineHeight
        paragraphStyle.lineBreakMode = label.lineBreakMode
        let range = NSRange(location: 0, length: mutableText.length)
        mutableText.addAttributes([
            .font: label.font as Any,
            .foregroundColor: label.textColor as Any,
            .paragraphStyle: paragraphStyle,
        ], range: range)
        return mutableText
    }

    private func setupViews() {
        headerStack.addArrangedSubview(name)
        headerStack.addArrangedSubview(time)
        headerStack.addArrangedSubview(UIView())
        headerStack.axis = .horizontal
        headerStack.spacing = 8
        headerStack.alignment = .firstBaseline

        let sourceSpacer = UIView()
        sourceSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        sourceSpacer.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let sourceStack = UIStackView(arrangedSubviews: [source, sourceLoading, sourceSpacer])
        sourceStack.axis = .horizontal
        sourceStack.alignment = .bottom
        sourceStack.spacing = 4
        let translationSpacer = UIView()
        translationSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        translationSpacer.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        translationContainer.addArrangedSubview(translation)
        translationContainer.addArrangedSubview(translationLoading)
        translationContainer.addArrangedSubview(translationSpacer)
        translationContainer.axis = .horizontal
        translationContainer.alignment = .bottom
        translationContainer.spacing = 4
        translationDivider.backgroundColor = .roomKitBorder
        contentStack.addArrangedSubview(sourceStack)
        contentStack.addArrangedSubview(translationDivider)
        contentStack.addArrangedSubview(translationContainer)
        contentStack.axis = .vertical
        contentStack.spacing = 5
        bubbleView.addSubview(contentStack)

        rowStack.axis = .vertical
        rowStack.spacing = 4
        rowStack.addArrangedSubview(headerStack)
        rowStack.addArrangedSubview(bubbleView)
        contentView.addSubview(avatar)
        contentView.addSubview(rowStack)
    }

    private func setupConstraints() {
        sourceLoading.snp.makeConstraints { $0.height.equalTo(15) }
        translationLoading.snp.makeConstraints { $0.height.equalTo(13) }
        translationDivider.snp.makeConstraints { $0.height.equalTo(1) }
        contentStack.snp.makeConstraints { $0.edges.equalToSuperview().inset(UIEdgeInsets(top: 8, left: 12, bottom: 8, right: 12)) }
        avatar.snp.makeConstraints {
            $0.leading.equalToSuperview().offset(16)
            $0.top.equalToSuperview().offset(2)
            $0.size.equalTo(24)
        }
        rowStack.snp.makeConstraints {
            $0.leading.equalToSuperview().offset(48)
            $0.trailing.equalToSuperview().offset(-16)
            $0.bottom.equalToSuperview().offset(-10)
            $0.top.equalToSuperview()
        }
    }

    private func setupStyles() {
        selectionStyle = .none
        backgroundColor = .clear
        name.textColor = .roomKitFgPrimary
        name.font = .systemFont(ofSize: 11, weight: .semibold)
        time.textColor = .roomKitFgTertiary
        time.font = .systemFont(ofSize: 11)
        source.font = .systemFont(ofSize: 13)
        source.textColor = .roomKitFgPrimary
        source.numberOfLines = 0
        translation.font = .systemFont(ofSize: 11)
        translation.textColor = .roomKitFgSecondary
        translation.numberOfLines = 0
        bubbleView.backgroundColor = .roomKitBgHover
        sourceLoading.setDotColor(.roomKitFgTertiary)
        translationLoading.setDotColor(.roomKitFgTertiary)
    }
}

private func transcriptTime(_ timestamp: Int64) -> String {
    let formatter = DateFormatter()
    formatter.dateFormat = "HH:mm"
    return formatter.string(from: Date(timeIntervalSince1970: TimeInterval(timestamp) / 1000))
}
