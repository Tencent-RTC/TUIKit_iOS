import Foundation
import AtomicXCore
import SnapKit
import UIKit

public final class UserPickerView: UIView {
    public struct Section {
        let indexTitle: String
        let title: String
        let items: [UserPickerItem]
        let headerIcon: UIImage?

        public init(indexTitle: String, title: String, items: [UserPickerItem], headerIcon: UIImage? = nil) {
            self.indexTitle = indexTitle
            self.title = title
            self.items = items
            self.headerIcon = headerIcon
        }
    }

    public var onItemTap: ((String) -> Void)?
    var onSelectionChanged: (([UserPickerItem]) -> Void)?

    var onReachEnd: (() -> Void)?

    var onUserInteraction: (() -> Void)?

    var selectedItems: [UserPickerItem] {
        selectedOrder.compactMap { allKnownItems[$0] }
    }

    private static let rowHeight: CGFloat = MetricsScheme.contactItemH

    private static let horizontalPadding: CGFloat = CGFloat(SpacingScheme.bubbleSpacing)

    fileprivate static let indexBarReserved = CGFloat(SpacingScheme.normalSpacing + SpacingScheme.smallSpacing
        + SpacingScheme.iconTextSpacing)

    private static let sectionHeaderHeight: CGFloat = 32

    private static let indexBarEndPadding: CGFloat = CGFloat(SpacingScheme.smallSpacing)

    private static let indexBarVerticalPadding: CGFloat = CGFloat(SpacingScheme.bubbleSpacing)

    private static let centerBubbleSize: CGFloat = 80

    private static let centerBubbleDismissDelay: TimeInterval = 0.15

    private var userList: [UserPickerItem] = []

    private var maxCount: Int = 1

    private var preselectedIDs: Set<String> = []

    private var sectionedItems: [Section] = []
    private var allowsItemInteraction = true

    private var allKnownItems: [String: UserPickerItem] = [:]

    private var selectedIDs: Set<String> = []

    private var selectedOrder: [String] = []

    private var bubbleDismissWorkItem: DispatchWorkItem?

    private lazy var tableView: UITableView = {
        let table = UITableView(frame: .zero, style: .plain)
        table.separatorStyle = .none
        table.rowHeight = Self.rowHeight
        table.keyboardDismissMode = .onDrag
        table.register(UserPickerRowCell.self, forCellReuseIdentifier: UserPickerRowCell.reuseIdentifier)
        table.dataSource = self
        table.delegate = self
        return table
    }()

    private let indexBar = AtomicIndexBarView()

    private let centerBubbleLabel = UILabel()

