import Foundation
import UIKit
import Combine
import SnapKit
import Kingfisher
import AtomicXCore

final class MessageListViewImpl: RTCBaseView {
    private let onMultiSelectModeChange: ((Bool) -> Void)?

    private static let loadMoreThreshold: CGFloat = 240

    private static let nearBottomThreshold: CGFloat = 80

    private static let forwardSeparateCountLimit = 30

    private static let estimatedRowHeight: CGFloat = 60

    private static let listenBarTrailingInset = CGFloat(SpacingScheme.smallSpacing)

    private static let listenBarCenterYRatio: CGFloat = 0.8

    private static let listenBarMinTopMargin = CGFloat(SpacingScheme.smallSpacing)

    private static let listenBarBottomMargin = CGFloat(SpacingScheme.smallSpacing)

    private static let listenBarMaxWidth: CGFloat = 320

    private static let tongueTrailingInset = CGFloat(SpacingScheme.bubbleSpacing)

    private static let tongueBottomInset = CGFloat(SpacingScheme.bubbleSpacing)

    private static let loadingIndicatorMargin = CGFloat(SpacingScheme.smallSpacing)

    private static let loadingIndicatorSize: CGFloat = 24

    // Older-history spinner lives in its own table header band so it never overlaps the first message.
    private static let olderLoadingHeaderHeight: CGFloat = 40

    private static let toastShortDuration: TimeInterval = 2

    private static let toastLongDuration: TimeInterval = 3

    private static let highlightAnimationDelay: TimeInterval = 0.15

    private static let highlightArmTimeout: TimeInterval = 2.0

    private static let scrollOffsetTolerance: CGFloat = 1

    private static let glueOffsetTolerance: CGFloat = 0.5

    private static let reactionBarFadeDuration: TimeInterval = 0.2

    private static let incomingCellAnimationDuration: TimeInterval = 0.2

    private static let scrollAnimationFallbackDelay: TimeInterval = 0.4

    private static let maxAnimatedInsertBatchCount = 3

    private static let mentionLocateMaxLoadCount = 20

    private static let latestFullyVisibleThreshold: CGFloat = 4

    private static let jumpScrollFallbackDelay: TimeInterval = 1.0

    private static let jumpRecenterTolerance = CGFloat(SpacingScheme.smallSpacing)

    private static let bottomContentPadding = CGFloat(SpacingScheme.bubbleSpacing)

    private let onUserClick: ((String) -> Void)?

    private let viewModel: MessageListViewModel

    private var messages: [MessageInfo] = []

    private var messageFingerprints: [String: String] = [:]

    private var rowHeightCache: [String: CGFloat] = [:]

    private var pendingAnimatedInsertMsgIDs: Set<String> = []

    private var isApplyingRowUpdates = false

    private var isReconcilingMultiSelect = false

    private var pendingMessageList: [MessageInfo]?

    private var cancellables = Set<AnyCancellable>()

    private var hasPerformedInitialScroll = false

    private var userHasInteracted = false

    private var isUserScrollSession = false

    private var deferredPrependMessages: [MessageInfo]?

    private var pendingInitialScroll = false

    private var scrollToLatestAfterReload = false

    private var lastTableBoundsHeight: CGFloat = 0

    private var lastTableBoundsWidth: CGFloat = 0

    private var lastKnownContentHeight: CGFloat = 0
    private var externalBottomInset: CGFloat = 0
    private var tongueBottomToSafeAreaConstraint: Constraint?
    private var tongueBottomToMultiSelectBarConstraint: Constraint?
    private var multiSelectBottomInset: CGFloat = 0

    private var isGluedToBottom = true

    private var isProgrammaticPin = false

    private var isMeasuringLayout = false

    private var isAnimatingScrollToBottom = false

    private var scrollAnimationGeneration = 0

    private var streamFollowSuppressedMsgID: String?

    private var streamingGrowthObserver: NSObjectProtocol?

    private var isLoadingOlder = false {
        didSet { updateLoadingIndicators() }
    }

    private var isLoadingNewer = false {
        didSet { updateLoadingIndicators() }
    }

    private var pendingHighlightMsgID: String?

    private var pendingHighlightPlayed = false

    private var pendingInitialLocateMsgID: String?
    private var isLoadingInitialLocation = false

    private var pendingScrollToQuoteInfo: MessageQuoteInfo?

    private var isJumpScrolling: Bool = false

    private let floatingEntryController = MessageListFloatingEntryStateController()

    private var pendingFloatingScrollToMsgID: String?

    private var pendingMentionSequence: Int64?

    private static let unreadClearDebounceInterval: TimeInterval = 0.3

    private var isHostVisible = false
    private let audioPlaybackScope = ChatAudioPlaybackScope()

    private var isAppActive = true

    private var isResumedAndShown = false

    private var hasPendingDebouncedUnreadClear = false

    private var debounceUnreadClearWorkItem: DispatchWorkItem?

    private var activeBackgroundImage: UIImage?

    private lazy var backgroundImageView: UIImageView = {
        let imageView = UIImageView()
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.isHidden = true
        return imageView
    }()

    private lazy var tableView: FollowPinTableView = {
        let table = FollowPinTableView(frame: .zero, style: .plain)
        table.separatorStyle = .none
        table.keyboardDismissMode = .onDrag
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = Self.estimatedRowHeight
        table.contentInset.bottom = Self.bottomContentPadding
        table.allowsSelection = true
        table.scrollsToTop = false
        table.onContentLayout = { [weak self] in
            self?.handleContentLayout()
        }
        return table
    }()

    private lazy var tongueView: MessageTongueView = {
        let view = MessageTongueView()
        view.isHidden = true
        return view
    }()

    private lazy var topLoadingIndicator: UIActivityIndicatorView = {
        let indicator = UIActivityIndicatorView(style: .medium)
        indicator.hidesWhenStopped = true
        indicator.color = TUIChatKitTheme.colors.textColorSecondary
        return indicator
    }()

    private lazy var olderLoadingHeaderView: UIView = {
        let header = UIView(frame: CGRect(x: 0, y: 0, width: 0, height: Self.olderLoadingHeaderHeight))
        header.backgroundColor = .clear
        header.addSubview(topLoadingIndicator)
        topLoadingIndicator.snp.makeConstraints { make in
            make.center.equalToSuperview()
            make.width.height.equalTo(Self.loadingIndicatorSize)
        }
        return header
    }()

    private lazy var bottomLoadingIndicator: UIActivityIndicatorView = {
        let indicator = UIActivityIndicatorView(style: .medium)
        indicator.hidesWhenStopped = true
        indicator.color = TUIChatKitTheme.colors.textColorSecondary
        return indicator
    }()

    private lazy var multiSelectBar: MessageListMultiSelectBar = {
        let bar = MessageListMultiSelectBar()
        bar.isHidden = true
        return bar
    }()

    private lazy var listenPlaybackBar: ListenPlaybackBar = {
        let bar = ListenPlaybackBar()
        bar.isHidden = true
        return bar
    }()

    private let joinCallBannerContainer = MessageListJoinCallBannerContainerView()

    private lazy var joinCallBannerController: MessageListJoinCallBannerController = {
        MessageListJoinCallBannerController(container: joinCallBannerContainer) { [weak self] height in
            self?.applyJoinCallBannerTopInset(height)
        }
    }()

    private let listenController = ListenFromHereController()

    // MARK: - Init

    init(conversationID: String,
         config: ChatMessageListConfig = ChatMessageListConfig(),
         locateMessage: MessageInfo? = nil,
         chatbotController: ChatbotConversationController? = nil,
         onUserClick: ((String) -> Void)? = nil,
         onMultiSelectModeChange: ((Bool) -> Void)? = nil) {
        var effectiveConfig = config
        if ChatbotConversationPolicy.isChatbotConversation(conversationID) {
            effectiveConfig = config.applyingChatbotRestrictions()
        }
        self.onUserClick = onUserClick
        self.onMultiSelectModeChange = onMultiSelectModeChange
        self.viewModel = MessageListViewModel(
            conversationID: conversationID,
            config: effectiveConfig,
            locateMessage: locateMessage,
            chatbotController: chatbotController
        )
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let streamingGrowthObserver {
            NotificationCenter.default.removeObserver(streamingGrowthObserver)
        }
        debounceUnreadClearWorkItem?.cancel()
        joinCallBannerController.release()
    }

    // MARK: - RTCBaseView Lifecycle

    public override func constructViewHierarchy() {
        LanguageHelper.applyLayoutDirection(to: self)
        addSubview(backgroundImageView)
        addSubview(tableView)
        addSubview(joinCallBannerContainer)
        addSubview(bottomLoadingIndicator)
        addSubview(multiSelectBar)
        addSubview(tongueView)
        addSubview(listenPlaybackBar)
    }

