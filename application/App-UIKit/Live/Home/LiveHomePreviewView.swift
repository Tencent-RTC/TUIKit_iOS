import AtomicXCore
import Combine
import TUILiveKit
import UIKit

/// App paging and presentation. PlayerView remains the owner of playback and room business state.
@MainActor final class LiveHomePreviewView: UIView {
    var onRefresh: (() -> Void)?
    var onLoadMore: (() -> Void)?
    var onRoomPresentationChanged: ((Bool) -> Void)?
    var onJoiningChanged: ((Bool) -> Void)?
    var onCloseRequested: (() -> Void)?
    var onEnterPlayerPage: ((LiveInfo) -> Void)?
    var previewBottomInset: CGFloat = 0 {
        didSet {
            guard previewBottomInset != oldValue else { return }
            setNeedsLayout()
            updateVisibleItems()
        }
    }

    @MainActor private final class Session {
        let liveID: String
        let player = PlayerView(frame: .zero)
        var subscription: AnyCancellable?
        var status = PlayerStatus.idle
        var isJoining = false
        var isInRoom = false
        var joinFailed = false

        init(liveID: String) { self.liveID = liveID }

        func releasePlayer() {
            subscription = nil
            player.onCloseClicked = nil
            player.setVolume(0)
            player.stopPlay()
            player.leaveChannel()
            player.removeFromSuperview()
        }
    }

    private let closesToGrid: Bool
    private var automaticallyEntersRooms: Bool
    private let layout = UICollectionViewFlowLayout()
    private lazy var collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
    private let refreshControl = UIRefreshControl()
    private let emptyStack = UIStackView()
    private let emptyLabel = UILabel()
    private let retryButton = UIButton(type: .system)
    private let activityIndicator = UIActivityIndicatorView(style: .medium)
    private let paginationButton = UIButton(type: .system)
    private let directStatus = UIStackView()
    private let directLabel = UILabel()
    private let directRetryButton = UIButton(type: .system)
    private let previewReturnButton = UIButton(type: .custom)
    private var state = LiveHomeListStore.State()
    private var renderedRevision = -1
    private var liveList: [LiveInfo] = []
    private var currentLiveID: String?
    private var initialLiveID: String?
    private var initialCoverImage: UIImage?
    private var hasCompletedInitialEntry = false
    private var hasSelectedInitialLive = false
    private var endedLiveIDs = Set<String>()
    private var sessions: [String: Session] = [:]
    private var retiringJoins = Set<ObjectIdentifier>()
    private var isActive = false
    private var isApplicationActive = true
    private var isAdjustingLayout = false
    private var isRoomPresented = false
    private var isPreparingPages = false
    private var unbindFloatingDismiss: (() -> Void)?

    private var currentSession: Session? { currentLiveID.flatMap { sessions[$0] } }
    private var currentIndex: Int? { liveList.firstIndex { $0.liveID == currentLiveID } }
    private var canPlay: Bool { isActive && isApplicationActive && window != nil }
    private var isScrolling: Bool { collectionView.isDragging || collectionView.isDecelerating }
    private var isWaitingForJoin: Bool { !retiringJoins.isEmpty || sessions.values.contains { $0.isJoining } }
    private var isPagingLocked: Bool {
        isWaitingForJoin || currentSession?.status == .coGuest
            || (!automaticallyEntersRooms && currentSession?.isInRoom == true)
    }

    override init(frame: CGRect) {
        closesToGrid = false
        automaticallyEntersRooms = false
        super.init(frame: frame)
        configureUI()
        bindFloatingDismiss()
    }

    init(initialLiveID: String, automaticallyEntersRooms: Bool, initialCoverImage: UIImage? = nil) {
        closesToGrid = automaticallyEntersRooms
        self.automaticallyEntersRooms = automaticallyEntersRooms
        self.initialLiveID = initialLiveID
        self.initialCoverImage = initialCoverImage
        hasSelectedInitialLive = true
        super.init(frame: .zero)
        configureUI()
        bindFloatingDismiss()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !isAdjustingLayout, bounds.width > 0, bounds.height > 0 else { return }
        let bottomInset = closesToGrid || isRoomPresented ? 0 : max(0, previewBottomInset)
        let pageSize = CGSize(width: bounds.width, height: max(1, bounds.height - bottomInset))
        isAdjustingLayout = true
        if collectionView.frame.size != pageSize || layout.itemSize != pageSize {
            UIView.performWithoutAnimation {
                collectionView.frame = CGRect(origin: .zero, size: pageSize)
                layout.itemSize = pageSize
                layout.invalidateLayout()
                collectionView.layoutIfNeeded()
                restorePageOffset()
                collectionView.layoutIfNeeded()
            }
        }
        isAdjustingLayout = false
        updateVisibleItems()
        updateVolumes()
        for session in sessions.values { session.player.contentSafeAreaInsets = safeAreaInsets }
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        for session in sessions.values { session.player.contentSafeAreaInsets = safeAreaInsets }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { releaseAllSessions() } else { activateCurrentPage() }
    }

