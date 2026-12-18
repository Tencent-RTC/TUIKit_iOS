import Foundation
import UIKit
import Combine
import Kingfisher
import SnapKit
import AtomicXCore

final class MessageReadReceiptViewController: UIViewController, SystemNavigationBarPage {
    fileprivate static let backIconPointSize: CGFloat = 18

    fileprivate static let contentHorizontalInset: CGFloat = 0

    fileprivate static let dividerHeight: CGFloat = 0.5

    fileprivate static let contentTopInset: CGFloat = 0

    fileprivate static let tabSpacing: CGFloat = 0

    fileprivate static let tabHeight: CGFloat = 48

    fileprivate static let tabIndicatorSize = CGSize(width: 32, height: 3)

    fileprivate static let tabVerticalPadding = CGFloat(SpacingScheme.smallSpacing)

    fileprivate static let tabHorizontalPadding = CGFloat(SpacingScheme.iconIconSpacing)

    fileprivate static let tabCornerRadius: CGFloat = 0

    fileprivate static let listTopSpacing: CGFloat = 0

    fileprivate static let rowAvatarSize = MetricsScheme.contactAvatar

    fileprivate static let rowNameSpacing = CGFloat(SpacingScheme.iconIconSpacing)

    fileprivate static let rowHorizontalInset = MetricsScheme.screenPaddingH

    fileprivate static let rowVerticalInset = CGFloat(SpacingScheme.smallSpacing)

    fileprivate static let receiptMemberPageCount = 20

    fileprivate static let previewInset = MetricsScheme.screenPaddingH

    fileprivate static let previewLineSpacing = MetricsScheme.groupGap

    fileprivate static let previewBottomGap = MetricsScheme.groupGap

    fileprivate static let previewContentLineHeightMultiple: CGFloat = 1.5

    fileprivate static let previewContentMaxLines = 3

    // Inline emoji matches the message-list text emoji (MetricsScheme.inlineEmojiSize, trimmed, inside the 24pt line box).
    fileprivate static let previewInlineEmojiSize: CGFloat = MetricsScheme.inlineEmojiSize

    fileprivate static let previewMediaLongSide: CGFloat = 120

    fileprivate static let previewMediaMinShortSide: CGFloat = 48

    fileprivate static let previewMediaCornerRadius = MetricsScheme.chatBubbleRadius

    fileprivate static let previewPlayIconSize: CGFloat = 32

    fileprivate static let previewFileIconSize: CGFloat = 40

    fileprivate static let previewFileSpacing = CGFloat(SpacingScheme.iconIconSpacing)

    fileprivate static let previewFileTextSpacing: CGFloat = 2

    fileprivate static let loadMoreThresholdRows = 5

    private let message: MessageInfo

    private let actionStore: MessageActionStore

    private let onUserClick: ((String) -> Void)?

    private var cancellables = Set<AnyCancellable>()

    private let dividerView = UIView()

    private let previewContainer = UIView()

    private let previewTimeLabel = UILabel()

    private let previewContentLabel = UILabel()

    private let tabStack = UIStackView()

    private let readTabButton = UIButton(type: .system)

    private let unreadTabButton = UIButton(type: .system)

    private let tabIndicator = UIView()

    private let tabDividerView = UIView()

    private let tableView = UITableView()

    private var readMembers: [GroupMember] = []

    private var unreadMembers: [GroupMember] = []

    private var hasMoreReadMembers = false

    private var hasMoreUnreadMembers = false

    private var isLoadingMoreRead = false

    private var isLoadingMoreUnread = false

    private var selectedReadTab: Bool

    private var displayedMembers: [GroupMember] {
        selectedReadTab ? readMembers : unreadMembers
    }

    init(message: MessageInfo,
         actionStore: MessageActionStore,
         onUserClick: ((String) -> Void)? = nil) {
        self.message = message
        self.actionStore = actionStore
        self.onUserClick = onUserClick
        self.selectedReadTab = (message.readReceiptInfo?.readCount ?? 0) > 0
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = LocalizedChatString("MessageReadDetail")
        view.backgroundColor = TUIChatKitTheme.colors.bgColorDefault
        setupNavigationBar()
        setupMessagePreview()
        setupTabRow()
        setupTableView()
        subscribeState()
        loadInitialData()
        refreshTabState()
    }