    public override func activateConstraints() {
        backgroundImageView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        joinCallBannerContainer.snp.makeConstraints { make in
            make.top.leading.trailing.equalToSuperview()
        }
        tableView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        listenPlaybackBar.snp.makeConstraints { make in

            make.trailing.equalToSuperview().offset(-Self.listenBarTrailingInset)
            make.centerY.equalToSuperview().multipliedBy(Self.listenBarCenterYRatio)
            make.top.greaterThanOrEqualTo(safeAreaLayoutGuide).offset(Self.listenBarMinTopMargin)
            make.bottom.lessThanOrEqualTo(multiSelectBar.snp.top).offset(-Self.listenBarBottomMargin)
            make.width.lessThanOrEqualTo(Self.listenBarMaxWidth)
        }
        tongueView.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-Self.tongueTrailingInset)
            tongueBottomToSafeAreaConstraint = make.bottom.equalTo(safeAreaLayoutGuide)
                .offset(-(Self.tongueBottomInset + externalBottomInset)).constraint
            tongueBottomToMultiSelectBarConstraint = make.bottom.equalTo(multiSelectBar.snp.top)
                .offset(-(Self.tongueBottomInset + externalBottomInset)).constraint
        }
        tongueBottomToMultiSelectBarConstraint?.deactivate()
        bottomLoadingIndicator.snp.makeConstraints { make in
            make.centerX.equalToSuperview()
            make.bottom.equalTo(safeAreaLayoutGuide).offset(-Self.loadingIndicatorMargin)
            make.width.height.equalTo(Self.loadingIndicatorSize)
        }
        multiSelectBar.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview()

            make.bottom.equalToSuperview()
        }
    }

    public override func bindInteraction() {
        hasPerformedInitialScroll = false
        pendingInitialScroll = false
        userHasInteracted = false
        isUserScrollSession = false
        deferredPrependMessages = nil
        listenController.stop()
        tableView.dataSource = self
        tableView.delegate = self
        lastKnownContentHeight = tableView.contentSize.height
        isGluedToBottom = true
        isAnimatingScrollToBottom = false
        rowHeightCache.removeAll()
        pendingAnimatedInsertMsgIDs.removeAll()
        streamFollowSuppressedMsgID = nil
        if streamingGrowthObserver == nil {
            streamingGrowthObserver = NotificationCenter.default.addObserver(forName: .messageListStreamingContentDidGrow, object: nil, queue: .main) { [weak self] _ in
                self?.handleStreamingContentDidGrow()
            }
        }
        tongueView.addTarget(self, action: #selector(handleTongueTap), for: .touchUpInside)
        let tapGesture = UITapGestureRecognizer(target: self, action: #selector(handleTableViewTap))
        tapGesture.delegate = self
        tapGesture.cancelsTouchesInView = false
        tableView.addGestureRecognizer(tapGesture)
        bindMultiSelectBar()
        registerCells()
        subscribeViewModel()
        subscribeInputInteract()
        requestInitialMentionEntry()
        if let locateMsgID = viewModel.locateMessage?.msgID, !locateMsgID.isEmpty {
            pendingInitialLocateMsgID = locateMsgID
        }
        isLoadingInitialLocation = pendingInitialLocateMsgID != nil
        joinCallBannerController.bind(conversationID: viewModel.conversationID)
        viewModel.fetchInitialMessages { [weak self] in
            guard let self, self.isLoadingInitialLocation else { return }
            self.isLoadingInitialLocation = false
            self.applyMessageList(self.viewModel.messageList)
            self.performInitialLocationIfNeeded()
        }
    }

    public override func setupViewStyle() {
        applyBackgroundState()
    }

    // MARK: - Unread Clear (对齐 Android 清除未读数逻辑)

    override func didMoveToWindow() {
        super.didMoveToWindow()
        refreshResumedAndShown()
        if window != nil {
            joinCallBannerController.bind(conversationID: viewModel.conversationID)
        } else {
            joinCallBannerController.release()
        }
    }

    func hostVisibilityDidChange(_ isVisible: Bool) {
        isHostVisible = isVisible
        audioPlaybackScope.setVisible(isVisible)
        if !isVisible {
            // Same lifecycle as single voice playback above: leaving the chat page also ends "listen from here".
            listenController.stop()
        }
        refreshResumedAndShown()
    }

    private func refreshResumedAndShown() {
        let active = isHostVisible && isAppActive && window != nil
        guard active != isResumedAndShown else { return }
        isResumedAndShown = active
        if active {
            cancelDebouncedUnreadClear()
            viewModel.syncConversationAsRead()
        } else {
            flushDebouncedUnreadClear()
        }
    }

    private func scheduleDebouncedUnreadClear() {
        guard isResumedAndShown else { return }
        hasPendingDebouncedUnreadClear = true
        debounceUnreadClearWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.hasPendingDebouncedUnreadClear = false
            if self.isResumedAndShown {
                self.viewModel.clearConversationUnreadCount()
            }
        }
        debounceUnreadClearWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.unreadClearDebounceInterval, execute: workItem)
    }

    private func flushDebouncedUnreadClear() {
        debounceUnreadClearWorkItem?.cancel()
        debounceUnreadClearWorkItem = nil
        guard hasPendingDebouncedUnreadClear else { return }
        hasPendingDebouncedUnreadClear = false
        viewModel.clearConversationUnreadCount()
    }

    private func cancelDebouncedUnreadClear() {
        debounceUnreadClearWorkItem?.cancel()
        debounceUnreadClearWorkItem = nil
        hasPendingDebouncedUnreadClear = false
    }

    // MARK: - Chat Background

    func applyChatBackgroundImage(uri: String?) {
        guard let uri, let url = URL(string: uri) else {
            activeBackgroundImage = nil
            showDefaultListBackground()
            return
        }
        backgroundImageView.kf.setImage(with: url) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let imageResult):
                self.activeBackgroundImage = imageResult.image
                self.applyBackgroundState()
            case .failure:
                self.activeBackgroundImage = nil
                self.showDefaultListBackground()
            }
        }
    }

    // MARK: - Multi-Select Bar (多选底部操作栏，对齐声明式 MultiSelectBottomBar)

    func exitMultiSelectMode() {
        viewModel.exitMultiSelectMode()
    }

    // MARK: - List Update & Scroll Management

    override func layoutSubviews() {
        super.layoutSubviews()
        configBackgroundGradientLayer?.frame = bounds
        syncMultiSelectBottomInsetIfNeeded()
        glueContentToBottomForBoundsChange()
        performInitialLocationIfNeeded()
        performInitialScrollToBottomIfNeeded()
        completeInitialScrollAfterUserInteractionIfNeeded()
    }

    // MARK: - Forward (转发)

    private func showDefaultListBackground() {
        backgroundImageView.kf.cancelDownloadTask()
        backgroundImageView.isHidden = true
        backgroundImageView.image = nil
        applyOpaqueListBackground()
    }

    private func applyBackgroundState() {
        if let image = activeBackgroundImage {
            backgroundImageView.image = image
            backgroundImageView.isHidden = false
            backgroundColor = .clear
            tableView.backgroundColor = .clear
        } else {
            applyOpaqueListBackground()
        }
    }

    private func applyOpaqueListBackground() {
        if let configuredBackground = viewModel.config._background {
            applyConfiguredListBackground(configuredBackground)
            return
        }
        removeConfigBackgroundGradientLayer()
        let listColor = TUIChatKitTheme.colors.bgColorDefault
        backgroundColor = listColor
        tableView.backgroundColor = listColor
    }

    private var configBackgroundGradientLayer: CAGradientLayer?

    private func removeConfigBackgroundGradientLayer() {
        configBackgroundGradientLayer?.removeFromSuperlayer()
        configBackgroundGradientLayer = nil
    }

    private func applyConfiguredListBackground(_ configuredBackground: MessageListBackground) {
        removeConfigBackgroundGradientLayer()
        switch configuredBackground {
        case .color(let color):
            backgroundColor = color
            tableView.backgroundColor = color
        case .gradient(let colors, let startPoint, let endPoint):
            let gradient = CAGradientLayer()
            gradient.colors = colors.map { $0.cgColor }
            gradient.startPoint = startPoint
            gradient.endPoint = endPoint
            gradient.frame = bounds
            layer.insertSublayer(gradient, at: 0)
            configBackgroundGradientLayer = gradient
            backgroundColor = .clear
            tableView.backgroundColor = .clear
        case .image(let image):
            backgroundImageView.image = image
            backgroundImageView.isHidden = false
            backgroundColor = .clear
            tableView.backgroundColor = .clear
        }
    }

    private func updateLoadingIndicators() {
        setOlderLoadingHeaderVisible(isLoadingOlder)
        if isLoadingOlder {
            topLoadingIndicator.startAnimating()
        } else {
            topLoadingIndicator.stopAnimating()
        }
        if isLoadingNewer {
            bottomLoadingIndicator.startAnimating()
        } else {
            bottomLoadingIndicator.stopAnimating()
        }
    }

    /// Shows/hides the 40pt header band that hosts the older-history spinner. The first visible row keeps its
    /// on-screen position (anchor restore), except when the list is already at the very top: then the content
    /// moves down to reveal the spinner above the first message instead of drawing it on top of the content.
    private func setOlderLoadingHeaderVisible(_ visible: Bool) {
        let isShowing = tableView.tableHeaderView === olderLoadingHeaderView
        guard visible != isShowing else { return }
        let previousProgrammaticPin = isProgrammaticPin
        isProgrammaticPin = true
        defer { isProgrammaticPin = previousProgrammaticPin }
        let isAtTop = tableView.contentOffset.y <= -tableView.adjustedContentInset.top
        let anchor = topAnchor(using: messages)
        if visible {
            olderLoadingHeaderView.frame.size = CGSize(width: tableView.bounds.width, height: Self.olderLoadingHeaderHeight)
            tableView.tableHeaderView = olderLoadingHeaderView
        } else {
            tableView.tableHeaderView = nil
        }
        tableView.layoutIfNeeded()
        if let anchor, !(visible && isAtTop) {
            restore(anchor: anchor)
        }
    }

    private func registerCells() {
        for identifier in MessageContentKind.allReuseIdentifiers {
            tableView.register(MessageBaseCell.self, forCellReuseIdentifier: identifier)
        }
        for identifier in MessageCellRegistry.shared.customReuseIdentifiers {
            tableView.register(MessageBaseCell.self, forCellReuseIdentifier: identifier)
        }
        tableView.register(MessageCenteredTextCell.self, forCellReuseIdentifier: MessageCellRegistry.systemTipReuseIdentifier)
        tableView.register(MessageCenteredTextCell.self, forCellReuseIdentifier: MessageCellRegistry.revokedReuseIdentifier)
    }

    private func subscribeViewModel() {
        viewModel.$messageList
            .receive(on: DispatchQueue.main)
            .sink { [weak self] list in self?.applyMessageList(list) }
            .store(in: &cancellables)

        viewModel.$isMultiSelectMode
            .receive(on: DispatchQueue.main)
            .dropFirst()
            .sink { [weak self] isMultiSelect in self?.applyMultiSelectMode(isMultiSelect) }
            .store(in: &cancellables)

        viewModel.$selectedMessageIDs
            .receive(on: DispatchQueue.main)
            .dropFirst()
            .sink { [weak self] ids in
                self?.updateVisibleCellsMultiSelectState()
                self?.updateMultiSelectBar(selectedCount: ids.count)
            }
            .store(in: &cancellables)

        observeActionNotification(NSNotification.Name("enterMultiSelectMode")) { view, notification in
            let initialMessage = notification.userInfo?["initialMessage"] as? MessageInfo
            view.viewModel.enterMultiSelectMode(initialMessageID: initialMessage?.msgID)
        }

        observeActionNotification(NSNotification.Name("showForwardTargetSelector")) { view, notification in
            view.handleShowForwardTargetSelector(from: notification)
        }

        observeActionNotification(NSNotification.Name("listenFromHereNotification")) { view, notification in
            view.handleListenFromHere(from: notification)
        }

        NotificationCenter.default.publisher(for: MessageInputView.voiceRecordStartNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.listenController.stop()
                ChatAudioPlaybackCoordinator.shared.stop()
            }
            .store(in: &cancellables)

        listenPlaybackBar.onClose = { [weak self] in
            self?.listenController.stop()
        }
        listenController.onStateChange = { [weak self] state in
            guard let self else { return }
            if state.isActive {
                self.listenPlaybackBar.render(loading: state.isLoading, text: state.currentText)
                self.listenPlaybackBar.isHidden = false
            } else {
                self.listenPlaybackBar.collapse()
                self.listenPlaybackBar.isHidden = true
            }
        }

        observeActionNotification(NSNotification.Name("deleteMessageNotification")) { view, notification in
            guard let message = notification.userInfo?["message"] as? MessageInfo else { return }
            view.handleSingleMessageDelete(message)
        }

        observeActionNotification(NSNotification.Name("convertVoiceToText")) { view, notification in
            guard let message = notification.userInfo?["message"] as? MessageInfo else { return }
            view.viewModel.convertVoiceToText(message)
        }

        observeActionNotification(NSNotification.Name("translateTextMessage")) { view, notification in
            guard let message = notification.userInfo?["message"] as? MessageInfo else { return }
            view.viewModel.translateTextMessage(message)
        }

        observeActionNotification(NSNotification.Name("messageReactionToggle")) { view, notification in
            guard let message = notification.userInfo?["message"] as? MessageInfo,
                  let reactionID = notification.userInfo?["reactionID"] as? String else { return }
            view.viewModel.toggleReaction(message: message, reactionID: reactionID)
        }

        viewModel.$processingAuxiliaryTextIDs
            .receive(on: DispatchQueue.main)
            .dropFirst()
            .sink { [weak self] _ in self?.updateVisibleCellsAuxiliaryTextState() }
            .store(in: &cancellables)

        viewModel.$hiddenAuxiliaryTextIDs
            .receive(on: DispatchQueue.main)
            .dropFirst()
            .sink { [weak self] _ in self?.updateVisibleCellsAuxiliaryTextState() }
            .store(in: &cancellables)

        viewModel.$translationAtUserNamesVersion
            .receive(on: DispatchQueue.main)
            .dropFirst()
            .sink { [weak self] _ in self?.updateVisibleCellsAuxiliaryTextState() }
            .store(in: &cancellables)

        viewModel.reactionUsersUpdatedPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] msgID in
                self?.updateVisibleCellsReaction(msgIDs: [msgID])
            }
            .store(in: &cancellables)

        viewModel.messageEventPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] event in
                guard let self = self else { return }
                if case .onReceiveNewMessage(let message) = event {
                    self.scheduleDebouncedUnreadClear()
                    self.floatingEntryController.onNewMessage(
                        message,
                        isLatestCompletelyVisible: self.isLatestMessageCompletelyVisible()
                    )
                    self.refreshTongue()
                }
            }
            .store(in: &cancellables)

        NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)
            .sink { [weak self] _ in
                guard let self = self else { return }
                self.isAppActive = false
                self.refreshResumedAndShown()
            }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)
            .sink { [weak self] _ in
                guard let self = self else { return }
                self.isAppActive = true
                self.refreshResumedAndShown()
            }
            .store(in: &cancellables)
    }

    private func observeActionNotification(
        _ name: Notification.Name,
        handler: @escaping (MessageListViewImpl, Notification) -> Void
    ) {
        NotificationCenter.default.publisher(for: name)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] notification in
                guard let self, (notification.object as AnyObject?) === self else { return }
                handler(self, notification)
            }
            .store(in: &cancellables)
    }

    private func subscribeInputInteract() {
        NotificationCenter.default.publisher(for: MessageInputView.inputInteractNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self = self, self.hasPerformedInitialScroll else { return }
                self.handleBackToLatest()
                DispatchQueue.main.async {
                    self.updateFloatingEntryForScroll()
                }
            }
            .store(in: &cancellables)
    }

    private func requestInitialMentionEntry() {
        guard viewModel.isGroupChat else { return }
        viewModel.fetchGroupAtInfoList { [weak self] atInfoList in
            guard let self = self else { return }
            let target = MessageListFloatingEntryPolicy.findOldestMentionTarget(atInfoList)
            self.floatingEntryController.onInitialMentionTarget(
                target,
                visibility: target.map { self.mentionTargetVisibility($0) } ?? .unknown
            )
            self.refreshTongue()
            if target != nil {
                DispatchQueue.main.async { [weak self] in
                    self?.updateFloatingEntryForScroll()
                }
            }
        }
    }

    private func bindMultiSelectBar() {
        multiSelectBar.onDelete = { [weak self] in self?.handleMultiSelectDelete() }
        multiSelectBar.onForwardSeparate = { [weak self] in self?.handleMultiSelectForward(type: .separate) }
        multiSelectBar.onForwardMerge = { [weak self] in self?.handleMultiSelectForward(type: .merged) }
    }

    private func updateMultiSelectBar(selectedCount: Int) {
        multiSelectBar.configure(
            selectedCount: selectedCount,
            supportsForward: viewModel.config._isSupportForward,
            supportsDelete: viewModel.config._isSupportDelete
        )
    }

    private func applyMultiSelectMode(_ isMultiSelect: Bool) {
        UIView.performWithoutAnimation {
            multiSelectBar.isHidden = !isMultiSelect
            if isMultiSelect {
                updateMultiSelectBar(selectedCount: viewModel.selectedMessageIDs.count)
            }
            updateTongueBottomConstraint(isMultiSelect: isMultiSelect)
            updateVisibleCellsMultiSelectState()
            onMultiSelectModeChange?(isMultiSelect)
        }
        DispatchQueue.main.async { [weak self] in
            self?.updateLayoutForMultiSelectMode(isMultiSelect)
            self?.reconcileMultiSelectStateIfNeeded()
        }
    }

    private func reconcileMultiSelectStateIfNeeded() {
        guard !isReconcilingMultiSelect else { return }
        let hasMismatch = tableView.visibleCells.contains { cell in
            guard let messageCell = cell as? MessageBaseCell else { return false }
            return messageCell.isMultiSelectCheckboxVisible != viewModel.isMultiSelectMode
        }
        guard hasMismatch else { return }
        isReconcilingMultiSelect = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isReconcilingMultiSelect = false
            UIView.performWithoutAnimation {
                self.updateVisibleCellsMultiSelectState()
            }
        }
    }

    internal func setContentBottomInset(_ inset: CGFloat) {
        let inset = inset.isFinite ? max(0, inset) : 0
        guard abs(inset - externalBottomInset) > Self.glueOffsetTolerance else { return }
        externalBottomInset = inset
        updateTongueBottomConstraint(isMultiSelect: viewModel.isMultiSelectMode)
        applyContentBottomInsets()
        if hasPerformedInitialScroll {
            updateFloatingEntryForScroll()
        }
    }

    private func updateTongueBottomConstraint(isMultiSelect: Bool) {
        let offset = -(Self.tongueBottomInset + externalBottomInset)
        tongueBottomToSafeAreaConstraint?.update(offset: offset)
        tongueBottomToMultiSelectBarConstraint?.update(offset: offset)
        if isMultiSelect {
            tongueBottomToSafeAreaConstraint?.deactivate()
            tongueBottomToMultiSelectBarConstraint?.activate()
        } else {
            tongueBottomToMultiSelectBarConstraint?.deactivate()
            tongueBottomToSafeAreaConstraint?.activate()
        }
    }

    private func syncMultiSelectBottomInsetIfNeeded() {
        let targetInset: CGFloat = viewModel.isMultiSelectMode ? multiSelectBar.frame.height : 0
        guard abs(targetInset - multiSelectBottomInset) > Self.glueOffsetTolerance else { return }
        multiSelectBottomInset = targetInset
        applyContentBottomInsets()
        if hasPerformedInitialScroll {
            updateFloatingEntryForScroll()
        }
    }

    private func applyContentBottomInsets() {
        let bottomInset = Self.bottomContentPadding + externalBottomInset + multiSelectBottomInset
        guard abs(tableView.contentInset.bottom - bottomInset) > Self.glueOffsetTolerance else { return }
        let previousOffset = tableView.contentOffset
        let shouldFollow = hasPerformedInitialScroll && !messages.isEmpty && isGluedToBottom
            && streamFollowSuppressedMsgID == nil && !isUserScrollSession
            && !tableView.isDragging && !tableView.isDecelerating && !viewModel.isMultiSelectMode
        let previousProgrammaticPin = isProgrammaticPin
        isProgrammaticPin = true
        defer { isProgrammaticPin = previousProgrammaticPin }
        tableView.contentInset.bottom = bottomInset
        tableView.verticalScrollIndicatorInsets.bottom = externalBottomInset + multiSelectBottomInset
        let minOffset = -tableView.adjustedContentInset.top
        let maxOffset = max(minOffset, tableView.contentSize.height - tableView.bounds.height + tableView.adjustedContentInset.bottom)
        let targetOffset: CGPoint
        if shouldFollow {
            targetOffset = CGPoint(x: previousOffset.x, y: maxOffset)
        } else if tableView.isDragging || tableView.isDecelerating {
            targetOffset = previousOffset
        } else {
            targetOffset = CGPoint(x: previousOffset.x, y: min(max(previousOffset.y, minOffset), maxOffset))
        }
        if tableView.contentOffset != targetOffset {
            tableView.setContentOffset(targetOffset, animated: false)
        }
    }

    private func applyJoinCallBannerTopInset(_ inset: CGFloat) {
        let target = inset.isFinite ? max(0, inset) : 0
        guard abs(tableView.contentInset.top - target) > Self.glueOffsetTolerance else { return }
        let previousOffset = tableView.contentOffset
        let previousTopInset = tableView.adjustedContentInset.top
        let shouldFollow = hasPerformedInitialScroll && !messages.isEmpty && isGluedToBottom
            && streamFollowSuppressedMsgID == nil && !isUserScrollSession
            && !tableView.isDragging && !tableView.isDecelerating && !viewModel.isMultiSelectMode
        let previousProgrammaticPin = isProgrammaticPin
        isProgrammaticPin = true
        defer { isProgrammaticPin = previousProgrammaticPin }
        tableView.contentInset.top = target
        tableView.verticalScrollIndicatorInsets.top = target
        let minOffset = -tableView.adjustedContentInset.top
        let maxOffset = max(minOffset, tableView.contentSize.height - tableView.bounds.height + tableView.adjustedContentInset.bottom)
        let targetOffset: CGPoint
        if shouldFollow {
            targetOffset = CGPoint(x: previousOffset.x, y: maxOffset)
        } else if tableView.isDragging || tableView.isDecelerating {
            targetOffset = previousOffset
        } else if previousOffset.y <= -previousTopInset + Self.glueOffsetTolerance {
            targetOffset = CGPoint(x: previousOffset.x, y: minOffset)
        } else {
            targetOffset = CGPoint(x: previousOffset.x, y: min(max(previousOffset.y, minOffset), maxOffset))
        }
        if tableView.contentOffset != targetOffset {
            tableView.setContentOffset(targetOffset, animated: false)
        }
    }

    private func updateLayoutForMultiSelectMode(_ isMultiSelect: Bool) {
        UIView.performWithoutAnimation {
            multiSelectBottomInset = isMultiSelect ? multiSelectBar.frame.height : 0
            applyContentBottomInsets()
            if isMultiSelect {
                revealMultiSelectAnchorAboveBar()
            }
            if hasPerformedInitialScroll {
                updateFloatingEntryForScroll()
            }
        }
    }

    private func revealMultiSelectAnchorAboveBar() {
        guard let anchorID = viewModel.multiSelectAnchorMessageID,
              let index = messages.firstIndex(where: { $0.msgID == anchorID }) else { return }
        let rowRect = tableView.rectForRow(at: IndexPath(row: index, section: 0))
        let visibleBottomY = tableView.contentOffset.y + tableView.bounds.height - tableView.contentInset.bottom
        guard rowRect.maxY > visibleBottomY else { return }
        let targetOffsetY = rowRect.maxY - tableView.bounds.height + tableView.contentInset.bottom
        let minOffsetY = -tableView.contentInset.top
        let maxOffsetY = max(minOffsetY, tableView.contentSize.height + tableView.contentInset.bottom - tableView.bounds.height)
        let clampedOffsetY = min(max(targetOffsetY, minOffsetY), maxOffsetY)
        guard clampedOffsetY > tableView.contentOffset.y else { return }
        tableView.setContentOffset(CGPoint(x: 0, y: clampedOffsetY), animated: false)
    }

    private func handleSingleMessageDelete(_ message: MessageInfo) {
        guard viewModel.config._isSupportDelete, messages.contains(where: { $0.msgID == message.msgID }) else { return }
        WindowAlertManager.shared.showAlert(
            message: LocalizedChatString("ConfirmDeleteMessage"),
            cancelText: LocalizedChatString("Cancel"),
            confirmText: LocalizedChatString("Confirm"),
            isDestructive: true,
            onConfirm: { [weak self] in
                self?.viewModel.deleteMessages([message])
            }
        )
    }

    private func handleMultiSelectDelete() {
        guard viewModel.config._isSupportDelete else { return }
        let selected = viewModel.getSelectedMessages()
        guard !selected.isEmpty else { return }
        WindowAlertManager.shared.showAlert(
            message: LocalizedChatString("ConfirmDeleteMessage"),
            cancelText: LocalizedChatString("Cancel"),
            confirmText: LocalizedChatString("Confirm"),
            isDestructive: true,
            onConfirm: { [weak self] in
                self?.viewModel.deleteMessages(selected) {
                    self?.viewModel.exitMultiSelectMode()
                }
            }
        )
    }

    private func handleMultiSelectForward(type: MessageForwardType) {
        guard viewModel.config._isSupportForward else { return }
        let selected = viewModel.getSelectedMessages()
        guard !selected.isEmpty else { return }
        if selected.contains(where: { $0.status != .sendSuccess }) {
            WindowToastManager.shared.show(
                LocalizedChatString("RelayUnsupportForward"),
                type: .error,
                duration: Self.toastShortDuration
            )
            return
        }
        if type == .separate && selected.count > Self.forwardSeparateCountLimit {
            WindowToastManager.shared.show(
                LocalizedChatString("RelayOneByOnyOverLimit"),
                type: .error,
                duration: Self.toastShortDuration
            )
            return
        }
        let selector = ForwardTargetSelectorViewController { [weak self] conversationIDs in
            self?.performForward(messages: selected, conversationIDs: conversationIDs, type: type)
        }
        findViewController()?.navigationController?.pushViewController(selector, animated: true)
    }

    private func applyMessageList(_ list: [MessageInfo]) {
        if listenController.state.isActive {
            let eligibleMessages = messagesForListening(from: list)
            listenController.updateValidMessageIDs(Set(eligibleMessages.map(\.msgID)))
        }
        if isApplyingRowUpdates {
            let shouldSchedule = pendingMessageList == nil
            pendingMessageList = list
            if shouldSchedule {
                DispatchQueue.main.async { [weak self] in
                    guard let self, let pending = self.pendingMessageList else { return }
                    self.pendingMessageList = nil
                    self.applyMessageList(pending)
                }
            }
            return
        }
        let receivedPlaceholder = list.contains { $0.msgID.hasPrefix(ChatbotPlaceholderMessageFactory.messageIDPrefix) }

        let list = list.filter { shouldDisplayMessage($0) }
        let keptPlaceholder = list.contains { $0.msgID.hasPrefix(ChatbotPlaceholderMessageFactory.messageIDPrefix) }
        if receivedPlaceholder || keptPlaceholder {
            NSLog("[ChatbotPlaceholderDiag] applyMessageList placeholder received=\(receivedPlaceholder) kept=\(keptPlaceholder) total=\(list.count)")
        }
        let oldMessages = messages

        var recalledNewMessageRemoved = false
        for message in list where message.status == .revoked {
            recalledNewMessageRemoved = floatingEntryController.onMessageRecalled(msgID: message.msgID) || recalledNewMessageRemoved
        }
        if recalledNewMessageRemoved {
            refreshTongue()
        }

        if let progressMsgIDs = mediaProgressOnlyChangedMsgIDs(old: oldMessages, new: list) {
            messages = list
            updateVisibleCellsMediaProgress(msgIDs: progressMsgIDs)
            return
        }

        if let reactionMsgIDs = reactionOnlyChangedMsgIDs(old: oldMessages, new: list) {
            messages = list
            updateVisibleCellsReaction(msgIDs: reactionMsgIDs)
            return
        }
        let anchor = topAnchor(using: oldMessages)
        let prepended = isPrepend(old: oldMessages, new: list)
        let wasLatestCompletelyVisible = isLatestMessageCompletelyVisible()
        let oldLatestMsgID = oldMessages.last?.msgID ?? ""
        let newLatestMsgID = list.last?.msgID ?? ""
        let latestMessageChanged = !oldLatestMsgID.isEmpty && !newLatestMsgID.isEmpty && oldLatestMsgID != newLatestMsgID

        let hasPendingJump = pendingScrollToQuoteInfo != nil || pendingFloatingScrollToMsgID != nil || pendingMentionSequence != nil

        if prepended, isUserScrollSession, !hasPendingJump, !scrollToLatestAfterReload {
            deferredPrependMessages = list
            return
        }
        deferredPrependMessages = nil

        isApplyingRowUpdates = true
        let updateOutcome = applyRowUpdates(from: oldMessages, to: list, allowIncremental: !prepended)
        if updateOutcome == .layoutChanged {
            tableView.layoutIfNeeded()
        }
        isApplyingRowUpdates = false

        completeInitialScrollAfterUserInteractionIfNeeded()
        if updateOutcome != .layoutChanged, hasPerformedInitialScroll, !scrollToLatestAfterReload, !hasPendingJump {
            if updateOutcome == .contentOnly {
                updateFloatingEntryForScroll()
            }
            return
        }

        if scrollToLatestAfterReload {
            scrollToLatestAfterReload = false
            scrollToBottom(animated: false)
            scheduleSettlePin()
        } else if let locateMsgID = pendingInitialLocateMsgID {
            if !isLoadingInitialLocation, !messages.contains(where: { $0.msgID == locateMsgID }) {
                pendingInitialLocateMsgID = nil
                pendingInitialScroll = true
                performInitialScrollToBottomIfNeeded()
                if window != nil {
                    showQuoteToast(LocalizedChatString("ReplyMessageNotFoundOriginMessage"))
                }
            } else {
                performInitialLocationIfNeeded()
            }
        } else if hasPendingJump {

        } else if !userHasInteracted {
            if !messages.isEmpty {
                if tableView.bounds.height > 0 {
                    let shouldAnimate = hasPerformedInitialScroll && latestMessageChanged && !oldMessages.isEmpty
                    scrollToBottom(animated: shouldAnimate)
                    if !shouldAnimate {
                        scheduleSettlePin()
                    }
                    hasPerformedInitialScroll = true
                } else {
                    pendingInitialScroll = true
                    setNeedsLayout()
                    DispatchQueue.main.async { [weak self] in
                        self?.performInitialScrollToBottomIfNeeded()
                    }
                }
            }
        } else if prepended, let anchor = anchor {
            restore(anchor: anchor)
        } else if !isUserScrollSession, !isLoadingNewer {
            let isOwnLatestMessage = list.last?.isSentBySelf == true
            var resumeFollow = false
            if latestMessageChanged, let newLatestMessage = list.last {
                if let suppressedMsgID = streamFollowSuppressedMsgID, newLatestMessage.msgID != suppressedMsgID {
                    resumeFollow = true
                } else if isStreamingMessage(newLatestMessage) {
                    resumeFollow = true
                }
            }
            if resumeFollow {
                streamFollowSuppressedMsgID = nil
            }
            if latestMessageChanged, isOwnLatestMessage || wasLatestCompletelyVisible || resumeFollow {
                scrollToBottom(animated: true)
                isGluedToBottom = true
            } else if !latestMessageChanged {
                if let latestMessage = list.last, isStreamingMessage(latestMessage) {
                    if streamFollowSuppressedMsgID == nil {
                        scrollToBottom(animated: false)
                        isGluedToBottom = true
                        scheduleSettlePin()
                    }
                } else if wasLatestCompletelyVisible {
                    scrollToBottom(animated: false)
                    isGluedToBottom = true
                    scheduleSettlePin()
                }
            }
        }
        performPendingQuoteScrollIfNeeded()
        performPendingFloatingScrollIfNeeded()
        performPendingMentionScrollIfNeeded()
        updateFloatingEntryForScroll()
        reconcileMultiSelectStateIfNeeded()
        DispatchQueue.main.async { [weak self] in
            self?.syncVisibleMessageReadReceipts()
        }
    }

    private func syncVisibleMessageReadReceipts() {
        guard let indexPaths = tableView.indexPathsForVisibleRows, !indexPaths.isEmpty else { return }
        let visibleMessages = indexPaths.compactMap { indexPath -> MessageInfo? in
            guard indexPath.row < messages.count else { return nil }
            return messages[indexPath.row]
        }
        viewModel.sendReadReceipts(for: visibleMessages)
    }

    private func performPendingMentionScrollIfNeeded() {
        guard let sequence = pendingMentionSequence,
              let index = messages.firstIndex(where: { $0.sequence == sequence }) else { return }
        pendingMentionSequence = nil
        let msgID = messages[index].msgID
        DispatchQueue.main.async { [weak self] in
            self?.scrollAndHighlight(msgID: msgID, at: index)
        }
    }

    private func performPendingQuoteScrollIfNeeded() {
        guard let quoteInfo = pendingScrollToQuoteInfo else {
            return
        }
        guard let index = indexOfLoadedQuoteTarget(quoteInfo) else {
            return
        }
        pendingScrollToQuoteInfo = nil
        let msgID = messages[index].msgID
        DispatchQueue.main.async { [weak self] in
            self?.scrollAndHighlight(msgID: msgID, at: index)
        }
    }

    private func performPendingFloatingScrollIfNeeded() {
        guard let msgID = pendingFloatingScrollToMsgID,
              let index = messages.firstIndex(where: { $0.msgID == msgID }) else { return }
        pendingFloatingScrollToMsgID = nil
        DispatchQueue.main.async { [weak self] in
            self?.scrollAndHighlight(msgID: msgID, at: index)
        }
    }

    private func isPrepend(old: [MessageInfo], new: [MessageInfo]) -> Bool {
        guard !old.isEmpty, new.count > old.count else { return false }
        return old.first?.msgID != new.first?.msgID
    }

    private struct RowUpdatePlan {
        var deletes: [IndexPath] = []
        var inserts: [IndexPath] = []
        var reloads: [IndexPath] = []
        var reconfigures: [(cell: UITableViewCell, newRow: Int)] = []

        var isEmpty: Bool {
            deletes.isEmpty && inserts.isEmpty && reloads.isEmpty && reconfigures.isEmpty
        }
    }

    private func messageFingerprint(_ message: MessageInfo) -> String {
        [
            message.msgID,
            String(message.status.rawValue),
            String(describing: message.timestamp),
            String(describing: message.sequence),
            String(reflecting: message.from),
            message.to,
            String(message.isSentBySelf),
            String(message.messageType.rawValue),
            String(reflecting: message.messagePayload),
            String(message.uploadMediaProgress),
            String(message.downloadMediaProgress),
            String(reflecting: message.atUserList),
            String(reflecting: message.quoteInfo),
            String(message.isPinned),
            String(message.needReadReceipt),
            String(reflecting: message.readReceiptInfo),
            String(message.isExtensionEnabled),
            String(reflecting: message.extensionList),
            String(reflecting: message.reactionList),
            String(reflecting: message.revokerInfo),
            String(describing: message.revokeReason)
        ].joined(separator: "\u{1F}")
    }

    private enum RowUpdateOutcome {
        case unchanged
        case contentOnly
        case layoutChanged
    }

    private func applyRowUpdates(from oldMessages: [MessageInfo], to newMessages: [MessageInfo], allowIncremental: Bool) -> RowUpdateOutcome {
        let newFingerprints = Dictionary(
            newMessages.map { ($0.msgID, messageFingerprint($0)) },
            uniquingKeysWith: { first, _ in first }
        )
        let oldFingerprints = messageFingerprints
        messageFingerprints = newFingerprints
        guard allowIncremental,
              tableView.window != nil,
              !tableView.hasUncommittedUpdates,
              let plan = makeRowUpdatePlan(
                old: oldMessages,
                new: newMessages,
                oldFingerprints: oldFingerprints,
                newFingerprints: newFingerprints
              ) else {
            messages = newMessages
            tableView.reloadData()
            return .layoutChanged
        }
        guard !plan.isEmpty else {
            messages = newMessages
            return .unchanged
        }
        for indexPath in plan.deletes where indexPath.row < oldMessages.count {
            rowHeightCache.removeValue(forKey: oldMessages[indexPath.row].msgID)
        }
        for indexPath in plan.reloads where indexPath.row < oldMessages.count {
            rowHeightCache.removeValue(forKey: oldMessages[indexPath.row].msgID)
        }
        if hasPerformedInitialScroll,
           plan.deletes.isEmpty,
           !plan.inserts.isEmpty,
           plan.inserts.count <= Self.maxAnimatedInsertBatchCount {
            let tailStart = newMessages.count - plan.inserts.count
            if plan.inserts.allSatisfy({ $0.row >= tailStart && $0.row < newMessages.count }) {
                let insertedIDs = plan.inserts.map { newMessages[$0.row].msgID }.filter { !$0.isEmpty }
                pendingAnimatedInsertMsgIDs.formUnion(insertedIDs)
                if !insertedIDs.isEmpty {
                    let cleanupIDs = Set(insertedIDs)
                    DispatchQueue.main.asyncAfter(deadline: .now() + Self.scrollAnimationFallbackDelay) { [weak self] in
                        self?.pendingAnimatedInsertMsgIDs.subtract(cleanupIDs)
                    }
                }
            }
        }
        let hasStructuralChange = !plan.deletes.isEmpty || !plan.inserts.isEmpty || !plan.reloads.isEmpty
        var didChangeLayout = hasStructuralChange
        UIView.performWithoutAnimation {
            if !hasStructuralChange {
                messages = newMessages
            } else {
                tableView.performBatchUpdates {
                    messages = newMessages
                    tableView.deleteRows(at: plan.deletes, with: .none)
                    tableView.insertRows(at: plan.inserts, with: .none)
                    tableView.reloadRows(at: plan.reloads, with: .none)
                }
            }
            guard !plan.reconfigures.isEmpty else { return }
            var staleRows: [IndexPath] = []
            var needsHeightUpdate = false
            let fitTargetSize = CGSize(width: tableView.bounds.width, height: UIView.layoutFittingCompressedSize.height)
            for item in plan.reconfigures {
                if tableView.indexPath(for: item.cell)?.row == item.newRow {
                    let previousHeight = item.cell.contentView.bounds.height > 0 ? item.cell.contentView.bounds.height : item.cell.bounds.height
                    configureDisplayedCell(item.cell, at: item.newRow)
                    if fitTargetSize.width > 0 {
                        let fittedHeight = item.cell.contentView.systemLayoutSizeFitting(
                            fitTargetSize,
                            withHorizontalFittingPriority: .required,
                            verticalFittingPriority: .fittingSizeLevel
                        ).height
                        if abs(fittedHeight - previousHeight) > Self.glueOffsetTolerance {
                            needsHeightUpdate = true
                            if item.newRow < newMessages.count {
                                rowHeightCache[newMessages[item.newRow].msgID] = fittedHeight
                            }
                        }
                    } else {
                        needsHeightUpdate = true
                        if item.newRow < newMessages.count {
                            rowHeightCache.removeValue(forKey: newMessages[item.newRow].msgID)
                        }
                    }
                } else {
                    staleRows.append(IndexPath(row: item.newRow, section: 0))
                    if item.newRow < newMessages.count {
                        rowHeightCache.removeValue(forKey: newMessages[item.newRow].msgID)
                    }
                }
            }
            if !staleRows.isEmpty || needsHeightUpdate {
                didChangeLayout = true
                tableView.performBatchUpdates {
                    if !staleRows.isEmpty {
                        tableView.reloadRows(at: staleRows, with: .none)
                    }
                }
            }
        }
        return didChangeLayout ? .layoutChanged : .contentOnly
    }

    private func makeRowUpdatePlan(old: [MessageInfo],
                                   new: [MessageInfo],
                                   oldFingerprints: [String: String],
                                   newFingerprints: [String: String]) -> RowUpdatePlan? {
        guard !old.isEmpty, !new.isEmpty, messages.count == old.count,
              tableView.numberOfRows(inSection: 0) == old.count else { return nil }
        let oldIDs = old.map(\.msgID)
        let newIDs = new.map(\.msgID)
        let oldIDSet = Set(oldIDs)
        let newIDSet = Set(newIDs)
        guard oldIDSet.count == oldIDs.count, newIDSet.count == newIDs.count else { return nil }
        guard oldIDs.filter(newIDSet.contains) == newIDs.filter(oldIDSet.contains) else { return nil }

        var plan = RowUpdatePlan()
        var oldIndexByID: [String: Int] = [:]
        for (index, msgID) in oldIDs.enumerated() {
            oldIndexByID[msgID] = index
            if !newIDSet.contains(msgID) {
                plan.deletes.append(IndexPath(row: index, section: 0))
            }
        }
        for (newIndex, message) in new.enumerated() {
            guard let oldIndex = oldIndexByID[message.msgID] else {
                plan.inserts.append(IndexPath(row: newIndex, section: 0))
                continue
            }
            let contentChanged = oldFingerprints[message.msgID] != newFingerprints[message.msgID]
            let timeChanged = viewModel.messageTimeString(at: oldIndex, in: old)
                != viewModel.messageTimeString(at: newIndex, in: new)
            guard contentChanged || timeChanged else { continue }
            let oldIndexPath = IndexPath(row: oldIndex, section: 0)
            if reuseIdentifier(for: old[oldIndex]) == reuseIdentifier(for: message),
               let cell = tableView.cellForRow(at: oldIndexPath) {
                plan.reconfigures.append((cell, newIndex))
            } else {
                plan.reloads.append(oldIndexPath)
            }
        }
        guard old.count - plan.deletes.count + plan.inserts.count == new.count else { return nil }
        return plan
    }

    private func reuseIdentifier(for message: MessageInfo) -> String {
        let kind = MessageCellRegistry.shared.renderKind(for: message)
        return MessageCellRegistry.shared.reuseIdentifier(for: kind)
    }

    private func configureDisplayedCell(_ cell: UITableViewCell, at row: Int) {
        guard row < messages.count else { return }
        let message = messages[row]
        let kind = MessageCellRegistry.shared.renderKind(for: message)
        let timeString = viewModel.messageTimeString(at: row, in: messages)
        switch kind {
        case .systemTip, .revoked:
            guard let cell = cell as? MessageCenteredTextCell else { return }
            configureCenteredTextCell(cell, message: message, kind: kind, timeString: timeString)
        case .bubble(let contentKind):
            guard let cell = cell as? MessageBaseCell else { return }
            configureBubbleCell(cell, message: message, contentKind: contentKind, timeString: timeString)
        case .custom(let businessID):
            guard let cell = cell as? MessageBaseCell else { return }
            configureBubbleCell(cell, message: message, contentKind: .custom(businessID), timeString: timeString)
        }
    }

    private func isStreamingMessage(_ message: MessageInfo) -> Bool {
        guard case .stream(let payload) = message.messagePayload else { return false }
        return !payload.isStreamEnded
    }

    private func topAnchor(using currentMessages: [MessageInfo]) -> (msgID: String, delta: CGFloat)? {
        guard let indexPath = tableView.indexPathsForVisibleRows?.first,
              indexPath.row < currentMessages.count else { return nil }
        let msgID = currentMessages[indexPath.row].msgID
        guard !msgID.isEmpty else { return nil }
        let rect = tableView.rectForRow(at: indexPath)
        return (msgID, rect.minY - tableView.contentOffset.y)
    }

    private func restore(anchor: (msgID: String, delta: CGFloat)) {
        guard let index = messages.firstIndex(where: { $0.msgID == anchor.msgID }) else { return }
        let rect = tableView.rectForRow(at: IndexPath(row: index, section: 0))
        var offset = tableView.contentOffset
        offset.y = max(rect.minY - anchor.delta, 0)
        tableView.setContentOffset(offset, animated: false)
    }

    private func distanceFromBottom() -> CGFloat {
        let minOffset = -tableView.adjustedContentInset.top
        let maxOffset = max(minOffset, tableView.contentSize.height - tableView.bounds.height + tableView.adjustedContentInset.bottom)
        return maxOffset - tableView.contentOffset.y
    }

    private func isNearBottom() -> Bool {
        distanceFromBottom() <= Self.nearBottomThreshold
    }

    private func recordVisibleRowHeights() {
        for cell in tableView.visibleCells {
            guard let indexPath = tableView.indexPath(for: cell),
                  indexPath.row < messages.count else { continue }
            let msgID = messages[indexPath.row].msgID
            let height = cell.bounds.height
            if !msgID.isEmpty, height > 0 {
                rowHeightCache[msgID] = height
            }
        }
    }

    private func animatePendingVisibleIncomingCells() {
        guard !pendingAnimatedInsertMsgIDs.isEmpty else { return }
        for cell in tableView.visibleCells {
            guard let indexPath = tableView.indexPath(for: cell),
                  indexPath.row < messages.count else { continue }
            let msgID = messages[indexPath.row].msgID
            if !msgID.isEmpty, pendingAnimatedInsertMsgIDs.remove(msgID) != nil {
                animateIncomingCell(cell)
            }
        }
    }

    private func scrollToBottom(animated: Bool) {
        guard !messages.isEmpty else { return }
        let lastIndex = IndexPath(row: messages.count - 1, section: 0)
        if animated, tableView.window != nil {
            let startOffset = tableView.contentOffset
            let lastMsgID = messages[lastIndex.row].msgID
            let shouldMeasure = rowHeightCache[lastMsgID] == nil || !isRowFullyVisible(lastIndex.row)
            let finalMaxOffset: CGFloat
            if shouldMeasure {
                let previousProgrammaticPin = isProgrammaticPin
                isProgrammaticPin = true
                isMeasuringLayout = true
                var measuredFinalOffset = startOffset.y
                UIView.performWithoutAnimation {
                    tableView.scrollToRow(at: lastIndex, at: .bottom, animated: false)
                    tableView.layoutIfNeeded()
                    recordVisibleRowHeights()
                    let minOffset = -tableView.adjustedContentInset.top
                    let measuredMax = max(minOffset, tableView.contentSize.height - tableView.bounds.height + tableView.adjustedContentInset.bottom)
                    if abs(measuredMax - tableView.contentOffset.y) > Self.glueOffsetTolerance {
                        tableView.setContentOffset(CGPoint(x: 0, y: measuredMax), animated: false)
                        tableView.layoutIfNeeded()
                        recordVisibleRowHeights()
                    }
                    measuredFinalOffset = max(minOffset, tableView.contentSize.height - tableView.bounds.height + tableView.adjustedContentInset.bottom)
                    tableView.setContentOffset(startOffset, animated: false)
                }
                isMeasuringLayout = false
                isProgrammaticPin = previousProgrammaticPin
                finalMaxOffset = measuredFinalOffset
            } else {
                tableView.layoutIfNeeded()
                let minOffset = -tableView.adjustedContentInset.top
                finalMaxOffset = max(minOffset, tableView.contentSize.height - tableView.bounds.height + tableView.adjustedContentInset.bottom)
            }
            isGluedToBottom = true
            animatePendingVisibleIncomingCells()
            guard abs(finalMaxOffset - startOffset.y) > Self.glueOffsetTolerance else {
                isAnimatingScrollToBottom = false
                return
            }
            scrollAnimationGeneration += 1
            let generation = scrollAnimationGeneration
            isAnimatingScrollToBottom = true
            let previousProgrammaticPin = isProgrammaticPin
            isProgrammaticPin = true
            tableView.setContentOffset(CGPoint(x: 0, y: finalMaxOffset), animated: true)
            isProgrammaticPin = previousProgrammaticPin
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.scrollAnimationFallbackDelay) { [weak self] in
                guard let self, self.scrollAnimationGeneration == generation, self.isAnimatingScrollToBottom else { return }
                self.isAnimatingScrollToBottom = false
                self.pinToBottomIfFollowing()
            }
            return
        }
        scrollAnimationGeneration += 1
        isAnimatingScrollToBottom = false
        let previousProgrammaticPin = isProgrammaticPin
        isProgrammaticPin = true
        defer { isProgrammaticPin = previousProgrammaticPin }
        if !isRowVisible(lastIndex.row) {
            tableView.scrollToRow(at: lastIndex, at: .bottom, animated: false)
        }
        tableView.layoutIfNeeded()
        recordVisibleRowHeights()
        let minOffset = -tableView.adjustedContentInset.top
        let maxOffset = max(minOffset, tableView.contentSize.height - tableView.bounds.height + tableView.adjustedContentInset.bottom)
        if abs(maxOffset - tableView.contentOffset.y) > Self.glueOffsetTolerance {
            tableView.setContentOffset(CGPoint(x: 0, y: maxOffset), animated: false)
        }
        isGluedToBottom = true
    }

    private func handleContentLayout() {
        reconcileMultiSelectStateIfNeeded()
        let contentHeight = tableView.contentSize.height
        let previousHeight = lastKnownContentHeight
        lastKnownContentHeight = contentHeight
        guard !isApplyingRowUpdates, !isProgrammaticPin, !isAnimatingScrollToBottom else { return }
        guard contentHeight > previousHeight, previousHeight > 0 else { return }
        pinToBottomIfFollowing()
    }

    private func pinToBottomIfFollowing() {
        guard hasPerformedInitialScroll, !messages.isEmpty else { return }
        guard !isApplyingRowUpdates, !isProgrammaticPin, !isAnimatingScrollToBottom else { return }
        guard isGluedToBottom, streamFollowSuppressedMsgID == nil else { return }
        guard !isUserScrollSession, !tableView.isDragging, !tableView.isDecelerating else { return }
        let previousProgrammaticPin = isProgrammaticPin
        isProgrammaticPin = true
        defer { isProgrammaticPin = previousProgrammaticPin }
        tableView.layoutIfNeeded()
        let minOffset = -tableView.adjustedContentInset.top
        let maxOffset = max(minOffset, tableView.contentSize.height - tableView.bounds.height + tableView.adjustedContentInset.bottom)
        guard abs(maxOffset - tableView.contentOffset.y) > Self.glueOffsetTolerance else { return }
        tableView.setContentOffset(CGPoint(x: 0, y: maxOffset), animated: false)
    }

    private func scheduleSettlePin() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            pinToBottomIfFollowing()
            DispatchQueue.main.async { [weak self] in
                self?.pinToBottomIfFollowing()
            }
        }
    }

    private func handleStreamingContentDidGrow() {
        scheduleSettlePin()
    }

    private func glueContentToBottomForBoundsChange() {
        let newHeight = tableView.bounds.height
        let oldHeight = lastTableBoundsHeight
        lastTableBoundsHeight = newHeight
        let newWidth = tableView.bounds.width
        if lastTableBoundsWidth > 0, abs(newWidth - lastTableBoundsWidth) > Self.glueOffsetTolerance {
            rowHeightCache.removeAll()
        }
        lastTableBoundsWidth = newWidth
        guard oldHeight > 0, newHeight > 0, newHeight != oldHeight, !messages.isEmpty else { return }
        let minOffset = -tableView.adjustedContentInset.top
        let maxOffset = max(minOffset, tableView.contentSize.height - newHeight + tableView.adjustedContentInset.bottom)
        let shouldFollow = hasPerformedInitialScroll && isGluedToBottom
            && streamFollowSuppressedMsgID == nil && !isUserScrollSession
            && !tableView.isDragging && !tableView.isDecelerating
        let targetY: CGFloat
        if shouldFollow {
            targetY = maxOffset
        } else {
            let delta = newHeight - oldHeight
            guard delta < 0 else { return }
            let oldMaxOffset = max(minOffset, tableView.contentSize.height - oldHeight + tableView.adjustedContentInset.bottom)
            guard oldMaxOffset - tableView.contentOffset.y <= Self.nearBottomThreshold else { return }
            targetY = min(max(tableView.contentOffset.y - delta, minOffset), maxOffset)
        }
        if abs(targetY - tableView.contentOffset.y) > Self.glueOffsetTolerance {
            let previousProgrammaticPin = isProgrammaticPin
            isProgrammaticPin = true
            defer { isProgrammaticPin = previousProgrammaticPin }
            tableView.setContentOffset(CGPoint(x: 0, y: targetY), animated: false)
        }
    }

    private func performInitialLocationIfNeeded() {
        guard !isLoadingInitialLocation, let msgID = pendingInitialLocateMsgID,
              !isApplyingRowUpdates, tableView.bounds.height > 0,
              let index = messages.firstIndex(where: { $0.msgID == msgID }) else { return }
        pendingInitialLocateMsgID = nil
        scrollAndHighlight(msgID: msgID, at: index)
        updateFloatingEntryForScroll()
    }

    private func completeInitialScrollAfterUserInteractionIfNeeded() {
        guard userHasInteracted, !hasPerformedInitialScroll, pendingInitialLocateMsgID == nil,
              !isApplyingRowUpdates, !messages.isEmpty, tableView.bounds.height > 0 else { return }
        hasPerformedInitialScroll = true
        pendingInitialScroll = false
        isGluedToBottom = isNearBottom()
    }

    private func performInitialScrollToBottomIfNeeded() {
        guard pendingInitialLocateMsgID == nil, pendingInitialScroll, !hasPerformedInitialScroll,
              !messages.isEmpty, tableView.bounds.height > 0 else { return }
        scrollToBottom(animated: false)
        hasPerformedInitialScroll = true
        pendingInitialScroll = false
        updateFloatingEntryForScroll()
    }

    private func updateVisibleCellsMultiSelectState() {
        for case let cell as MessageBaseCell in tableView.visibleCells {
            guard let indexPath = tableView.indexPath(for: cell),
                  indexPath.row < messages.count else { continue }
            let message = messages[indexPath.row]
            cell.updateMultiSelectState(
                isMultiSelectMode: viewModel.isMultiSelectMode,
                isSelected: viewModel.isSelected(message)
            )
        }
    }

    private func updateVisibleCellsAuxiliaryTextState() {
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            UIView.performWithoutAnimation {
                self.tableView.beginUpdates()
                for case let cell as MessageBaseCell in self.tableView.visibleCells {
                    guard let indexPath = self.tableView.indexPath(for: cell),
                          indexPath.row < self.messages.count else { continue }
                    let message = self.messages[indexPath.row]
                    let state = self.viewModel.auxiliaryTextState(for: message)
                    cell.updateAuxiliaryTextState(state: state)
                }
                self.tableView.endUpdates()
                self.tableView.layoutIfNeeded()
            }
        }
    }

    private func mediaProgressOnlyChangedMsgIDs(old: [MessageInfo], new: [MessageInfo]) -> Set<String>? {
        guard !new.isEmpty, old.count == new.count else { return nil }
        var changed: Set<String> = []
        for (o, n) in zip(old, new) {
            guard o.msgID == n.msgID, o.status == n.status else { return nil }
            guard !mediaPayloadChanged(o, n) else { return nil }
            if o.uploadMediaProgress != n.uploadMediaProgress || o.downloadMediaProgress != n.downloadMediaProgress {
                changed.insert(n.msgID)
            }
        }
        return changed.isEmpty ? nil : changed
    }

    private func mediaPayloadChanged(_ old: MessageInfo, _ new: MessageInfo) -> Bool {
        guard isMediaPayload(old.messagePayload) || isMediaPayload(new.messagePayload) else { return false }
        return String(describing: old.messagePayload) != String(describing: new.messagePayload)
    }

    private func isMediaPayload(_ payload: MessagePayload?) -> Bool {
        switch payload {
        case .image?, .video?, .audio?, .file?:
            return true
        default:
            return false
        }
    }

    private func updateVisibleCellsMediaProgress(msgIDs: Set<String>) {
        for case let cell as MessageBaseCell in tableView.visibleCells {
            guard let indexPath = tableView.indexPath(for: cell),
                  indexPath.row < messages.count else { continue }
            let message = messages[indexPath.row]
            guard msgIDs.contains(message.msgID) else { continue }
            cell.updateMediaProgressIfNeeded(message)
        }
    }

    private func reactionOnlyChangedMsgIDs(old: [MessageInfo], new: [MessageInfo]) -> Set<String>? {
        guard !new.isEmpty, old.count == new.count else { return nil }
        var changed: Set<String> = []
        for (o, n) in zip(old, new) {
            guard o.msgID == n.msgID else { return nil }
            guard !mediaPayloadChanged(o, n) else { return nil }
            if !reactionListsEqual(o.reactionList, n.reactionList) {
                changed.insert(n.msgID)
            }
        }
        return changed.isEmpty ? nil : changed
    }

    private func reactionListsEqual(_ a: [MessageReaction], _ b: [MessageReaction]) -> Bool {
        guard a.count == b.count else { return false }
        for (ra, rb) in zip(a, b) {
            if ra.reactionID != rb.reactionID
                || ra.totalUserCount != rb.totalUserCount
                || ra.reactedByMyself != rb.reactedByMyself
                || ra.partialUserList.count != rb.partialUserList.count {
                return false
            }
            for (ua, ub) in zip(ra.partialUserList, rb.partialUserList) {
                if ua.userID != ub.userID || ua.nickname != ub.nickname {
                    return false
                }
            }
        }
        return true
    }

    private func updateVisibleCellsReaction(msgIDs: Set<String>) {
        guard !msgIDs.isEmpty else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }

            for msgID in msgIDs {
                self.rowHeightCache.removeValue(forKey: msgID)
            }
            let wasNearBottom = self.isNearBottom()

            var newlyShownReactionBars: [MessageReactionBarView] = []
            UIView.performWithoutAnimation {
                self.tableView.beginUpdates()
                for case let cell as MessageBaseCell in self.tableView.visibleCells {
                    guard let indexPath = self.tableView.indexPath(for: cell),
                          indexPath.row < self.messages.count else { continue }
                    let message = self.messages[indexPath.row]
                    guard msgIDs.contains(message.msgID) else { continue }
                    let wasHidden = cell.reactionBar.isHidden
                    cell.updateReaction(message: message)
                    if wasHidden, !cell.reactionBar.isHidden {
                        cell.reactionBar.alpha = 0
                        newlyShownReactionBars.append(cell.reactionBar)
                    }
                }
                self.tableView.endUpdates()
                self.tableView.layoutIfNeeded()
            }
            if wasNearBottom, !self.isUserScrollSession {
                self.scrollToBottom(animated: false)
            }
            guard !newlyShownReactionBars.isEmpty else { return }
            UIView.animate(withDuration: Self.reactionBarFadeDuration) {
                for bar in newlyShownReactionBars {
                    bar.alpha = 1
                }
            }
        }
    }

    private func isLeft(for message: MessageInfo) -> Bool {
        switch viewModel.config._alignment {
        case .left: return true
        case .right: return false
        case .twoSided: return !message.isSentBySelf
        }
    }

    private func makeContext(for message: MessageInfo) -> MessageContentContext {
        return MessageContentContext(
            config: viewModel.config,
            isLeft: isLeft(for: message),
            isSelf: message.isSentBySelf,
            isGroupChat: viewModel.isGroupChat,
            isMultiSelectMode: viewModel.isMultiSelectMode,
            messageListStore: viewModel.messageListStore,
            onMediaTap: { [weak self] tapped in self?.presentImageViewer(for: tapped) },
            onMergedMessageTap: { [weak self] tapped in
                guard tapped.status != .violation else { return }
                self?.openMergedDetail(tapped)
            },
            conversationID: viewModel.conversationID,
            audioPlaybackScope: audioPlaybackScope
        )
    }

    private func openMergedDetail(_ message: MessageInfo) {
        let detail = MergedMessageDetailViewController(mergedMessage: message, conversationID: viewModel.conversationID)
        findViewController()?.navigationController?.pushViewController(detail, animated: true)
    }

    private func presentImageViewer(for message: MessageInfo) {
        let provider = ImageViewerDataProvider(
            conversationID: viewModel.conversationID,
            currentMessage: messages.first { $0.msgID == message.msgID } ?? message,
            liveMessagesPublisher: viewModel.$messageList.eraseToAnyPublisher()
        )
        provider.loadInitial { [weak self] elements, index in
            guard let self = self, !elements.isEmpty else { return }
            let viewer = ImageViewerController(elements: elements, initialIndex: index, provider: provider)
            self.findViewController()?.present(viewer, animated: true)
        }
    }

    private func presentReadReceiptDetail(message: MessageInfo) {
        let detail = MessageReadReceiptViewController(
            message: message,
            actionStore: MessageActionStore.create(message: message),
            onUserClick: { [weak self] userID in self?.onUserClick?(userID) }
        )
        findViewController()?.navigationController?.pushViewController(detail, animated: true)
    }

    private func handleBubbleLongPress(_ message: MessageInfo, bubbleFrameInWindow: CGRect) {
        NSLog("[LongPressDebug] list handler, isMultiSelectMode=\(viewModel.isMultiSelectMode)")
        guard !viewModel.isMultiSelectMode else { return }

        let latestMessage = messages.first(where: { $0.msgID == message.msgID }) ?? message
        MessageActionMenuController.shared.show(
            for: latestMessage,
            bubbleFrameInWindow: bubbleFrameInWindow,
            config: viewModel.config,
            conversationID: viewModel.conversationID,
            auxiliaryHiddenIDs: viewModel.hiddenAuxiliaryTextIDs,
            source: self
        )
    }

    private func handleQuotePreviewTap(_ hostMessage: MessageInfo) {
        guard let quoteInfo = hostMessage.quoteInfo else { return }
        if viewModel.isQuotedOriginalUnreachable(quoteInfo) {
            showQuoteToast(LocalizedChatString("ReplyMessageNotFoundOriginMessage"))
            return
        }
        if let index = indexOfLoadedQuoteTarget(quoteInfo) {
            let msgID = messages[index].msgID
            if isRowFullyVisible(index) {
                highlightOnly(msgID: msgID, at: index)
                return
            }
            floatingEntryController.onQuoteNavigated(returnMessage: hostMessage)
            refreshTongue()
            scrollAndHighlight(msgID: msgID, at: index)
            return
        }
        if let rawMessage = rawQuoteTargetMessage(quoteInfo), isMessageExcludedFromDisplay(rawMessage) {
            showQuoteToast(LocalizedChatString("QuoteOriginalFiltered"))
            return
        }
        let hasUsableAnchor = viewModel.isGroupChat ? quoteInfo.sequence > 0 : quoteInfo.timestamp > 0
        guard hasUsableAnchor else { return }
        pendingScrollToQuoteInfo = quoteInfo
        viewModel.loadMessagesAroundMessage(quoteCursorMessage(quoteInfo)) { [weak self] in
            self?.handleQuoteAroundLoadCompleted(quoteInfo, hostMessage: hostMessage)
        }
    }

    private func indexOfLoadedQuoteTarget(_ quoteInfo: MessageQuoteInfo) -> Int? {
        if !quoteInfo.msgID.isEmpty,
           let index = messages.firstIndex(where: { $0.msgID == quoteInfo.msgID }) {
            return index
        }
        guard quoteInfo.sequence > 0 else { return nil }
        return messages.firstIndex(where: { $0.sequence == quoteInfo.sequence })
    }

    private func rawQuoteTargetMessage(_ quoteInfo: MessageQuoteInfo) -> MessageInfo? {
        if !quoteInfo.msgID.isEmpty,
           let message = viewModel.messageList.first(where: { $0.msgID == quoteInfo.msgID }) {
            return message
        }
        guard quoteInfo.sequence > 0 else { return nil }
        return viewModel.messageList.first(where: { $0.sequence == quoteInfo.sequence })
    }

    private func quoteCursorMessage(_ quoteInfo: MessageQuoteInfo) -> MessageInfo {
        var cursor = MessageInfo()
        cursor.msgID = quoteInfo.msgID
        if viewModel.isGroupChat {
            cursor.sequence = quoteInfo.sequence
        } else {
            cursor.timestamp = quoteInfo.timestamp
        }
        return cursor
    }

    private func handleQuoteAroundLoadCompleted(_ quoteInfo: MessageQuoteInfo, hostMessage: MessageInfo) {
        guard let rawMessage = rawQuoteTargetMessage(quoteInfo) else {
            pendingScrollToQuoteInfo = nil
            showQuoteToast(LocalizedChatString("ReplyMessageNotFoundOriginMessage"))
            return
        }
        if isMessageExcludedFromDisplay(rawMessage) {
            pendingScrollToQuoteInfo = nil
            showQuoteToast(LocalizedChatString("QuoteOriginalFiltered"))
            return
        }
        floatingEntryController.onQuoteNavigated(returnMessage: hostMessage)
        refreshTongue()
        performPendingQuoteScrollIfNeeded()
    }

    private func showQuoteToast(_ text: String) {
        WindowToastManager.shared.show(text, type: .info, duration: Self.toastLongDuration)
    }

    private func isMessageExcludedFromDisplay(_ message: MessageInfo) -> Bool {
        if ChatbotMessageVisibilityPolicy.shouldHide(message) { return true }
        if viewModel.config._messageExclusionMatchers.contains(where: { $0(message) }) { return true }
        guard message.messageType == .custom,
              let callModel = CallMessageParser.parse(message) else { return false }
        return callModel.isExcludeFromHistory
    }

    private var occludedBottomHeight: CGFloat {
        externalBottomInset + multiSelectBottomInset
    }

    private func visibleTableViewportHeight() -> CGFloat {
        max(tableView.bounds.height - occludedBottomHeight, 0)
    }

    private func updateFloatingEntryForScroll() {
        floatingEntryController.onMentionTargetVisibilityChanged(currentMentionTargetVisibility())
        floatingEntryController.onScroll(
            distanceFromLatest: distanceFromLatestMessage(),
            viewportHeight: visibleTableViewportHeight(),
            isLatestCompletelyVisible: isLatestMessageCompletelyVisible(),
            isReturnMessageCompletelyVisible: isBackToQuoteReturnMessageCompletelyVisible()
        )
        refreshTongue()
    }

    private func refreshTongue() {
        guard let entry = floatingEntryController.currentEntry() else {
            tongueView.isHidden = true
            return
        }
        tongueView.configure(entry: entry)
        tongueView.isHidden = false
    }

    private func distanceFromLatestMessage() -> CGFloat {
        if isLatestMessageCompletelyVisible() { return 0 }
        let visibleBottomY = tableView.contentOffset.y + tableView.bounds.height - occludedBottomHeight
        return max(tableView.contentSize.height - visibleBottomY, 0)
    }

    private func isLatestMessageCompletelyVisible() -> Bool {
        guard !messages.isEmpty else { return true }
        let visibleBottomY = tableView.contentOffset.y + tableView.bounds.height - occludedBottomHeight
        let distanceFromBottom = tableView.contentSize.height - visibleBottomY
        return distanceFromBottom <= Self.latestFullyVisibleThreshold
    }

    private func currentMentionTargetVisibility() -> MessageListMentionTargetVisibility {
        guard let target = floatingEntryController.currentMentionTarget() else { return .unknown }
        return mentionTargetVisibility(target)
    }

    private func mentionTargetVisibility(_ target: MessageListMentionTarget) -> MessageListMentionTargetVisibility {
        guard let index = messages.firstIndex(where: { $0.sequence == target.sequence }) else {
            return messages.isEmpty ? .unknown : .hidden
        }
        return isRowVisible(index) ? .visible : .hidden
    }

    private func isRowVisible(_ index: Int) -> Bool {
        let indexPath = IndexPath(row: index, section: 0)
        return tableView.indexPathsForVisibleRows?.contains(indexPath) ?? false
    }

    private func isBackToQuoteReturnMessageCompletelyVisible() -> Bool {
        guard let msgID = floatingEntryController.currentBackToQuoteReturnMessage()?.msgID, !msgID.isEmpty,
              let index = messages.firstIndex(where: { $0.msgID == msgID }) else {
            return false
        }
        return isRowFullyVisible(index)
    }

    private func isRowFullyVisible(_ index: Int) -> Bool {
        let indexPath = IndexPath(row: index, section: 0)
        guard let visible = tableView.indexPathsForVisibleRows, visible.contains(indexPath) else { return false }
        let rect = tableView.rectForRow(at: indexPath)
        let viewport = CGRect(x: 0, y: tableView.contentOffset.y,
                              width: tableView.bounds.width, height: visibleTableViewportHeight())
        return viewport.contains(rect)
    }

    @objc private func handleTableViewTap() {
        window?.endEditing(true)

        NotificationCenter.default.post(name: MessageListView.blankAreaClickNotification, object: nil)

        listenPlaybackBar.collapse()
    }

    @objc private func handleTongueTap() {
        guard let entry = floatingEntryController.currentEntry() else { return }
        floatingEntryController.consume(entry)
        refreshTongue()
        switch entry {
        case .backToLatest:
            handleBackToLatest()
        case .newMessages(_, let firstMessage):
            handleNewMessages(firstMessage: firstMessage)
        case .mention(let target):
            handleMention(target)
        case .backToQuote(let returnMessage):
            handleBackToQuote(returnMessage)
        }
    }

    private func handleBackToLatest() {
        isGluedToBottom = true
        streamFollowSuppressedMsgID = nil
        if viewModel.hasMoreNewerMessage {
            scrollToLatestAfterReload = true
            viewModel.reloadLatestMessages { [weak self] success in
                if !success {
                    self?.scrollToLatestAfterReload = false
                }
            }
        } else {
            scrollToBottom(animated: true)
        }
    }

    private func handleNewMessages(firstMessage: MessageInfo) {
        let msgID = firstMessage.msgID
        guard !msgID.isEmpty else { return }
        if let index = messages.firstIndex(where: { $0.msgID == msgID }) {
            scrollAndHighlight(msgID: msgID, at: index)
        } else {
            pendingFloatingScrollToMsgID = msgID
            viewModel.loadMessagesAroundMessage(firstMessage)
        }
    }

    private func handleMention(_ target: MessageListMentionTarget) {
        if let index = messages.firstIndex(where: { $0.sequence == target.sequence }) {
            scrollAndHighlight(msgID: messages[index].msgID, at: index)
            updateFloatingEntryForScroll()
            return
        }
        pendingMentionSequence = target.sequence
        viewModel.loadOlderMessagesUntilSequence(target.sequence, maxLoadCount: Self.mentionLocateMaxLoadCount) { [weak self] in
            guard let self = self else { return }
            if let sequence = self.pendingMentionSequence {
                self.pendingMentionSequence = nil
                if let index = self.messages.firstIndex(where: { $0.sequence == sequence }) {
                    self.scrollAndHighlight(msgID: self.messages[index].msgID, at: index)
                }
            }
            self.updateFloatingEntryForScroll()
        }
    }

    private func handleBackToQuote(_ returnMessage: MessageInfo) {
        let msgID = returnMessage.msgID
        guard !msgID.isEmpty else { return }
        if let index = messages.firstIndex(where: { $0.msgID == msgID }) {
            scrollAndHighlight(msgID: msgID, at: index)
            updateFloatingEntryForScroll()
        } else {
            pendingFloatingScrollToMsgID = msgID
            viewModel.loadMessagesAroundMessage(returnMessage)
        }
    }

    private func armPendingHighlight(_ msgID: String) {
        pendingHighlightMsgID = msgID
        pendingHighlightPlayed = false
    }

    private func performHighlightReload(msgID: String, at indexPath: IndexPath, delay: TimeInterval) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self = self, self.pendingHighlightMsgID == msgID else { return }
            self.tryPlayPendingHighlight(msgID: msgID)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay + Self.highlightArmTimeout) { [weak self] in
            guard let self = self, self.pendingHighlightMsgID == msgID else { return }
            self.pendingHighlightMsgID = nil
            self.pendingHighlightPlayed = false
        }
    }

    private func tryPlayPendingHighlight(msgID: String) {
        guard pendingHighlightMsgID == msgID, !pendingHighlightPlayed,
              let index = messages.firstIndex(where: { $0.msgID == msgID }),
              let cell = tableView.cellForRow(at: IndexPath(row: index, section: 0)) as? MessageBaseCell else { return }
        pendingHighlightPlayed = true
        cell.playHighlightAnimation()
    }

    private func highlightOnly(msgID: String, at index: Int) {
        guard index >= 0, index < messages.count else { return }
        armPendingHighlight(msgID)
        let indexPath = IndexPath(row: index, section: 0)
        performHighlightReload(msgID: msgID, at: indexPath, delay: Self.highlightAnimationDelay)
    }

    private func scrollAndHighlight(msgID: String, at index: Int) {
        guard index >= 0, index < messages.count else {
            return
        }
        userHasInteracted = true
        hasPerformedInitialScroll = true
        pendingInitialScroll = false
        // 跳转是主动离开底部：立即脱胶，避免贴底跟随把用户拽回最新消息。
        isGluedToBottom = false
        armPendingHighlight(msgID)
        isJumpScrolling = true
        let indexPath = IndexPath(row: index, section: 0)
        tableView.layoutIfNeeded()
        tableView.scrollToRow(at: indexPath, at: .middle, animated: false)
        DispatchQueue.main.async { [weak self] in
            self?.recenterJumpTargetIfNeeded(msgID: msgID, indexPath: indexPath)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.jumpScrollFallbackDelay) { [weak self] in
            guard let self = self, self.isJumpScrolling else { return }
            self.finishJumpScrollIfNeeded(msgID: msgID)
        }
    }

    private func recenterJumpTargetIfNeeded(msgID: String, indexPath: IndexPath) {
        guard isJumpScrolling, pendingHighlightMsgID == msgID else { return }
        defer { finishJumpScrollIfNeeded(msgID: msgID) }
        guard tableView.cellForRow(at: indexPath) != nil else { return }
        let frame = tableView.rectForRow(at: indexPath)
        let inset = tableView.adjustedContentInset
        let viewportHeight = tableView.bounds.height - inset.top - inset.bottom
        guard viewportHeight > 0, frame.height > 0, frame.height < viewportHeight else { return }
        let targetY = frame.midY - inset.top - viewportHeight / 2
        let minY = -inset.top
        let maxY = max(minY, tableView.contentSize.height - viewportHeight + inset.bottom)
        let clampedY = min(max(targetY, minY), maxY)
        let tolerance = max(frame.height / 2, Self.jumpRecenterTolerance)
        guard abs(tableView.contentOffset.y - clampedY) > tolerance else { return }
        tableView.setContentOffset(CGPoint(x: 0, y: clampedY), animated: false)
    }

    private func finishJumpScrollIfNeeded(msgID: String) {
        isJumpScrolling = false
        // 跳转落点可能就在底部附近（如跳到最新消息）：按真实落点恢复跟随状态。
        isGluedToBottom = isNearBottom()
        guard let index = messages.firstIndex(where: { $0.msgID == msgID }), index < messages.count else {
            return
        }
        performHighlightReload(msgID: msgID, at: IndexPath(row: index, section: 0), delay: 0)
    }

    private func requestResend(_ message: MessageInfo) {
        WindowAlertManager.shared.showAlert(
            message: LocalizedChatString("TipsConfirmResendMessage"),
            cancelText: LocalizedChatString("Cancel"),
            confirmText: LocalizedChatString("Confirm"),
            onConfirm: { [weak self] in
                self?.viewModel.resendMessage(message)
            }
        )
    }

    private func postMentionNotification(for message: MessageInfo) {
        guard viewModel.isGroupChat else { return }
        NotificationCenter.default.post(
            name: NSNotification.Name("mentionUserNotification"),
            object: nil,
            userInfo: [
                "userID": message.from.userID,
                "nickname": message.from.nickname ?? "",
                "conversationID": viewModel.conversationID
            ]
        )
    }

    private func handleAuxiliaryTextLongPress(message: MessageInfo, text: String, anchorFrame: CGRect) {
        guard !viewModel.isMultiSelectMode else { return }
        let copyAction = MessageActionMenuAction(
            ID: MessageActionIDs.copy,
            iconName: "message_copy",
            systemIconFallback: "doc.on.doc",
            label: LocalizedChatString("Copy")
        ) { _, _ in
            UIPasteboard.general.string = text
            WindowToastManager.shared.show(LocalizedChatString("Copied"), type: .success, duration: Self.toastShortDuration)
        }
        let forwardAction = MessageActionMenuAction(
            ID: MessageActionIDs.forward,
            iconName: "message_forward",
            systemIconFallback: "arrowshape.turn.up.right",
            label: LocalizedChatString("Forward")
        ) { [weak self] _, _ in
            self?.handleForwardAuxiliaryText(text)
        }
        var actions: [MessageActionMenuAction] = []
        if viewModel.config._isSupportCopy { actions.append(copyAction) }
        if viewModel.config._isSupportForward { actions.append(forwardAction) }
        guard !actions.isEmpty else { return }
        MessageActionMenuController.shared.showAuxiliaryMenu(
            actions: actions,
            message: message,
            anchorFrameInWindow: anchorFrame,
            source: self
        )
    }

    private func handleForwardAuxiliaryText(_ text: String) {
        guard viewModel.config._isSupportForward else { return }
        let selector = ForwardTargetSelectorViewController { [weak self] conversationIDs in
            guard let self = self else { return }
            let partition = ChatbotForwardTargetPolicy.partition(conversationIDs)
            if !partition.rejectedChatbot.isEmpty {
                WindowToastManager.shared.show(LocalizedChatString("ChatbotForwardNotSupported"), type: .warning)
            }
            for conversationID in partition.allowed {
                let inputStore = MessageInputStore.create(conversationID: conversationID)
                let payload = TextSendMessagePayload(text: text)
                inputStore.sendMessage(payload: .text(payload), option: SendMessageOption(), completion: nil)
            }
        }
        findViewController()?.navigationController?.pushViewController(selector, animated: true)
    }

    private func shouldDisplayMessage(_ message: MessageInfo) -> Bool {
        if ChatbotMessageVisibilityPolicy.shouldHide(message) { return false }
        if viewModel.config._messageExclusionMatchers.contains(where: { $0(message) }) { return false }
        guard message.messageType == .custom,
              let callModel = CallMessageParser.parse(message) else { return true }
        return !callModel.isExcludeFromHistory
    }

    private func messagesForListening(from displayedMessages: [MessageInfo]) -> [MessageInfo] {
        let latestMessages = Dictionary(
            viewModel.messageListStore.state.value.messageList.map { ($0.msgID, $0) },
            uniquingKeysWith: { _, latest in latest }
        )
        return displayedMessages.compactMap { displayedMessage in
            guard let latestMessage = latestMessages[displayedMessage.msgID],
                  shouldDisplayMessage(displayedMessage), shouldDisplayMessage(latestMessage),
                  ListenPlanBuilder.isEligible(displayedMessage), ListenPlanBuilder.isEligible(latestMessage) else { return nil }
            return latestMessage
        }
    }

    private func handleListenFromHere(from notification: Notification) {
        guard let message = notification.userInfo?["message"] as? MessageInfo else { return }
        let eligibleMessages = messagesForListening(from: messages)
        guard let startIndex = eligibleMessages.firstIndex(where: { $0.msgID == message.msgID }) else { return }
        let plan = ListenPlanBuilder.build(messages: Array(eligibleMessages[startIndex...]))
        listenController.start(plan: plan)
    }

    private func handleShowForwardTargetSelector(from notification: Notification) {
        guard let messages = notification.userInfo?["messages"] as? [MessageInfo], !messages.isEmpty else { return }
        let selector = ForwardTargetSelectorViewController { [weak self] conversationIDs in
            self?.performForward(messages: messages, conversationIDs: conversationIDs)
        }
        findViewController()?.navigationController?.pushViewController(selector, animated: true)
    }

    private func performForward(messages: [MessageInfo], conversationIDs: [String], type: MessageForwardType = .separate) {
        // 机器人会话不支持作为转发目标，对齐 Android filterForwardTargets
        let partition = ChatbotForwardTargetPolicy.partition(conversationIDs)
        if !partition.rejectedChatbot.isEmpty {
            WindowToastManager.shared.show(LocalizedChatString("ChatbotForwardNotSupported"), type: .warning)
        }
        let conversationIDs = partition.allowed
        guard !conversationIDs.isEmpty else { return }
        let enableReadReceipt = AppBuilderConfig.shared.enableReadReceipt
        let preparedMessages = messages.map { message -> MessageInfo in
            var copy = message
            copy.needReadReceipt = enableReadReceipt
            return copy
        }
        for conversationID in conversationIDs {
            var option = ForwardMessageOption()
            option.forwardType = type
            var sendOption = SendMessageOption()
            sendOption.needReadReceipt = enableReadReceipt
            option.sendMessageOption = sendOption
            if type == .merged {
                option.mergedForwardInfo = viewModel.makeMergedForwardInfo(messages: preparedMessages)
            }
            viewModel.forwardMessages(preparedMessages, option: option, toConversationID: conversationID) { success in
                if !success {
                    WindowToastManager.shared.error(LocalizedChatString("RelayUnsupportForward"))
                }
            }
        }
        if viewModel.isMultiSelectMode {
            viewModel.exitMultiSelectMode()
        }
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

// MARK: - UITableViewDataSource

extension MessageListViewImpl: UITableViewDataSource {

    public func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return messages.count
    }

    public func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let message = messages[indexPath.row]
        let kind = MessageCellRegistry.shared.renderKind(for: message)
        let timeString = viewModel.messageTimeString(at: indexPath.row, in: messages)

        switch kind {
        case .systemTip, .revoked:
            return centeredTextCell(for: message, kind: kind, timeString: timeString, at: indexPath)
        case .bubble(let contentKind):
            return bubbleCell(for: message, contentKind: contentKind, timeString: timeString, at: indexPath)
        case .custom(let businessID):
            return bubbleCell(for: message, contentKind: .custom(businessID), timeString: timeString, at: indexPath)
        }
    }

    private func centeredTextCell(for message: MessageInfo,
                                  kind: MessageRenderKind,
                                  timeString: String?,
                                  at indexPath: IndexPath) -> UITableViewCell {
        let identifier = MessageCellRegistry.shared.reuseIdentifier(for: kind)
        guard let cell = tableView.dequeueReusableCell(withIdentifier: identifier, for: indexPath) as? MessageCenteredTextCell else {
            return UITableViewCell()
        }
        configureCenteredTextCell(cell, message: message, kind: kind, timeString: timeString)
        return cell
    }

    private func configureCenteredTextCell(_ cell: MessageCenteredTextCell,
                                           message: MessageInfo,
                                           kind: MessageRenderKind,
                                           timeString: String?) {
        let text = MessageCellRegistry.shared.centeredText(for: message, kind: kind, config: viewModel.config)
        cell.configure(text: text, timeString: timeString, showTime: viewModel.config._isShowTimeMessage)
    }

    private func bubbleCell(for message: MessageInfo,
                            contentKind: MessageContentKind,
                            timeString: String?,
                            at indexPath: IndexPath) -> UITableViewCell {
        guard let cell = tableView.dequeueReusableCell(withIdentifier: contentKind.reuseIdentifier, for: indexPath) as? MessageBaseCell else {
            return UITableViewCell()
        }
        configureBubbleCell(cell, message: message, contentKind: contentKind, timeString: timeString)
        return cell
    }

    private func configureBubbleCell(_ cell: MessageBaseCell,
                                     message: MessageInfo,
                                     contentKind: MessageContentKind,
                                     timeString: String?) {
        cell.configure(
            message: message,
            contentKind: contentKind,
            timeString: timeString,
            context: makeContext(for: message),
            isMultiSelectMode: viewModel.isMultiSelectMode,
            isSelected: viewModel.isSelected(message),
            auxiliaryTextState: viewModel.auxiliaryTextState(for: message),
            reactionUsersProvider: { [weak self] msg, reaction in
                self?.viewModel.resolveReactionUsers(message: msg, reaction: reaction) ?? reaction.partialUserList
            },
            onReactionEmojiTap: { [weak self] msg, reaction in
                self?.viewModel.toggleReaction(message: msg, reactionID: reaction.reactionID)
            }
        )
        cell.onAvatarTap = { [weak self] tapped in self?.onUserClick?(tapped.from.userID) }
        cell.onAvatarLongPress = { [weak self] longPressed in self?.postMentionNotification(for: longPressed) }
        cell.onResendRequested = { [weak self] failed in self?.requestResend(failed) }
        cell.onQuotePreviewTap = { [weak self] host in self?.handleQuotePreviewTap(host) }
        cell.onBubbleLongPress = { [weak self] pressed, frameInWindow in
            self?.handleBubbleLongPress(pressed, bubbleFrameInWindow: frameInWindow)
        }
        cell.onAuxiliaryTextLongPress = { [weak self] msg, text, anchorFrame in
            self?.handleAuxiliaryTextLongPress(message: msg, text: text, anchorFrame: anchorFrame)
        }
        cell.onReadReceiptTap = { [weak self] tapped in self?.presentReadReceiptDetail(message: tapped) }
    }
}

