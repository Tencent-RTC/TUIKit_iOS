import Foundation
import AtomicXCore
import Combine
import SnapKit
import UIKit

enum ConversationActionIDs {
    static let delete = "conversation.delete"
    static let mute = "conversation.mute"
    static let pin = "conversation.pin"
    static let markUnread = "conversation.markUnread"
    static let clearHistory = "conversation.clearHistory"
}

final class ConversationListViewImpl: RTCBaseView {
    private static let rowHeight: CGFloat = MetricsScheme.convItemH

    private static let loadMoreThreshold = 3

    private let onConversationClick: (ConversationInfo) -> Void

    private let config: ConversationActionConfig

    private let viewModel: ConversationListViewModel

    private var conversations: [ConversationInfo] = []

    private var cancellables = Set<AnyCancellable>()

    private lazy var tableView: UITableView = {
        let table = UITableView(frame: .zero, style: .plain)
        table.separatorStyle = .none
        table.rowHeight = Self.rowHeight
        table.register(ConversationCell.self, forCellReuseIdentifier: ConversationCell.reuseIdentifier)
        return table
    }()

    // 01-06: 96pt circular plate holding a 48pt glyph, 16pt above the text, offset 180pt from the list top.
    private static let emptyPlateSize: CGFloat = 96

    private static let emptyGlyphSize: CGFloat = 48

    private static let emptyTextTopSpacing: CGFloat = CGFloat(SpacingScheme.bubbleSpacing)

    private static let emptyTopOffset: CGFloat = 180

    private let emptyPlateView = UIView()

    private lazy var emptyView: UIView = {
        let view = UIView()
        view.isHidden = true
        return view
    }()

    private lazy var emptyIllustrationView: UIImageView = {
        let imageView = UIImageView(image: AtomicXChatResources.image(named: "conversation_empty"))
        imageView.contentMode = .scaleAspectFit
        imageView.tintColor = TUIChatKitTheme.colors.textColorDisable
        return imageView
    }()

    private lazy var emptyLabel: UILabel = {
        let label = UILabel()
        label.text = LocalizedChatString("EmptyContent")
        label.font = FontScheme.fontAction
        label.textColor = TUIChatKitTheme.colors.textColorTertiary
        label.textAlignment = .center
        return label
    }()

    init(onConversationClick: @escaping (ConversationInfo) -> Void,
         config: ConversationActionConfig = ConversationActionConfig()) {
        self.onConversationClick = onConversationClick
        self.config = config
        self.viewModel = ConversationListViewModel()
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func constructViewHierarchy() {
        addSubview(tableView)
        addSubview(emptyView)
        emptyView.addSubview(emptyPlateView)
        emptyPlateView.addSubview(emptyIllustrationView)
        emptyView.addSubview(emptyLabel)
    }

    public override func activateConstraints() {
        tableView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        emptyView.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(Self.emptyTopOffset)
            make.centerX.equalToSuperview()
            make.leading.greaterThanOrEqualToSuperview()
            make.trailing.lessThanOrEqualToSuperview()
        }
        emptyPlateView.snp.makeConstraints { make in
            make.top.centerX.equalToSuperview()
            make.width.height.equalTo(Self.emptyPlateSize)
        }
        emptyIllustrationView.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.width.height.equalTo(Self.emptyGlyphSize)
        }
        emptyLabel.snp.makeConstraints { make in
            make.top.equalTo(emptyPlateView.snp.bottom).offset(Self.emptyTextTopSpacing)
            make.leading.trailing.bottom.equalToSuperview()
        }
    }

    public override func bindInteraction() {
        tableView.dataSource = self
        tableView.delegate = self

        viewModel.$conversationList
            .receive(on: DispatchQueue.main)
            .sink { [weak self] list in
                self?.conversations = list
                self?.tableView.reloadData()
                self?.refreshEmptyViewVisibility()
            }
            .store(in: &cancellables)

        viewModel.$initialLoadFinished
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshEmptyViewVisibility()
            }
            .store(in: &cancellables)

        viewModel.loadConversations()
    }

    private func refreshEmptyViewVisibility() {
        emptyView.isHidden = !(viewModel.initialLoadFinished && conversations.isEmpty)
    }

    public override func setupViewStyle() {
        let listColor = TUIChatKitTheme.colors.listColorDefault
        backgroundColor = listColor
        tableView.backgroundColor = listColor
        emptyPlateView.backgroundColor = TUIChatKitTheme.colors.bgColorBottomBar
        emptyPlateView.layer.cornerRadius = Self.emptyPlateSize / 2
    }

    private func buildActions(for conversation: ConversationInfo) -> [ConversationCustomAction] {
        var defaultActions: [ConversationCustomAction] = []
        if config._isSupportMarkUnread {
            let isUnread = viewModel.isUnread(conversation)
            let title = isUnread ? LocalizedChatString("MarkAsRead") : LocalizedChatString("MarkAsUnRead")
            defaultActions.append(ConversationCustomAction(ID: ConversationActionIDs.markUnread, title: title) { [weak self] _ in
                if isUnread {
                    self?.viewModel.markAsRead(conversation)
                } else {
                    self?.viewModel.markAsUnread(conversation)
                }
            })
        }
        if config._isSupportMute {
            let willMute = conversation.receiveOption == .receive
            let title = willMute ? LocalizedChatString("ConversationMute") : LocalizedChatString("ConversationUnmute")
            defaultActions.append(ConversationCustomAction(ID: ConversationActionIDs.mute, title: title) { [weak self] _ in
                self?.viewModel.muteConversation(conversation, mute: willMute)
            })
        }
        if config._isSupportPin {
            let pinned = conversation.isPinned
            let title = pinned ? LocalizedChatString("UnPin") : LocalizedChatString("Pin")
            defaultActions.append(ConversationCustomAction(ID: ConversationActionIDs.pin, title: title) { [weak self] _ in
                self?.viewModel.pinConversation(conversation, pin: !pinned)
            })
        }
        if config._isSupportClearHistory {
            defaultActions.append(ConversationCustomAction(ID: ConversationActionIDs.clearHistory, title: LocalizedChatString("ConversationClearChatHistory")) { [weak self] _ in
                self?.confirmClearHistory(conversation)
            })
        }
        if config._isSupportDelete {
            defaultActions.append(ConversationCustomAction(ID: ConversationActionIDs.delete, title: LocalizedChatString("Delete"), dangerous: true) { [weak self] _ in
                self?.viewModel.deleteConversation(conversation)
            })
        }
        if let customizer = config._actionCustomizer {
            let editor = CustomEditor(items: defaultActions)
            customizer(editor)
            return editor.build()
        }
        return defaultActions
    }

    private func confirmDeleteConversation(_ conversation: ConversationInfo, action: ConversationCustomAction) {
        let headerMessage = LocalizedChatString("ConversationDeleteChatConfirmTitle") + "\n" + LocalizedChatString("ConversationTipsDelete")
        let panel = BottomOptionSheetPanel(
            options: [BottomOptionSheetPanel.Option(title: LocalizedChatString("Delete"), isDangerous: true)],
            headerMessage: headerMessage
        ) { _ in
            action.action(conversation)
        }
        panel.modalPresentationStyle = .overFullScreen
        findViewController()?.present(panel, animated: false)
    }

    private func confirmClearHistory(_ conversation: ConversationInfo) {
        let titleKey = conversation.type == .group ? "ClearGroupHistoryTips" : "ClearContactHistoryTips"
        WindowAlertManager.shared.showAlert(
            message: LocalizedChatString(titleKey),
            cancelText: LocalizedChatString("Cancel"),
            confirmText: LocalizedChatString("Clear"),
            isDestructive: true,
            onConfirm: { [weak self] in
                self?.viewModel.clearHistory(conversation)
            }
        )
    }

    private func showMoreActionSheet(actions: [ConversationCustomAction], conversation: ConversationInfo) {
        let options = actions.map { BottomOptionSheetPanel.Option(title: $0.title, isDangerous: $0.dangerous) }
        let panel = BottomOptionSheetPanel(options: options) { index in
            guard actions.indices.contains(index) else { return }
            actions[index].action(conversation)
        }
        panel.modalPresentationStyle = .overFullScreen
        findViewController()?.present(panel, animated: false)
    }

    private func findViewController() -> UIViewController? {
        var responder: UIResponder? = self
        while let next = responder?.next {
            if let viewController = next as? UIViewController {
                return viewController
            }
            responder = next
        }
        return nil
    }
}