    private func setupNavigationBar() {
        // Same token as the other secondary pages' title bar (CustomNavigationBarViewController
        // uses bgColorTopBar); opaque so the status bar area matches the bar.
        let colors = TUIChatKitTheme.colors
        let appearance = UINavigationBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = colors.bgColorTopBar
        appearance.shadowColor = .clear
        appearance.titleTextAttributes = [
            .foregroundColor: colors.textColorPrimary,
            .font: FontScheme.fontNavTitle
        ]
        navigationItem.standardAppearance = appearance
        navigationItem.scrollEdgeAppearance = appearance
        navigationItem.compactAppearance = appearance
        navigationItem.leftBarButtonItem = BackBarButtonFactory.makeBackBarButtonItem(
            target: self,
            action: #selector(handleClose),
            tintColor: TUIChatKitTheme.colors.textColorPrimary
        )
    }

    private func setupMessagePreview() {
        dividerView.backgroundColor = TUIChatKitTheme.colors.strokeColorSecondary
        view.addSubview(dividerView)
        dividerView.snp.makeConstraints { make in
            make.top.equalTo(view.safeAreaLayoutGuide)
            make.leading.trailing.equalToSuperview()
            make.height.equalTo(Self.dividerHeight)
        }

        previewContainer.backgroundColor = TUIChatKitTheme.colors.listColorDefault
        view.addSubview(previewContainer)
        previewContainer.snp.makeConstraints { make in
            make.top.equalTo(dividerView.snp.bottom)
            make.leading.trailing.equalToSuperview()
        }

        previewTimeLabel.font = FontScheme.fontTip
        previewTimeLabel.textColor = TUIChatKitTheme.colors.textColorSummary
        previewTimeLabel.textAlignment = .natural
        previewTimeLabel.text = Self.previewTimeText(for: message)

        let stack = UIStackView(arrangedSubviews: [previewTimeLabel, makePreviewContentView()])
        stack.axis = .vertical
        stack.alignment = .fill
        stack.spacing = Self.previewLineSpacing
        previewTimeLabel.isHidden = previewTimeLabel.text?.isEmpty ?? true
        previewContainer.addSubview(stack)
        stack.snp.makeConstraints { make in
            make.edges.equalToSuperview().inset(UIEdgeInsets(
                top: Self.previewInset, left: Self.previewInset,
                bottom: Self.previewInset, right: Self.previewInset
            ))
        }
    }

    private static func previewTimeText(for message: MessageInfo) -> String? {
        guard let timestamp = message.timestamp else { return nil }
        return DateHelper.convertDateToMessageTimeStr(Date(timeIntervalSince1970: TimeInterval(timestamp)))
    }

    // 02-13: preview renders by message type (text with inline emoji / image / video / file);
    // other types keep the conversation-list abstract (e.g. "[Voice]").
    private func makePreviewContentView() -> UIView {
        switch message.messagePayload {
        case .image(let payload):
            let size = Self.previewMediaSize(width: payload.originalImageWidth, height: payload.originalImageHeight)
            return makeMediaPreview(
                size: size,
                localPaths: [payload.thumbImagePath, payload.largeImagePath, payload.originalImagePath],
                remoteURLs: [payload.thumbImageURL, payload.largeImageURL, payload.originalImageURL],
                showsPlayIcon: false
            )
        case .video(let payload):
            let size = Self.previewMediaSize(width: payload.videoSnapshotWidth, height: payload.videoSnapshotHeight)
            return makeMediaPreview(
                size: size,
                localPaths: [payload.videoSnapshotPath],
                remoteURLs: [payload.videoSnapshotURL],
                showsPlayIcon: true
            )
        case .file(let payload):
            return makeFilePreview(fileName: payload.fileName ?? "", fileSize: payload.fileSize)
        default:
            previewContentLabel.numberOfLines = Self.previewContentMaxLines
            previewContentLabel.attributedText = Self.previewContentText(for: message)
            previewContentLabel.lineBreakMode = .byTruncatingTail
            return previewContentLabel
        }
    }

    private static func previewMediaSize(width: Int, height: Int) -> CGSize {
        let longSide = previewMediaLongSide
        guard width > 0, height > 0 else { return CGSize(width: longSide, height: longSide) }
        let ratio = CGFloat(width) / CGFloat(height)
        if ratio >= 1 {
            return CGSize(width: longSide, height: max(longSide / ratio, previewMediaMinShortSide))
        }
        return CGSize(width: max(longSide * ratio, previewMediaMinShortSide), height: longSide)
    }