    public init() {
        super.init(frame: .zero)
        constructViewHierarchy()
        activateConstraints()
        setupViewStyle()
        bindIndexBar()
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func displaySections(_ sections: [Section], checkedIDs: Set<String>, showsIndex: Bool,
                                allowsItemInteraction: Bool) {
        sectionedItems = sections.filter { !$0.items.isEmpty }
        selectedIDs = checkedIDs
        self.allowsItemInteraction = allowsItemInteraction
        updateIndex(showsIndex: showsIndex)
        tableView.reloadData()
    }

    public func setSupplementaryViews(footer: UIView?, emptyBackground: UIView?) {
        if tableView.tableFooterView !== footer { tableView.tableFooterView = footer }
        if tableView.backgroundView !== emptyBackground { tableView.backgroundView = emptyBackground }
    }

    public func scrollToTop() {
        tableView.setContentOffset(CGPoint(x: 0, y: -tableView.adjustedContentInset.top), animated: false)
    }

    func configure(userList: [UserPickerItem], maxCount: Int = 1, defaultSelectedItems: Set<String> = []) {
        self.userList = userList
        self.maxCount = maxCount
        self.preselectedIDs = defaultSelectedItems
        userList.forEach { allKnownItems[$0.userID] = $0 }
        rebuildSections()
        tableView.reloadData()
    }

    func setInitialSelectedIDs(_ ids: Set<String>) {
        let editableIDs = ids.filter { allKnownItems[$0] != nil && !preselectedIDs.contains($0) }
        selectedIDs = Set(editableIDs)
        selectedOrder = userList.map(\.userID).filter { selectedIDs.contains($0) }
        tableView.reloadData()
    }

    private func constructViewHierarchy() {
        addSubview(tableView)
        addSubview(indexBar)
        addSubview(centerBubbleLabel)
    }

    private func activateConstraints() {
        tableView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        indexBar.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-Self.indexBarEndPadding)
            make.centerY.equalToSuperview()
            make.top.greaterThanOrEqualToSuperview().offset(Self.indexBarVerticalPadding)
            make.bottom.lessThanOrEqualToSuperview().offset(-Self.indexBarVerticalPadding)
        }
        centerBubbleLabel.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.width.height.equalTo(Self.centerBubbleSize)
        }
    }

    private func setupViewStyle() {
        let colors = TUIChatKitTheme.colors
        backgroundColor = colors.listColorDefault
        tableView.backgroundColor = colors.listColorDefault

        indexBar.isHidden = true

        centerBubbleLabel.font = FontScheme.body1Bold
        centerBubbleLabel.textColor = colors.textColorFloating
        centerBubbleLabel.textAlignment = .center
        centerBubbleLabel.backgroundColor = colors.floatingColorDefault
        centerBubbleLabel.layer.cornerRadius = Self.centerBubbleSize / 2
        centerBubbleLabel.layer.masksToBounds = true
        centerBubbleLabel.isHidden = true
    }

    private func bindIndexBar() {
        indexBar.onLetterSelected = { [weak self] letter in
            guard let self, self.allowsItemInteraction else { return }
            if let section = self.sectionedItems.firstIndex(where: { $0.indexTitle == letter }),
               !self.sectionedItems[section].items.isEmpty {
                self.tableView.scrollToRow(at: IndexPath(row: 0, section: section), at: .top, animated: false)
            }
            self.indexBar.setCurrentLetter(letter)
            self.showCenterBubble(letter)
        }
        indexBar.onDragStart = { [weak self] in
            self?.bubbleDismissWorkItem?.cancel()
        }
        indexBar.onDragEnd = { [weak self] in
            guard let self = self else { return }
            let workItem = DispatchWorkItem { [weak self] in
                self?.centerBubbleLabel.isHidden = true
            }
            self.bubbleDismissWorkItem = workItem
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.centerBubbleDismissDelay, execute: workItem)
        }
    }

    private func showCenterBubble(_ letter: String) {
        bubbleDismissWorkItem?.cancel()
        centerBubbleLabel.text = letter
        centerBubbleLabel.isHidden = false
    }

    private func rebuildSections() {
        let azItems = userList.map {
            AZOrderedListItem(userID: $0.userID, avatarURL: $0.avatarURL, title: $0.title, extraData: $0)
        }
        let grouped = AZOrderedListSorter.group(azItems)
        sectionedItems = grouped.sections.map { section in
            Section(indexTitle: section.sectionTitle, title: section.sectionTitle,
                    items: section.items.compactMap { $0.extraData as? UserPickerItem })
        }
        updateIndex(showsIndex: true)
    }

    private func updateIndex(showsIndex: Bool) {
        let letters = sectionedItems.map(\.indexTitle)
        indexBar.setLetters(letters)
        indexBar.isHidden = !showsIndex || letters.isEmpty
        indexBar.isUserInteractionEnabled = allowsItemInteraction
        if indexBar.isHidden || !allowsItemInteraction {
            bubbleDismissWorkItem?.cancel()
            centerBubbleLabel.isHidden = true
        }
    }

    private func isSelected(_ item: UserPickerItem) -> Bool {
        selectedIDs.contains(item.userID) || preselectedIDs.contains(item.userID)
    }

    private func isLocked(_ item: UserPickerItem) -> Bool {
        item.isDisabled || preselectedIDs.contains(item.userID)
    }

    private func toggle(_ item: UserPickerItem) {
        guard !isLocked(item) else { return }
        let willSelect = !selectedIDs.contains(item.userID)
        if maxCount == 1 {
            selectedIDs.removeAll()
            selectedOrder.removeAll()
            if willSelect {
                selectedIDs.insert(item.userID)
                selectedOrder.append(item.userID)
            }
        } else {
            if willSelect {
                if maxCount > 1, selectedIDs.count >= maxCount { return }
                selectedIDs.insert(item.userID)
                selectedOrder.append(item.userID)
            } else {
                selectedIDs.remove(item.userID)
                selectedOrder.removeAll { $0 == item.userID }
            }
        }
        tableView.reloadData()
        onSelectionChanged?(selectedItems)
    }
}