extension ConversationListViewImpl: UITableViewDataSource {

    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return conversations.count
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard let cell = tableView.dequeueReusableCell(
            withIdentifier: ConversationCell.reuseIdentifier,
            for: indexPath
        ) as? ConversationCell else {
            return UITableViewCell()
        }
        let conversation = conversations[indexPath.row]
        cell.configure(with: conversation)
        let colors = TUIChatKitTheme.colors
        cell.backgroundColor = conversation.isPinned ? colors.listColorFocused : colors.listColorDefault
        cell.setSeparatorHidden(indexPath.row == conversations.count - 1)
        return cell
    }
}

extension ConversationListViewImpl: UITableViewDelegate {

    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let conversation = conversations[indexPath.row]
        onConversationClick(conversation)
    }

    public func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        if indexPath.row >= conversations.count - Self.loadMoreThreshold {
            viewModel.loadMoreIfNeeded()
        }
    }

    public func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let conversation = conversations[indexPath.row]
        let actions = buildActions(for: conversation)

        var swipeActions: [UIContextualAction] = []
        var sheetActions: [ConversationCustomAction] = []

        var deleteContextualAction: UIContextualAction?
        var markContextualAction: UIContextualAction?

        for action in actions {
            switch action.ID {
            case ConversationActionIDs.delete:
                deleteContextualAction = UIContextualAction(style: .destructive, title: action.title) { [weak self] _, _, completion in
                    self?.confirmDeleteConversation(conversation, action: action)
                    completion(true)
                }
                deleteContextualAction?.backgroundColor = TUIChatKitTheme.colors.buttonColorHangupDefault
            case ConversationActionIDs.markUnread:
                let markAction = UIContextualAction(style: .normal, title: action.title) { _, _, completion in
                    action.action(conversation)
                    completion(true)
                }
                markAction.backgroundColor = TUIChatKitTheme.colors.tagColorLevel1
                markContextualAction = markAction
            default:
                sheetActions.append(action)
            }
        }

        if let deleteContextualAction = deleteContextualAction {
            swipeActions.append(deleteContextualAction)
        }
        if !sheetActions.isEmpty {
            let moreAction = UIContextualAction(style: .normal, title: LocalizedChatString("More")) { [weak self] _, _, completion in
                self?.showMoreActionSheet(actions: sheetActions, conversation: conversation)
                completion(true)
            }
            moreAction.backgroundColor = TUIChatKitTheme.colors.tagColorLevel2
            swipeActions.append(moreAction)
        }
        // Trailing actions are laid out from the trailing edge inward; design order reads 标为未读 / 更多 / 删除.
        if let markContextualAction = markContextualAction {
            swipeActions.append(markContextualAction)
        }

        guard !swipeActions.isEmpty else { return nil }
        let configuration = UISwipeActionsConfiguration(actions: swipeActions)
        configuration.performsFirstActionWithFullSwipe = false
        return configuration
    }
}