    private func makeMediaPreview(size: CGSize, localPaths: [String?], remoteURLs: [String?], showsPlayIcon: Bool) -> UIView {
        let container = UIView()
        let imageView = UIImageView()
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.layer.cornerRadius = Self.previewMediaCornerRadius
        imageView.backgroundColor = TUIChatKitTheme.colors.bgColorBubbleReciprocal
        container.addSubview(imageView)
        imageView.snp.makeConstraints { make in
            make.top.bottom.leading.equalToSuperview()
            make.trailing.lessThanOrEqualToSuperview()
            make.width.equalTo(size.width)
            make.height.equalTo(size.height)
        }
        // Same source order as the message-list media cells: local file first, then remote URL via Kingfisher.
        if let path = localPaths.compactMap({ $0 }).first(where: { !$0.isEmpty && FileManager.default.fileExists(atPath: $0) }),
           let image = UIImage(contentsOfFile: path) {
            imageView.image = image
            imageView.backgroundColor = .clear
        } else if let urlString = remoteURLs.compactMap({ $0 }).first(where: { !$0.isEmpty }),
                  let url = URL(string: urlString) {
            imageView.kf.setImage(with: url)
        }
        if showsPlayIcon {
            let playIconView = UIImageView(image: AtomicXChatResources.image(named: "message_video_play_icon"))
            playIconView.contentMode = .scaleAspectFit
            imageView.addSubview(playIconView)
            playIconView.snp.makeConstraints { make in
                make.center.equalToSuperview()
                make.width.height.equalTo(Self.previewPlayIconSize)
            }
        }
        return container
    }

    private func makeFilePreview(fileName: String, fileSize: Int) -> UIView {
        let colors = TUIChatKitTheme.colors
        let container = UIView()
        let iconView = UIImageView(image: AtomicXChatResources.image(named: MessageFileContentView.fileTypeIcon(for: fileName)))
        iconView.contentMode = .scaleAspectFit

        let nameLabel = UILabel()
        nameLabel.text = fileName.isEmpty ? LocalizedChatString("MessageTypeFile") : fileName
        nameLabel.font = FontScheme.fontSubBody
        nameLabel.textColor = colors.textColorPrimary
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.numberOfLines = 1

        let sizeLabel = UILabel()
        sizeLabel.text = MessageFileContentView.formatFileSize(Int64(fileSize))
        sizeLabel.font = FontScheme.fontTip
        sizeLabel.textColor = colors.textColorSecondary

        let textStack = UIStackView(arrangedSubviews: [nameLabel, sizeLabel])
        textStack.axis = .vertical
        textStack.alignment = .fill
        textStack.spacing = Self.previewFileTextSpacing

        container.addSubview(iconView)
        container.addSubview(textStack)
        iconView.snp.makeConstraints { make in
            make.leading.top.bottom.equalToSuperview()
            make.width.height.equalTo(Self.previewFileIconSize)
        }
        textStack.snp.makeConstraints { make in
            make.leading.equalTo(iconView.snp.trailing).offset(Self.previewFileSpacing)
            make.trailing.equalToSuperview()
            make.centerY.equalTo(iconView)
        }
        return container
    }