    deinit { unbindFloatingDismiss?() }

    private func bindFloatingDismiss() {
        guard unbindFloatingDismiss == nil else { return }
        unbindFloatingDismiss = FloatingPlayerManager.addFloatingDismissListener { [weak self] liveID in
            guard let self, self.canPlay, self.currentLiveID == liveID else { return }
            self.activateCurrentPage()
        }
    }

    func selectInitialLive(_ liveID: String?) {
        guard !hasSelectedInitialLive else { return }
        hasSelectedInitialLive = true
        initialLiveID = liveID
        if let liveID, liveList.contains(where: { $0.liveID == liveID }) { currentLiveID = liveID }
        restorePageOffset()
    }

    func setActive(_ active: Bool) {
        isActive = active
        if active {
            layoutIfNeeded()
            render(state)
            restorePageOffset()
            activateCurrentPage()
        } else {
            collectionView.setContentOffset(collectionView.contentOffset, animated: false)
            settleCurrentPage(activate: false)
            releaseAllSessions()
        }
        for case let cell as LiveHomePreviewItemView in collectionView.visibleCells { cell.setActive(canPlay) }
    }

    func setApplicationActive(_ active: Bool) {
        isApplicationActive = active
        if !active {
            // Keep only the entered room: its background audio and CoGuest policy belongs to PlayerView.
            for id in Array(sessions.keys) where id != currentLiveID || currentSession?.isInRoom != true {
                releaseSession(id)
            }
            updateInteraction()
        } else {
            activateCurrentPage()
        }
        for case let cell as LiveHomePreviewItemView in collectionView.visibleCells { cell.setActive(canPlay) }
    }