// MARK: - UITableViewDataSource / Delegate

extension UserPickerView: UITableViewDataSource, UITableViewDelegate {

    public func numberOfSections(in tableView: UITableView) -> Int {
        sectionedItems.count
    }

    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        sectionedItems[section].items.count
    }

    public func tableView(_ tableView: UITableView, heightForHeaderInSection section: Int) -> CGFloat {
        Self.sectionHeaderHeight
    }

    public func tableView(_ tableView: UITableView, viewForHeaderInSection section: Int) -> UIView? {
        let item = sectionedItems[section]
        let colors = TUIChatKitTheme.colors
        let header = UIView()
        header.backgroundColor = colors.bgColorBottomBar
        let label = UILabel()
        label.text = item.title
        label.font = FontScheme.fontSummary
        label.textColor = colors.textColorSecondary
        let content = UIStackView(arrangedSubviews: [label])
        content.alignment = .center
        content.spacing = CGFloat(SpacingScheme.smallSpacing)
        if let image = item.headerIcon {
            let icon = UIImageView(image: image)
            icon.tintColor = colors.textColorSecondary
            icon.contentMode = .scaleAspectFit
            content.insertArrangedSubview(icon, at: 0)
            icon.snp.makeConstraints { $0.width.height.equalTo(SpacingScheme.bubbleSpacing) }
        }
        header.addSubview(content)
        content.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(Self.horizontalPadding)
            make.trailing.lessThanOrEqualToSuperview().offset(-Self.indexBarReserved)
            make.centerY.equalToSuperview()
        }
        return header
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard let cell = tableView.dequeueReusableCell(
            withIdentifier: UserPickerRowCell.reuseIdentifier,
            for: indexPath
        ) as? UserPickerRowCell else {
            return UITableViewCell()
        }
        let item = sectionedItems[indexPath.section].items[indexPath.row]
        cell.configure(item: item, isSelected: isSelected(item), isLocked: isLocked(item),
                       allowsItemInteraction: allowsItemInteraction)
        return cell
    }

    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: false)
        guard allowsItemInteraction else { return }
        onUserInteraction?()
        let item = sectionedItems[indexPath.section].items[indexPath.row]
        if let onItemTap {
            if !isLocked(item) { onItemTap(item.userID) }
        } else {
            toggle(item)
        }
    }

    public func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        onUserInteraction?()
    }

    public func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard let firstVisible = tableView.indexPathsForVisibleRows?.first,
              sectionedItems.indices.contains(firstVisible.section) else { return }
        indexBar.setCurrentLetter(sectionedItems[firstVisible.section].indexTitle)

        guard let lastSection = sectionedItems.indices.last,
              let lastRowCount = sectionedItems.last?.items.count,
              lastRowCount > 0,
              let lastVisible = tableView.indexPathsForVisibleRows?.last,
              lastVisible.section == lastSection,
              lastVisible.row >= lastRowCount - 1 else { return }
        onReachEnd?()
    }
}

public final class UserPickerSelectionBar: UIView {
    public enum Style {
        case standard
        case prominent
    }

    public var onConfirm: (() -> Void)?
    public var onRemove: ((UserPickerItem) -> Void)?

    private let scrollView = UIScrollView()
    private let avatars = UIStackView()
    private let confirmButton: UIButton