    private static func previewContentText(for message: MessageInfo) -> NSAttributedString {
        let font = FontScheme.fontSubBody
        let textColor = TUIChatKitTheme.colors.textColorPrimary
        let lineHeight = font.pointSize * previewContentLineHeightMultiple
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = lineHeight
        paragraph.maximumLineHeight = lineHeight
        paragraph.alignment = .natural
        paragraph.lineBreakMode = .byTruncatingTail
        let baselineOffset = (lineHeight - font.lineHeight) / 4
        if case .text(let payload) = message.messagePayload, payload.text.contains("[TUIEmoji_") {
            // Reuse the message-list emoji renderer so [TUIEmoji_xxx] shows as inline images.
            // Same layout as the text bubble: trimmed emoji, fixed line box, text centered in the line.
            let source = EmojiManager.shared.createAttributedStringFromEmojiCodes(from: payload.text)
            let mutable = NSMutableAttributedString(attributedString: source)
            EmojiManager.shared.applyInlineEmojiLayout(
                to: mutable,
                font: font,
                textColor: textColor,
                emojiSize: previewInlineEmojiSize,
                lineHeight: lineHeight
            )
            mutable.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: mutable.length))
            return mutable
        }
        return NSAttributedString(
            string: MessageDisplayHelper.getMessageAbstract(message),
            attributes: [
                .font: font,
                .foregroundColor: textColor,
                .paragraphStyle: paragraph,
                .baselineOffset: baselineOffset
            ]
        )
    }

    private func setupTabRow() {
        tabStack.axis = .horizontal
        tabStack.distribution = .fillEqually
        tabStack.spacing = Self.tabSpacing
        view.addSubview(tabStack)
        tabStack.addArrangedSubview(readTabButton)
        tabStack.addArrangedSubview(unreadTabButton)
        for button in [readTabButton, unreadTabButton] {
            button.titleLabel?.font = FontScheme.fontSubBody
            button.layer.cornerRadius = Self.tabCornerRadius
            button.backgroundColor = TUIChatKitTheme.colors.listColorDefault
            button.snp.makeConstraints { make in
                make.height.equalTo(Self.tabHeight)
            }
            button.layer.masksToBounds = true
            button.contentEdgeInsets = UIEdgeInsets(
                top: Self.tabVerticalPadding,
                left: Self.tabHorizontalPadding,
                bottom: Self.tabVerticalPadding,
                right: Self.tabHorizontalPadding
            )
        }
        readTabButton.addTarget(self, action: #selector(handleReadTabTap), for: .touchUpInside)
        unreadTabButton.addTarget(self, action: #selector(handleUnreadTabTap), for: .touchUpInside)
        tabStack.snp.makeConstraints { make in
            make.top.equalTo(previewContainer.snp.bottom).offset(Self.previewBottomGap)
            make.leading.equalToSuperview().offset(Self.contentHorizontalInset)
            make.trailing.equalToSuperview().offset(-Self.contentHorizontalInset)
        }
        tabIndicator.backgroundColor = TUIChatKitTheme.colors.buttonColorPrimaryDefault
        tabIndicator.layer.cornerRadius = Self.tabIndicatorSize.height / 2
        view.addSubview(tabIndicator)
        tabDividerView.backgroundColor = TUIChatKitTheme.colors.strokeColorSecondary
        view.addSubview(tabDividerView)
        tabDividerView.snp.makeConstraints { make in
            make.top.equalTo(tabStack.snp.bottom)
            make.leading.trailing.equalToSuperview()
            make.height.equalTo(Self.dividerHeight)
        }
    }

    private func setupTableView() {
        tableView.backgroundColor = TUIChatKitTheme.colors.listColorDefault
        tableView.separatorStyle = .none
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(ReceiptMemberCell.self, forCellReuseIdentifier: ReceiptMemberCell.reuseID)
        view.addSubview(tableView)
        tableView.snp.makeConstraints { make in
            make.top.equalTo(tabDividerView.snp.bottom).offset(Self.listTopSpacing)
            make.leading.trailing.bottom.equalToSuperview()
        }
    }

    private func subscribeState() {
        actionStore.state
            .subscribe(StatePublisherSelector(keyPath: \MessageActionState.readMemberList))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] members in
                self?.readMembers = Self.distinctMembers(members)
                self?.refreshTabState()
            }
            .store(in: &cancellables)
        actionStore.state
            .subscribe(StatePublisherSelector(keyPath: \MessageActionState.unreadMemberList))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] members in
                self?.unreadMembers = Self.distinctMembers(members)
                self?.refreshTabState()
            }
            .store(in: &cancellables)
        actionStore.state
            .subscribe(StatePublisherSelector(keyPath: \MessageActionState.hasMoreReadMembers))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] value in self?.hasMoreReadMembers = value }
            .store(in: &cancellables)
        actionStore.state
            .subscribe(StatePublisherSelector(keyPath: \MessageActionState.hasMoreUnreadMembers))
            .receive(on: DispatchQueue.main)
            .sink { [weak self] value in self?.hasMoreUnreadMembers = value }
            .store(in: &cancellables)
    }

    private static func distinctMembers(_ members: [GroupMember]) -> [GroupMember] {
        var seen = Set<String>()
        return members.filter { member in
            guard !member.userID.isEmpty, !seen.contains(member.userID) else { return false }
            seen.insert(member.userID)
            return true
        }
    }

    private func loadInitialData() {
        actionStore.loadReadMembers(count: Self.receiptMemberPageCount) { _ in }
        actionStore.loadUnreadMembers(count: Self.receiptMemberPageCount) { _ in }
    }

    private func maybeLoadMore() {
        let members = displayedMembers
        guard !members.isEmpty else { return }
        let lastVisibleRow = tableView.indexPathsForVisibleRows?.map(\.row).max() ?? -1
        guard lastVisibleRow >= members.count - Self.loadMoreThresholdRows else { return }
        if selectedReadTab {
            guard hasMoreReadMembers, !isLoadingMoreRead else { return }
            isLoadingMoreRead = true
            actionStore.loadMoreMembers(isRead: true) { [weak self] _ in
                self?.isLoadingMoreRead = false
            }
        } else {
            guard hasMoreUnreadMembers, !isLoadingMoreUnread else { return }
            isLoadingMoreUnread = true
            actionStore.loadMoreMembers(isRead: false) { [weak self] _ in
                self?.isLoadingMoreUnread = false
            }
        }
    }

    private func refreshTabState() {
        let colors = TUIChatKitTheme.colors
        readTabButton.setTitle("\(LocalizedChatString("MessageReadC2CRead")) (\(readMembers.count))", for: .normal)
        unreadTabButton.setTitle("\(LocalizedChatString("MessageReadC2CUnRead")) (\(unreadMembers.count))", for: .normal)
        let selected = selectedReadTab ? readTabButton : unreadTabButton
        let unselected = selectedReadTab ? unreadTabButton : readTabButton
        selected.setTitleColor(colors.buttonColorPrimaryDefault, for: .normal)
        selected.titleLabel?.font = FontScheme.caption1Medium
        unselected.setTitleColor(colors.textColorSecondary, for: .normal)
        unselected.titleLabel?.font = FontScheme.fontSubBody
        tabIndicator.snp.remakeConstraints { make in
            make.centerX.equalTo(selected)
            make.bottom.equalTo(selected)
            make.size.equalTo(Self.tabIndicatorSize)
        }
        tableView.reloadData()
    }

    @objc private func handleReadTabTap() {
        guard !selectedReadTab else { return }
        selectedReadTab = true
        refreshTabState()
    }

    @objc private func handleUnreadTabTap() {
        guard selectedReadTab else { return }
        selectedReadTab = false
        refreshTabState()
    }

    @objc private func handleClose() {
        closePage()
    }
}