    func render(_ state: LiveHomeListStore.State) {
        let didRefresh = self.state.refreshRevision != state.refreshRevision
        self.state = state
        if didRefresh {
            let ended = endedLiveIDs
            endedLiveIDs.removeAll()
            for id in ended { releaseSession(id) }
        }
        if !state.isLoading { refreshControl.endRefreshing() }
        let feedList = state.liveList.filter { !$0.isVoiceRoom }
        let previousIDs = liveList.map(\.liveID)
        let nextIDs = feedList.map(\.liveID)
        let isAppend = nextIDs.count >= previousIDs.count && Array(nextIDs.prefix(previousIDs.count)) == previousIDs
        // Appending never replaces the current room. Refresh/reordering waits until the room has been left.
        if !isWaitingForJoin, !isScrolling, (currentSession?.isInRoom != true || isAppend),
            renderedRevision != state.revision
        {
            renderedRevision = state.revision
            liveList = feedList
            if currentLiveID == nil || !nextIDs.contains(currentLiveID ?? "") {
                if let currentLiveID { releaseSession(currentLiveID) }
                currentLiveID = nextIDs.contains(initialLiveID ?? "") ? initialLiveID : nextIDs.first
            }
            for id in Array(sessions.keys) where !nextIDs.contains(id) { releaseSession(id) }
            if previousIDs != nextIDs {
                if isAppend, !previousIDs.isEmpty {
                    let added = (previousIDs.count..<nextIDs.count).map { IndexPath(item: $0, section: 0) }
                    UIView.performWithoutAnimation { collectionView.insertItems(at: added) }
                } else {
                    for session in sessions.values { session.player.removeFromSuperview() }
                    collectionView.reloadData()
                    collectionView.layoutIfNeeded()
                    restorePageOffset()
                }
            }
            for (id, session) in sessions where !session.isInRoom && !session.isJoining {
                if let info = liveList.first(where: { $0.liveID == id }) { session.player.setLiveInfo(info) }
            }
            updateVisibleItems(bindData: true)
            activateCurrentPage()
        }
        updateLoadingPresentation()
    }
    private func configureUI() {
        backgroundColor = UIColor(red: 0.06, green: 0.07, blue: 0.09, alpha: 1)
        clipsToBounds = true
        layout.minimumLineSpacing = 0
        layout.minimumInteritemSpacing = 0
        layout.itemSize = CGSize(width: 1, height: 1)
        collectionView.backgroundColor = .clear
        collectionView.contentInsetAdjustmentBehavior = .never
        collectionView.isPagingEnabled = true
        collectionView.alwaysBounceVertical = true
        collectionView.showsVerticalScrollIndicator = false
        collectionView.dataSource = self
        collectionView.delegate = self
        collectionView.accessibilityIdentifier = "home.live.preview.pages"
        collectionView.register(
            LiveHomePreviewItemView.self, forCellWithReuseIdentifier: LiveHomePreviewItemView.reuseIdentifier)
        refreshControl.tintColor = .white
        refreshControl.addTarget(self, action: #selector(refresh), for: .valueChanged)
        collectionView.refreshControl = refreshControl
        addSubview(collectionView)

        emptyLabel.font = .systemFont(ofSize: 14)
        emptyLabel.textColor = UIColor(white: 1, alpha: 0.68)
        emptyLabel.numberOfLines = 0
        emptyLabel.textAlignment = .center
        activityIndicator.color = .white
        activityIndicator.hidesWhenStopped = true
        retryButton.setTitle("home.live.retry".localized, for: .normal)
        retryButton.setTitleColor(.white, for: .normal)
        retryButton.addTarget(self, action: #selector(refresh), for: .touchUpInside)
        emptyStack.axis = .vertical
        emptyStack.alignment = .center
        emptyStack.spacing = 12
        [activityIndicator, emptyLabel, retryButton].forEach(emptyStack.addArrangedSubview)
        emptyStack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(emptyStack)

        paginationButton.titleLabel?.font = .systemFont(ofSize: 12)
        paginationButton.setTitleColor(.white, for: .normal)
        paginationButton.backgroundColor = UIColor.black.withAlphaComponent(0.35)
        paginationButton.layer.cornerRadius = 16
        var paginationConfiguration = UIButton.Configuration.plain()
        paginationConfiguration.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 14, bottom: 8, trailing: 14)
        paginationConfiguration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var attributes = incoming
            attributes.font = UIFont.systemFont(ofSize: 12)
            return attributes
        }
        paginationButton.configuration = paginationConfiguration
        paginationButton.addTarget(self, action: #selector(retryPagination), for: .touchUpInside)
        paginationButton.translatesAutoresizingMaskIntoConstraints = false
        paginationButton.isHidden = true
        addSubview(paginationButton)

        configureDirectStatus()

        NSLayoutConstraint.activate([
            emptyStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 24),
            emptyStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -24),
            emptyStack.centerYAnchor.constraint(equalTo: centerYAnchor),
            retryButton.heightAnchor.constraint(equalToConstant: 44),
            paginationButton.centerXAnchor.constraint(equalTo: centerXAnchor),
            paginationButton.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor, constant: 64),
            paginationButton.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, constant: -40),
            paginationButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])
    }

    private func configureDirectStatus() {
        directStatus.axis = .vertical
        directStatus.alignment = .center
        directStatus.spacing = 12
        directStatus.isHidden = true
        directStatus.accessibilityIdentifier = "home.live.direct.loading"
        directLabel.textColor = .white
        directLabel.font = .systemFont(ofSize: 14)
        directLabel.numberOfLines = 0
        directLabel.textAlignment = .center
        directRetryButton.accessibilityIdentifier = "home.live.direct.retry"
        directRetryButton.setTitle("home.live.retry".localized, for: .normal)
        directRetryButton.setTitleColor(.white, for: .normal)
        directRetryButton.addTarget(self, action: #selector(retryDirectEntry), for: .touchUpInside)
        [directLabel, directRetryButton].forEach(directStatus.addArrangedSubview)
        directStatus.translatesAutoresizingMaskIntoConstraints = false
        addSubview(directStatus)
        previewReturnButton.setTitle("home.live.direct.back".localized, for: .normal)
        previewReturnButton.setTitleColor(.white, for: .normal)
        previewReturnButton.titleLabel?.font = .systemFont(ofSize: 16)
        previewReturnButton.backgroundColor = UIColor.black.withAlphaComponent(0.22)
        previewReturnButton.layer.cornerRadius = 10
        previewReturnButton.accessibilityIdentifier = "home.live.preview.return"
        previewReturnButton.addTarget(self, action: #selector(returnToPreview), for: .touchUpInside)
        previewReturnButton.isHidden = true
        previewReturnButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(previewReturnButton)
        NSLayoutConstraint.activate([
            previewReturnButton.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            previewReturnButton.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor, constant: 6),
            previewReturnButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 60),
            previewReturnButton.heightAnchor.constraint(equalToConstant: 44),
            directStatus.centerYAnchor.constraint(equalTo: centerYAnchor),
            directStatus.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 24),
            directStatus.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -24),
            directRetryButton.heightAnchor.constraint(equalToConstant: 44),
        ])
    }

    private func configure(_ cell: LiveHomePreviewItemView, at index: Int, bindData: Bool = true) {
        let info = liveList[index]
        if bindData { cell.bind(info, loadImages: canPlay) }
        if info.liveID == initialLiveID, let initialCoverImage {
            cell.seedCover(initialCoverImage)
            self.initialCoverImage = nil
        }
        cell.videoCanvasSize = bounds.size
        cell.previewBottomInset = previewBottomInset
        let showsPlayerEnd = sessions[info.liveID]?.status == .end
        cell.setEnded(endedLiveIDs.contains(info.liveID))
        cell.setJoining(sessions[info.liveID]?.isJoining == true || !retiringJoins.isEmpty)
        cell.setPlayerHidden(
            !showsPlayerEnd && closesToGrid && !hasCompletedInitialEntry && info.liveID == initialLiveID)
        cell.setPreviewHidden(
            showsPlayerEnd || automaticallyEntersRooms || (isRoomPresented && info.liveID == currentLiveID))
        cell.onEnter = { [weak self] in self?.enterRoom(liveID: info.liveID) }
        cell.layoutIfNeeded()
        if let session = sessions[info.liveID] { attach(session, to: cell) }
    }

    private func updateVisibleItems(bindData: Bool = false) {
        for case let cell as LiveHomePreviewItemView in collectionView.visibleCells {
            guard let index = collectionView.indexPath(for: cell)?.item, liveList.indices.contains(index) else {
                continue
            }
            configure(cell, at: index, bindData: bindData)
        }
    }

    private func restorePageOffset() {
        guard let index = currentIndex, collectionView.bounds.height > 0 else { return }
        let offset = CGPoint(x: 0, y: CGFloat(index) * collectionView.bounds.height)
        if collectionView.contentOffset != offset { collectionView.setContentOffset(offset, animated: false) }
    }

    private func settleCurrentPage(activate: Bool = true) {
        guard !isAdjustingLayout, !isPagingLocked, collectionView.bounds.height > 0, !liveList.isEmpty else { return }
        let index = min(
            liveList.count - 1, max(0, Int((collectionView.contentOffset.y / collectionView.bounds.height).rounded())))
        let liveID = liveList[index].liveID
        if liveID != currentLiveID {
            if let old = currentSession { leaveRoom(old) }
            currentLiveID = liveID
            setRoomPresented(false)
        }
        // Select against the old gesture snapshot before applying a response that arrived during the swipe.
        render(state)
        if activate { activateCurrentPage() }
        updateLoadingPresentation()
        requestMoreIfNeeded()
    }

    private func activateCurrentPage() {
        guard canPlay, !isScrolling, let index = currentIndex else { return }
        guard !FloatingPlayerManager.isFloating(liveID: liveList[index].liveID) else { return }
        let session = prepareSession(at: index)
        if let session, !session.isInRoom, !session.isJoining { session.player.setLiveInfo(liveList[index]) }
        updateVolumes()
        updateVisibleItems()
        if automaticallyEntersRooms, let session, !session.isInRoom, !session.isJoining, !session.joinFailed,
            retiringJoins.isEmpty
        {
            enterRoom(liveID: session.liveID)
        }
        prewarm(around: index)
        requestMoreIfNeeded()
        updateLoadingPresentation()
    }

    /// At most three nearby players are prepared. Only the selected page may have sound or join a room.
    @discardableResult private func prepareSession(at index: Int) -> Session? {
        guard canPlay, liveList.indices.contains(index) else { return nil }
        let info = liveList[index]
        guard !endedLiveIDs.contains(info.liveID), !FloatingPlayerManager.isFloating(liveID: info.liveID) else {
            return nil
        }
        if let existing = sessions[info.liveID] { return existing }
        trimSessions(near: index, keeping: info.liveID, maximum: 2)
        let session = Session(liveID: info.liveID)
        sessions[info.liveID] = session
        session.player.frame = bounds
        session.player.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        session.player.joinLiveEntranceEnabled = false
        session.player.contentSafeAreaInsets = safeAreaInsets
        session.player.setLiveInfo(info)
        session.player.onCloseClicked = { [weak self, weak session] in
            guard let self, let session, self.currentSession === session else { return }
            session.isInRoom = false
            if self.closesToGrid { self.onCloseRequested?() } else { self.returnToPreview() }
        }
        session.subscription = session.player.status.sink { [weak self, weak session] status in
            guard let self, let session, self.sessions[session.liveID] === session else { return }
            session.status = status
            if status == .end { self.showPlayerEnd(session) }
            self.updateInteraction()
        }
        session.player.setVolume(0)
        session.player.layoutIfNeeded()
        session.player.startPlay()
        return session
    }

    private func showPlayerEnd(_ session: Session) {
        // PlayerView owns the same end presentation used by LiveKitAccess. Do not cover it with App controls.
        endedLiveIDs.insert(session.liveID)
        session.isInRoom = false
        session.joinFailed = false
        session.player.setVolume(0)
        session.player.stopPlay()
        session.player.isHidden = false
        if currentSession === session { setRoomPresented(false) }
    }

    private func prewarm(around index: Int) {
        guard canPlay, !isPreparingPages else { return }
        isPreparingPages = true
        defer { isPreparingPages = false }
        for neighbour in [index - 1, index + 1] where liveList.indices.contains(neighbour) {
            prepareSession(at: neighbour)
        }
        trimSessions(near: index, keeping: currentLiveID, maximum: 3)
    }

    private func trimSessions(near index: Int, keeping liveID: String?, maximum: Int) {
        let visibleIDs = Set(
            collectionView.indexPathsForVisibleItems.compactMap { path in
                liveList.indices.contains(path.item) ? liveList[path.item].liveID : nil
            })
        let candidates = sessions.values.filter {
            $0.liveID != liveID && !$0.isJoining && !$0.isInRoom
                && ($0.liveID != currentLiveID || !visibleIDs.contains($0.liveID))
        }.sorted { first, second in
            let firstIndex = liveList.firstIndex { $0.liveID == first.liveID } ?? -1000
            let secondIndex = liveList.firstIndex { $0.liveID == second.liveID } ?? -1000
            return abs(firstIndex - index) > abs(secondIndex - index)
        }
        for candidate in candidates where sessions.count > maximum { releaseSession(candidate.liveID) }
    }

    private func attach(_ session: Session, to cell: LiveHomePreviewItemView) {
        if session.player.superview !== cell.playerContainer {
            session.player.removeFromSuperview()
            session.player.frame = cell.playerContainer.bounds
            cell.playerContainer.addSubview(session.player)
        }
        session.player.contentSafeAreaInsets = safeAreaInsets
    }

    private func updateVolumes() {
        guard canPlay else { return }
        let visible = Set(collectionView.indexPathsForVisibleItems.map(\.item))
        for session in sessions.values {
            let audible =
                session.liveID == currentLiveID && currentIndex.map { visible.contains($0) } == true
                && !session.joinFailed && !endedLiveIDs.contains(session.liveID)
            session.player.setVolume(audible ? 100 : 0)
        }
    }

    private func enterRoom(liveID: String) {
        guard canPlay, !isWaitingForJoin, !isScrolling, currentLiveID == liveID, !endedLiveIDs.contains(liveID),
            let index = currentIndex
        else { return }
        if let onEnterPlayerPage {
            onEnterPlayerPage(liveList[index])
            return
        }
        guard !FloatingPlayerManager.isFloating(liveID: liveID) else { return }
        guard let session = prepareSession(at: index), !session.isInRoom else { return }
        let userID = LoginStore.shared.state.value.loginUserInfo?.userID ?? ""
        if !userID.isEmpty, liveList[index].liveOwner.userID == userID {
            session.joinFailed = true
            updateInteraction()
            LiveToast.show("livekit_access.click_own_live_hint".localized)
            return
        }
        session.isJoining = true
        session.joinFailed = false
        session.player.isHidden = false
        session.player.startPlay()
        updateVolumes()
        updateInteraction()
        // Also retain the host notification so a popped direct host can unlock its homepage after cleanup.
        let pendingChanged = onJoiningChanged
        session.player.joinChannel { [weak self, session, pendingChanged] result in
            let complete = { [weak self, session, pendingChanged] in
                session.isJoining = false
                guard let self else {
                    session.releasePlayer()
                    pendingChanged?(false)
                    return
                }
                guard self.sessions[liveID] === session, self.currentLiveID == liveID, self.canPlay else {
                    session.releasePlayer()
                    self.retiringJoins.remove(ObjectIdentifier(session))
                    if self.sessions[liveID] === session { self.sessions.removeValue(forKey: liveID) }
                    self.updateInteraction()
                    self.activateCurrentPage()
                    return
                }
                switch result {
                case .success:
                    session.isInRoom = true
                    self.hasCompletedInitialEntry = true
                    // Once entered from preview, subsequent pages follow the same automatic room flow as the grid.
                    self.automaticallyEntersRooms = true
                    self.setRoomPresented(true)
                case .failure:
                    if session.status == .end {
                        self.showPlayerEnd(session)
                    } else {
                        session.joinFailed = true
                        session.player.stopPlay()
                        session.player.isHidden = true
                        self.setRoomPresented(false)
                        LiveToast.show("home.live.preview.join_error".localized)
                    }
                }
                self.updateInteraction()
                self.render(self.state)
                self.requestMoreIfNeeded()
            }
            if case .failure = result {
                // A liveEnded event completes the join before PlayerView publishes .end in the same callback.
                // Keep the pending-join lock until that callback has finished, then use its final presentation.
                DispatchQueue.main.async(execute: complete)
            } else {
                complete()
            }
        }
    }

    private func leaveRoom(_ session: Session) {
        session.player.setVolume(0)
        guard session.isInRoom else { return }
        session.isInRoom = false
        session.player.leaveChannel()
        if session.liveID == currentLiveID { setRoomPresented(false) }
    }

    private func releaseSession(_ liveID: String) {
        guard let session = sessions.removeValue(forKey: liveID) else { return }
        if session.isJoining { retiringJoins.insert(ObjectIdentifier(session)) }
        session.releasePlayer()
        if liveID == currentLiveID { setRoomPresented(false) }
    }

    private func releaseAllSessions() {
        automaticallyEntersRooms = closesToGrid
        for id in Array(sessions.keys) { releaseSession(id) }
        setRoomPresented(false)
        updateInteraction()
    }

    private func setRoomPresented(_ presented: Bool) {
        // Keep homepage chrome hidden between rooms, including failed/ended pages, until the user exits room browsing.
        let presented = presented || (!closesToGrid && automaticallyEntersRooms && isActive && window != nil)
        guard isRoomPresented != presented else { return }
        isRoomPresented = presented
        setNeedsLayout()
        layoutIfNeeded()
        updateVisibleItems()
        onRoomPresentationChanged?(presented)
    }

    private func updateInteraction() {
        let wasScrollingEnabled = collectionView.isScrollEnabled
        collectionView.isScrollEnabled = !isPagingLocked
        if isPagingLocked, wasScrollingEnabled {
            // A CoGuest response can arrive in the middle of a drag: lock on the current whole room, not half a page.
            isAdjustingLayout = true
            restorePageOffset()
            isAdjustingLayout = false
            updateVolumes()
        }
        refreshControl.isEnabled = !isWaitingForJoin && currentSession?.isInRoom != true
        updateVisibleItems()
        onJoiningChanged?(isWaitingForJoin)
        updateLoadingPresentation()
    }

    private func updateLoadingPresentation() {
        emptyStack.isHidden = !liveList.isEmpty
        emptyLabel.text = (state.errorMessage == nil ? "home.live.empty" : "home.live.error").localized
        if state.isLoading {
            activityIndicator.startAnimating()
            emptyLabel.text = "home.live.loading".localized
        } else {
            activityIndicator.stopAnimating()
        }
        retryButton.isHidden = state.isLoading
        let nearEnd = (currentIndex ?? 0) >= liveList.count - 2
        paginationButton.isHidden =
            liveList.isEmpty || isPagingLocked || !nearEnd || (state.failedRequest == nil && !state.isLoading)
        paginationButton.isEnabled = !state.isLoading
        let key = state.isLoading ? "home.live.loading_more" : "home.live.load_more_error"
        paginationButton.setTitle(key.localized, for: .normal)

        let ended = currentLiveID.map { endedLiveIDs.contains($0) } ?? false
        let failed = currentSession?.joinFailed == true
        directStatus.isHidden =
            !automaticallyEntersRooms || liveList.isEmpty || isScrolling || currentSession?.isInRoom == true
            || currentSession?.status == .end || (!ended && !failed)
        directLabel.text = (ended ? "home.live.preview.ended" : "home.live.preview.join_error").localized
        directRetryButton.isHidden = !ended && !failed
        previewReturnButton.isHidden = closesToGrid || !automaticallyEntersRooms || currentSession?.isInRoom == true
    }

    private func requestMoreIfNeeded() {
        guard canPlay, !isWaitingForJoin, let index = currentIndex, index >= liveList.count - 2, state.canLoadMore,
            !state.isLoading, state.errorMessage == nil
        else { return }
        onLoadMore?()
    }

    @objc private func refresh() {
        guard canPlay, !isWaitingForJoin, currentSession?.isInRoom != true, !state.isLoading else {
            refreshControl.endRefreshing()
            return
        }
        onRefresh?()
    }

    @objc private func retryPagination() { if state.failedRequest == .refresh { refresh() } else { onLoadMore?() } }

    @objc private func returnToPreview() {
        guard !closesToGrid else { return }
        // Reset browsing intent before leaving/rendering so callbacks cannot automatically rejoin the current room.
        automaticallyEntersRooms = false
        if let session = currentSession {
            if session.isJoining {
                releaseSession(session.liveID)
            } else {
                leaveRoom(session)
                if session.joinFailed, !endedLiveIDs.contains(session.liveID), canPlay {
                    session.joinFailed = false
                    session.player.isHidden = false
                    session.player.startPlay()
                }
            }
        }
        setRoomPresented(false)
        render(state)
        activateCurrentPage()
        updateInteraction()
    }

    @objc private func retryDirectEntry() {
        guard let currentLiveID else { return }
        if endedLiveIDs.contains(currentLiveID) { refresh() } else { enterRoom(liveID: currentLiveID) }
    }
}