    public init(style: Style = .standard) {
        let prominent = style == .prominent
        confirmButton = prominent ? ExpandedHitButton(type: .custom) : UIButton(type: .custom)
        super.init(frame: .zero)
        let colors = TUIChatKitTheme.colors
        let spacing = SpacingScheme
        let inset = CGFloat(prominent ? spacing.iconIconSpacing : spacing.bubbleSpacing)
        let buttonHeight = prominent ? CGFloat(spacing.cardSpacing) : 32
        let verticalPadding = prominent ? (CGFloat(spacing.largeSpacing) - buttonHeight) / 2 : 10
        backgroundColor = prominent ? colors.bgColorDefault : colors.bgColorBottomBar

        let divider = UIView()
        divider.backgroundColor = prominent ? colors.strokeColorPrimary : colors.strokeColorSecondary
        scrollView.showsHorizontalScrollIndicator = false
        avatars.axis = .horizontal
        avatars.alignment = .center
        avatars.spacing = CGFloat(spacing.smallSpacing)
        confirmButton.titleLabel?.font = prominent ? FontScheme.caption1Regular : FontScheme.body6Medium
        confirmButton.layer.cornerRadius = CGFloat(RadiusScheme.tipsRadius)
        confirmButton.layer.masksToBounds = !prominent
        confirmButton.contentEdgeInsets = UIEdgeInsets(top: 0, left: CGFloat(spacing.bubbleSpacing),
                                                       bottom: 0, right: CGFloat(spacing.bubbleSpacing))
        if let expandedButton = confirmButton as? ExpandedHitButton {
            expandedButton.minimumHitSize = CGSize(width: 44, height: 44)
            confirmButton.setContentHuggingPriority(.required, for: .horizontal)
            confirmButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        }
        confirmButton.addAction(UIAction { [weak self] _ in self?.onConfirm?() }, for: .touchUpInside)

        addSubview(divider)
        addSubview(scrollView)
        scrollView.addSubview(avatars)
        addSubview(confirmButton)
        divider.snp.makeConstraints {
            $0.top.leading.trailing.equalToSuperview()
            $0.height.equalTo(MetricsScheme.hairline)
        }
        confirmButton.snp.makeConstraints {
            $0.top.equalTo(prominent ? snp.top : safeAreaLayoutGuide.snp.top).offset(verticalPadding)
            $0.bottom.equalTo(safeAreaLayoutGuide).inset(verticalPadding)
            $0.trailing.equalToSuperview().inset(inset)
            $0.height.equalTo(buttonHeight)
            if prominent { $0.width.greaterThanOrEqualTo(spacing.maxSpacing) }
        }
        scrollView.snp.makeConstraints {
            $0.leading.equalToSuperview().offset(inset)
            $0.trailing.equalTo(confirmButton.snp.leading).offset(-spacing.iconIconSpacing)
            $0.centerY.equalTo(confirmButton)
            $0.height.equalTo(ChatAvatarSize.m.size)
        }
        avatars.snp.makeConstraints {
            $0.edges.equalTo(scrollView.contentLayoutGuide)
            $0.height.equalTo(scrollView.frameLayoutGuide)
        }
    }

    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public func update(items: [UserPickerItem], title: String, isEnabled: Bool,
                       allowsRemoval: Bool = true, scrollToNewest: Bool = false) {
        let colors = TUIChatKitTheme.colors
        let background = isEnabled ? colors.buttonColorPrimaryDefault : colors.buttonColorPrimaryDisabled
        UIView.performWithoutAnimation {
            if confirmButton.isEnabled != isEnabled { confirmButton.isEnabled = isEnabled }
            if confirmButton.title(for: .normal) != title { confirmButton.setTitle(title, for: .normal) }
            if confirmButton.titleColor(for: .normal) != colors.textColorButton {
                confirmButton.setTitleColor(colors.textColorButton, for: .normal)
            }
            if confirmButton.backgroundColor != background { confirmButton.backgroundColor = background }
        }
        avatars.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for item in items {
            let avatar = ChatAvatarView(size: .m, isRound: false)
            avatar.configure(avatarURL: item.avatarURL, fallbackName: item.title)
            let preview: UIView
            if onRemove != nil {
                let button = UIControl()
                button.isEnabled = allowsRemoval
                button.isAccessibilityElement = true
                button.accessibilityLabel = item.title
                button.accessibilityTraits = allowsRemoval ? [.button, .selected] : [.button, .selected, .notEnabled]
                avatar.isUserInteractionEnabled = false
                button.addSubview(avatar)
                avatar.snp.makeConstraints { $0.edges.equalToSuperview() }
                button.addAction(UIAction { [weak self] _ in self?.onRemove?(item) }, for: .touchUpInside)
                preview = button
            } else {
                preview = avatar
            }
            avatars.addArrangedSubview(preview)
            preview.snp.makeConstraints { $0.width.height.equalTo(ChatAvatarSize.m.size) }
        }
        if scrollToNewest {
            scrollView.layoutIfNeeded()
            let maxOffsetX = max(0, scrollView.contentSize.width - scrollView.bounds.width)
            let targetX = scrollView.effectiveUserInterfaceLayoutDirection == .rightToLeft ? 0 : maxOffsetX
            scrollView.setContentOffset(CGPoint(x: targetX, y: 0), animated: false)
        }
    }
}