// MARK: - UITableViewDataSource & UITableViewDelegate

extension MessageReadReceiptViewController: UITableViewDataSource, UITableViewDelegate {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return displayedMembers.count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: ReceiptMemberCell.reuseID, for: indexPath) as! ReceiptMemberCell
        cell.configure(member: displayedMembers[indexPath.row])
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: false)
        onUserClick?(displayedMembers[indexPath.row].userID)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        maybeLoadMore()
    }
}

// MARK: - Member Cell

private final class ReceiptMemberCell: UITableViewCell {
    static let reuseID = "ReceiptMemberCell"

    private let avatarView = ChatAvatarView(size: .m, isRound: false)

    private let nameLabel = UILabel()

    private let separatorView = UIView()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundColor = .clear
        contentView.addSubview(avatarView)
        contentView.addSubview(nameLabel)
        avatarView.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(MessageReadReceiptViewController.contentHorizontalInset + MessageReadReceiptViewController.rowHorizontalInset)
            make.top.equalToSuperview().offset(MessageReadReceiptViewController.rowVerticalInset)
            make.bottom.equalToSuperview().offset(-MessageReadReceiptViewController.rowVerticalInset)
            make.width.height.equalTo(MessageReadReceiptViewController.rowAvatarSize)
        }
        nameLabel.snp.makeConstraints { make in
            make.leading.equalTo(avatarView.snp.trailing).offset(MessageReadReceiptViewController.rowNameSpacing)
            make.centerY.equalTo(avatarView)
            make.trailing.lessThanOrEqualToSuperview().offset(-(MessageReadReceiptViewController.contentHorizontalInset + MessageReadReceiptViewController.rowHorizontalInset))
        }
        nameLabel.font = FontScheme.fontBody
        nameLabel.textColor = TUIChatKitTheme.colors.textColorPrimary
        separatorView.backgroundColor = TUIChatKitTheme.colors.strokeColorSecondary
        contentView.addSubview(separatorView)
        separatorView.snp.makeConstraints { make in
            make.leading.equalTo(nameLabel)
            make.trailing.bottom.equalToSuperview()
            make.height.equalTo(MetricsScheme.hairline)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(member: GroupMember) {
        let name = MessageReadReceiptHelper.displayName(for: member)
        nameLabel.text = name
        avatarView.configure(avatarURL: member.avatarURL, fallbackName: name)
    }
}