extension MessageListViewImpl: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let hitView = touch.view else { return true }
        var view: UIView? = hitView
        while let current = view, current !== tableView {
            if current is UIControl {
                return false
            }
            if let content = current as? MessageContentView, content.shouldIgnoreBlankAreaTap(on: hitView) {
                return false
            }
            view = current.superview
        }
        return true
    }
}

// MARK: - UITableViewDelegate

extension MessageListViewImpl: UITableViewDelegate {

    public func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: false)
        guard viewModel.isMultiSelectMode, indexPath.row < messages.count else { return }
        viewModel.toggleSelection(messages[indexPath.row])
    }

    func tableView(_ tableView: UITableView, estimatedHeightForRowAt indexPath: IndexPath) -> CGFloat {
        guard indexPath.row < messages.count else { return Self.estimatedRowHeight }
        return rowHeightCache[messages[indexPath.row].msgID] ?? Self.estimatedRowHeight
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        userHasInteracted = true
        isUserScrollSession = true
        pendingInitialScroll = false
        isAnimatingScrollToBottom = false
        scrollAnimationGeneration += 1
        pendingAnimatedInsertMsgIDs.removeAll()
        if let lastMessage = messages.last, isStreamingMessage(lastMessage) {
            streamFollowSuppressedMsgID = lastMessage.msgID
        }
        completeInitialScrollAfterUserInteractionIfNeeded()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard hasPerformedInitialScroll else { return }

        let suppressPagination = isJumpScrolling || isProgrammaticPin || isApplyingRowUpdates || isAnimatingScrollToBottom || pendingScrollToQuoteInfo != nil || pendingFloatingScrollToMsgID != nil || pendingMentionSequence != nil
        if scrollView.contentOffset.y + scrollView.adjustedContentInset.top <= Self.loadMoreThreshold,
           viewModel.hasMoreOlderMessage, !isLoadingOlder, deferredPrependMessages == nil, !suppressPagination {
            isLoadingOlder = true
            viewModel.loadOlderMessages { [weak self] in
                DispatchQueue.main.async { self?.isLoadingOlder = false }
            }
        }
        let distanceFromBottom = self.distanceFromBottom()
        // 跟随状态只响应用户滚动：reloadData 行高重估、程序滚动、contentSize 变化引发的
        // 瞬态偏移不应打断贴底跟随，否则长消息渲染过程中会偶发停在半屏。
        if !isProgrammaticPin, scrollView.isTracking || scrollView.isDecelerating {
            isGluedToBottom = distanceFromBottom <= Self.nearBottomThreshold
            if isGluedToBottom {
                streamFollowSuppressedMsgID = nil
            }
        }
        if distanceFromBottom <= Self.loadMoreThreshold,
           viewModel.hasMoreNewerMessage, !isLoadingNewer, !suppressPagination {
            isLoadingNewer = true
            viewModel.loadNewerMessages { [weak self] in
                DispatchQueue.main.async { self?.isLoadingNewer = false }
            }
        }
        updateFloatingEntryForScroll()
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        if isAnimatingScrollToBottom {
            isAnimatingScrollToBottom = false
            pinToBottomIfFollowing()
        }
        guard isJumpScrolling, let msgID = pendingHighlightMsgID, !msgID.isEmpty else { return }
        finishJumpScrollIfNeeded(msgID: msgID)
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate {
            isUserScrollSession = false
            applyDeferredPrependIfNeeded()
            syncVisibleMessageReadReceipts()
        }
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        isUserScrollSession = false
        applyDeferredPrependIfNeeded()
        syncVisibleMessageReadReceipts()
    }

    private func applyDeferredPrependIfNeeded() {
        guard !isUserScrollSession, let list = deferredPrependMessages else { return }
        applyMessageList(list)
    }

    func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        if indexPath.row < messages.count {
            let msgID = messages[indexPath.row].msgID
            let height = cell.bounds.height
            if !msgID.isEmpty, height > 0 {
                rowHeightCache[msgID] = height
            }
            if !isMeasuringLayout {
                if !msgID.isEmpty, pendingAnimatedInsertMsgIDs.remove(msgID) != nil {
                    animateIncomingCell(cell)
                } else if cell.alpha != 1 {
                    cell.alpha = 1
                }
            }
        }
        guard !isMeasuringLayout,
              let msgID = pendingHighlightMsgID,
              indexPath.row < messages.count,
              messages[indexPath.row].msgID == msgID,
              let messageCell = cell as? MessageBaseCell else { return }
        pendingHighlightPlayed = true
        messageCell.playHighlightAnimation()
    }

    private func animateIncomingCell(_ cell: UITableViewCell) {
        cell.layer.removeAllAnimations()
        cell.alpha = 0
        let runAnimation = { [weak cell] in
            guard let cell else { return }
            UIView.animate(
                withDuration: Self.incomingCellAnimationDuration,
                delay: 0,
                options: [.curveEaseOut, .allowUserInteraction],
                animations: {
                    cell.alpha = 1
                }
            )
        }
        if UIView.areAnimationsEnabled {
            runAnimation()
        } else {
            DispatchQueue.main.async(execute: runAnimation)
        }
    }

    func tableView(_ tableView: UITableView, didEndDisplaying cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        guard indexPath.row < messages.count else { return }
        let msgID = messages[indexPath.row].msgID
        let height = cell.bounds.height
        if !msgID.isEmpty, height > 0 {
            rowHeightCache[msgID] = height
        }
    }
}

private final class FollowPinTableView: UITableView {
    var onContentLayout: (() -> Void)?

    override func layoutSubviews() {
        super.layoutSubviews()
        onContentLayout?()
    }
}

extension Notification.Name {
    static let messageListStreamingContentDidGrow = Notification.Name("messageListStreamingContentDidGrow")
}