extension LiveHomePreviewView: UICollectionViewDataSource, UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        liveList.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell
    {
        guard
            let cell = collectionView.dequeueReusableCell(
                withReuseIdentifier: LiveHomePreviewItemView.reuseIdentifier, for: indexPath)
                as? LiveHomePreviewItemView
        else { return UICollectionViewCell() }
        configure(cell, at: indexPath.item)
        return cell
    }

    func collectionView(
        _ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt indexPath: IndexPath
    ) {
        guard let cell = cell as? LiveHomePreviewItemView else { return }
        cell.setActive(canPlay)
        guard !isAdjustingLayout else { return }
        if let session = prepareSession(at: indexPath.item) { attach(session, to: cell) }
        updateVolumes()
    }

    func collectionView(
        _ collectionView: UICollectionView, didEndDisplaying cell: UICollectionViewCell, forItemAt indexPath: IndexPath
    ) {
        guard let cell = cell as? LiveHomePreviewItemView else { return }
        cell.setActive(false)
        for session in sessions.values where session.player.superview === cell.playerContainer {
            session.player.removeFromSuperview()
            session.player.setVolume(0)
            if !isAdjustingLayout, !isPagingLocked { leaveRoom(session) }
        }
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        if let index = currentIndex { prewarm(around: index) }
        updateLoadingPresentation()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard canPlay, isScrolling, !isAdjustingLayout else { return }
        for path in collectionView.indexPathsForVisibleItems {
            if let session = prepareSession(at: path.item),
                let cell = collectionView.cellForItem(at: path) as? LiveHomePreviewItemView
            {
                attach(session, to: cell)
            }
        }
        updateVolumes()
        updateLoadingPresentation()
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { settleCurrentPage() }
    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { settleCurrentPage() }
    }
}