// MARK: - UserPickerRowCell

private final class UserPickerRowCell: UITableViewCell {
    static let reuseIdentifier = "UserPickerRowCell"

    private static let checkboxSize: CGFloat = 22

    private static let checkboxAvatarSpacing: CGFloat = 12

    private static let avatarTextSpacing: CGFloat = 12

    private static let horizontalPadding: CGFloat = CGFloat(SpacingScheme.bubbleSpacing)

    private let checkboxView = SelectionCheckBox()

    private let avatarView = ChatAvatarView(size: .m, isRound: false)

    private let nameLabel = UILabel()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        constructViewHierarchy()
        activateConstraints()
        setupViewStyle()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(item: UserPickerItem, isSelected: Bool, isLocked: Bool, allowsItemInteraction: Bool) {
        let colors = TUIChatKitTheme.colors
        checkboxView.isChecked = isSelected
        checkboxView.isLocked = isLocked
        nameLabel.text = item.title
        nameLabel.textColor = isLocked ? colors.textColorSecondary : colors.textColorPrimary
        avatarView.configure(avatarURL: item.avatarURL, fallbackName: item.title)
        isAccessibilityElement = true
        accessibilityLabel = item.title
        var traits: UIAccessibilityTraits = .button
        if isSelected { traits.insert(.selected) }
        if isLocked || !allowsItemInteraction { traits.insert(.notEnabled) }
        accessibilityTraits = traits
    }

    private func constructViewHierarchy() {
        contentView.addSubview(checkboxView)
        contentView.addSubview(avatarView)
        contentView.addSubview(nameLabel)
    }

    private func activateConstraints() {
        checkboxView.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(Self.horizontalPadding)
            make.centerY.equalToSuperview()
            make.width.height.equalTo(Self.checkboxSize)
        }
        avatarView.snp.makeConstraints { make in
            make.leading.equalTo(checkboxView.snp.trailing).offset(Self.checkboxAvatarSpacing)
            make.centerY.equalToSuperview()
            make.width.height.equalTo(ChatAvatarSize.m.size)
        }
        nameLabel.snp.makeConstraints { make in
            make.leading.equalTo(avatarView.snp.trailing).offset(Self.avatarTextSpacing)
            make.centerY.equalToSuperview()
            make.trailing.lessThanOrEqualToSuperview().offset(-UserPickerView.indexBarReserved)
        }
    }

    private func setupViewStyle() {
        let colors = TUIChatKitTheme.colors
        backgroundColor = colors.listColorDefault
        contentView.backgroundColor = colors.listColorDefault
        nameLabel.font = FontScheme.fontBody
        nameLabel.numberOfLines = 1
        nameLabel.lineBreakMode = .byTruncatingTail
    }
}