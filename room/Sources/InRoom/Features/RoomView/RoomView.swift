import UIKit
import SnapKit
import Combine
import AtomicXCore

public final class RoomView: UIView {

    private enum RoomSection: Int {
        case screen = 0
        case participants = 1
    }

    private static let localVolumeKey = ""

    private let roomID: String
    private var cancellableSet = Set<AnyCancellable>()
    private var targetPageIndex: Int?
    private var speakerID: String?
    private var decidePlayablePageWorkItem: DispatchWorkItem?
    private var pageBeforeDrag = 0
    private var participants: [RoomParticipant] = []
    private var screenParticipant: RoomParticipant?
    private var floatingParticipant: RoomParticipant?
    private var localParticipantID: String?
    private var volumes: [String: Int] = [:]
    private var networkQualities: [String: NetworkInfo] = [:]
    private var playingPageIndex: Int?

    private let floatingView = RoomParticipantFloatView()
    private let flowLayout = RoomParticipantLayout()
    private let collectionView: UICollectionView

    private lazy var participantDataSource: UICollectionViewDiffableDataSource<RoomSection, String> = {
        UICollectionViewDiffableDataSource<RoomSection, String>(collectionView: collectionView) {
            [weak self] collectionView, indexPath, _ in
            guard let self else { return nil }
            let identifier = RoomSection(rawValue: indexPath.section) == .screen
                ? RoomParticipantScreenShareCell.reuseIdentifier
                : RoomParticipantCameraCell.reuseIdentifier
            let cell = collectionView.dequeueReusableCell(withReuseIdentifier: identifier, for: indexPath)
            self.configure(cell, at: indexPath)
            return cell
        }
    }()

    private let emptyLabel = UILabel()
    private let pageIndicator = RoomPageIndicatorView()

    init(roomID: String) {
        self.roomID = roomID
        collectionView = UICollectionView(frame: .zero, collectionViewLayout: flowLayout)
        super.init(frame: .zero)
        setupViews()
        setupConstraints()
        setupStyles()
        setupBindings()
        observeParticipants()
        showTargetPage()
        decidePlayablePage()
    }

    deinit {
        decidePlayablePageWorkItem?.cancel()
        setPlayingPage(nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override public func layoutSubviews() {
        super.layoutSubviews()
        collectionView.layoutIfNeeded()
        if floatingView.superview === self { floatingView.frame = flowLayout.floatingFrame() }
    }

    private func setupViews() {
        collectionView.register(RoomParticipantCameraCell.self, forCellWithReuseIdentifier: RoomParticipantCameraCell.reuseIdentifier)
        collectionView.register(RoomParticipantScreenShareCell.self,
                                forCellWithReuseIdentifier: RoomParticipantScreenShareCell.reuseIdentifier)
        addSubview(collectionView)
        addSubview(emptyLabel)
        addSubview(pageIndicator)
    }

    private func setupConstraints() {
        collectionView.snp.makeConstraints { $0.edges.equalToSuperview() }
        emptyLabel.snp.makeConstraints {
            $0.center.equalToSuperview()
            $0.leading.greaterThanOrEqualToSuperview().offset(16)
            $0.trailing.lessThanOrEqualToSuperview().offset(-16)
        }
        pageIndicator.snp.makeConstraints { $0.edges.equalToSuperview() }
    }

    private func setupStyles() {
        collectionView.delegate = self
        collectionView.backgroundColor = .clear
        collectionView.isPagingEnabled = true
        collectionView.showsHorizontalScrollIndicator = false
        collectionView.bounces = false
        collectionView.panGestureRecognizer.maximumNumberOfTouches = 1
        emptyLabel.font = .systemFont(ofSize: 14)
        emptyLabel.textAlignment = .center
        emptyLabel.numberOfLines = 0
        emptyLabel.isUserInteractionEnabled = false
        applyTheme()
    }

    private func setupBindings() {
        addGestureRecognizer(pageIndicator.tapGesture())
        pageIndicator.onPreviousPage = { [weak self] in self?.scrollToPage((self?.currentPageIndex ?? 0) - 1) }
        pageIndicator.onNextPage = { [weak self] in self?.scrollToPage((self?.currentPageIndex ?? 0) + 1) }
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(handleApplicationStateChanged),
                           name: UIApplication.didEnterBackgroundNotification, object: nil)
        center.addObserver(self, selector: #selector(handleApplicationStateChanged),
                           name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    private func applyTheme() {
        backgroundColor = UIColor.roomKitBgSurface
        emptyLabel.textColor = UIColor.roomKitFgSecondary
    }

    private var currentPageIndex: Int {
        let width = collectionView.bounds.width
        guard width > 0 else { return 0 }
        let index = Int((collectionView.contentOffset.x / width).rounded())
        return min(max(index, 0), max(flowLayout.pageCount - 1, 0))
    }

    private func observeParticipants() {
        let store = RoomParticipantStore.create(roomID: roomID)
        let volumes = store.state
            .subscribe(StatePublisherSelector(keyPath: \RoomParticipantState.speakingUsers))
            .removeDuplicates()
            .throttle(for: .seconds(RoomMicLevelView.updateInterval), scheduler: RunLoop.main, latest: true)
        Publishers.CombineLatest4(
            store.state.subscribe(StatePublisherSelector(keyPath: \RoomParticipantState.participantList)),
            store.state.subscribe(StatePublisherSelector(keyPath: \RoomParticipantState.participantWithScreen)),
            store.state.subscribe(StatePublisherSelector(keyPath: \RoomParticipantState.localParticipant)),
            volumes
        )
        .receive(on: RunLoop.main)
        .sink { [weak self] participants, screenParticipant, localParticipant, volumes in
            var volumes = volumes
            if let localID = localParticipant?.userID, !localID.isEmpty, let localVolume = volumes[Self.localVolumeKey] {
                volumes[localID] = localVolume
            }
            self?.updatePages(participants: participants, screenParticipant: screenParticipant,
                              localParticipant: localParticipant, volumes: volumes)
        }
        .store(in: &cancellableSet)

        store.state
            .subscribe(StatePublisherSelector(keyPath: \RoomParticipantState.networkQualities))
            .throttle(for: .seconds(RoomMicLevelView.updateInterval), scheduler: RunLoop.main, latest: true)
            .receive(on: RunLoop.main)
            .sink { [weak self] qualities in
                guard let self else { return }
                self.networkQualities = qualities
                self.refreshVisibleCells()
            }
            .store(in: &cancellableSet)
    }

    private func updatePages(participants: [RoomParticipant], screenParticipant: RoomParticipant?,
                             localParticipant: RoomParticipant?, volumes: [String: Int]) {
        let validLocal = localParticipant.flatMap { $0.userID.isEmpty ? nil : $0 }
        let speaker = selectSpeaker(participants: participants, localParticipant: validLocal, volumes: volumes)
        speakerID = speaker?.userID
        var seen = Set<String>()
        let members = participants.filter { !$0.userID.isEmpty && seen.insert($0.userID).inserted }
        let screen = screenParticipant.flatMap { $0.userID.isEmpty ? nil : $0 }
        let floating = screen == nil ? nil : (speaker ?? validLocal)

        if screen != nil && self.screenParticipant == nil {
            targetPageIndex = 0
            flowLayout.floatingPosition = RoomParticipantLayout.FloatingWindowPosition()
        }
        applyVideo(participants: members, screen: screen, floating: floating,
                   localParticipantID: validLocal?.userID, volumes: volumes)
        configureFloating()
        emptyLabel.isHidden = flowLayout.pageCount > 0
        updatePageIndicator()
        showTargetPage()
        decidePlayablePage()
    }

    private func selectSpeaker(participants: [RoomParticipant], localParticipant: RoomParticipant?,
                               volumes: [String: Int]) -> RoomParticipant? {
        var seen = Set<String>()
        let candidates = (participants + (localParticipant.map { [$0] } ?? [])).filter {
            !$0.userID.isEmpty && seen.insert($0.userID).inserted && $0.microphoneStatus == .on
        }
        let loudest = candidates
            .filter { (volumes[$0.userID] ?? 0) > 0 }
            .max { (volumes[$0.userID] ?? 0) < (volumes[$1.userID] ?? 0) }
        guard let current = candidates.first(where: { $0.userID == speakerID }) else { return loudest }
        return (volumes[current.userID] ?? 0) > 0 ? current : (loudest ?? current)
    }

    private func showTargetPage() {
        guard let target = targetPageIndex else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.targetPageIndex = nil
            self.collectionView.layoutIfNeeded()
            let index = min(max(target, 0), max(self.flowLayout.pageCount - 1, 0))
            self.collectionView.setContentOffset(
                CGPoint(x: CGFloat(index) * self.collectionView.bounds.width, y: 0), animated: false)
            self.updatePageIndicator()
            self.decidePlayablePage()
        }
    }

    private func updatePageIndicator() {
        pageIndicator.update(currentPage: currentPageIndex, pageCount: flowLayout.pageCount)
    }

    private func scrollToPage(_ index: Int) {
        pageIndicator.show()
        let target = min(max(index, 0), max(flowLayout.pageCount - 1, 0))
        decidePlayablePage()
        collectionView.setContentOffset(CGPoint(x: CGFloat(target) * collectionView.bounds.width, y: 0), animated: true)
    }

    private func decidePlayablePage() {
        decidePlayablePageWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let isViewVisible = self.isEffectivelyVisible && UIApplication.shared.applicationState != .background
            let canPlay = isViewVisible && self.targetPageIndex == nil
            self.setPlayingPage(canPlay ? self.currentPageIndex : nil)
        }
        decidePlayablePageWorkItem = workItem
        DispatchQueue.main.async(execute: workItem)
    }

    private func applyVideo(participants: [RoomParticipant],
                            screen: RoomParticipant?, floating: RoomParticipant?,
                            localParticipantID: String?, volumes: [String: Int]) {
        self.localParticipantID = localParticipantID
        self.volumes = volumes
        self.participants = participants
        screenParticipant = screen
        floatingParticipant = floating
        flowLayout.update(participantCount: participants.count, hasScreenShare: screen != nil,
                          hasFloatingWindow: floating != nil)
        if let playing = playingPageIndex, playing >= flowLayout.pageCount { setPlayingPage(nil) }
        if floating == nil {
            floatingView.release()
            floatingView.removeFromSuperview()
        }

        var snapshot = NSDiffableDataSourceSnapshot<RoomSection, String>()
        snapshot.appendSections([.screen, .participants])
        if let screen {
            snapshot.appendItems(["screen:\(screen.userID)"], toSection: .screen)
        }
        snapshot.appendItems(participants.map { "participant:\($0.userID)" }, toSection: .participants)
        guard snapshot.itemIdentifiers != participantDataSource.snapshot().itemIdentifiers else {
            refreshVisibleCells()
            return
        }
        participantDataSource.apply(snapshot, animatingDifferences: false)
        DispatchQueue.main.async { [weak self] in
            self?.refreshVisibleCells()
        }
    }

    private func refreshVisibleCells() {
        for indexPath in collectionView.indexPathsForVisibleItems {
            guard let cell = collectionView.cellForItem(at: indexPath) else { continue }
            configure(cell, at: indexPath)
        }
    }

    private func participant(at indexPath: IndexPath) -> RoomParticipant? {
        if indexPath.section == 0 { return screenParticipant }
        let index = flowLayout.participantIndex(forItem: indexPath.item)
        return participants.indices.contains(index) ? participants[index] : nil
    }

    private func isPlayingItem(_ indexPath: IndexPath) -> Bool {
        flowLayout.pageIndex(for: indexPath) == playingPageIndex
    }

    private func setPlayingPage(_ pageIndex: Int?) {
        playingPageIndex = pageIndex
        syncPlayback()
    }

    private func syncPlayback() {
        for cell in collectionView.visibleCells {
            guard let indexPath = collectionView.indexPath(for: cell) else { continue }
            setPlaying(isPlayingItem(indexPath), for: cell)
        }
        let hasScreenPage = screenParticipant != nil
        let isScreenPage = hasScreenPage && currentPageIndex == 0
        let floatingVisible = floatingView.superview === self && isScreenPage
        floatingView.isHidden = !floatingVisible
        floatingView.setPlaying(floatingVisible && playingPageIndex == 0)
    }

    private func configureFloating() {
        guard let participant = floatingParticipant else { return }
        let needsInitialLayout = floatingView.superview !== self
        if needsInitialLayout {
            insertSubview(floatingView, aboveSubview: collectionView)
        }
        floatingView.bind(participant: participant, localParticipantID: localParticipantID,
                          volume: volumes[participant.userID] ?? 0,
                          networkQuality: networkQualities[participant.userID]?.quality)
        if floatingView.onFloatingPan == nil {
            floatingView.onFloatingPan = { [weak self] state, translation in
                guard let self else { return }
                self.flowLayout.handleFloatingPan(of: self.floatingView, state: state, translation: translation)
                if state == .ended || state == .cancelled || state == .failed { self.setNeedsLayout() }
            }
        }
        syncPlayback()
        if needsInitialLayout { setNeedsLayout() }
    }

    private func configure(_ cell: UICollectionViewCell, at indexPath: IndexPath) {
        guard let participant = participant(at: indexPath),
              let cell = cell as? RoomParticipantCell else { return }
        cell.bind(participant: participant, localParticipantID: localParticipantID,
                  volume: volumes[participant.userID] ?? 0,
                  networkQuality: networkQualities[participant.userID]?.quality)
        cell.setPlaying(isPlayingItem(indexPath))
    }

    private var isEffectivelyVisible: Bool {
        guard window != nil else { return false }
        var view: UIView? = self
        while let current = view {
            if current.isHidden || current.alpha == 0 { return false }
            view = current.superview
        }
        return true
    }
}

extension RoomView {

    @objc private func handleApplicationStateChanged() {
        decidePlayablePage()
    }
}

extension RoomView: UICollectionViewDelegate {

    public func collectionView(_ collectionView: UICollectionView,
                               willDisplay cell: UICollectionViewCell,
                               forItemAt indexPath: IndexPath) {
        setPlaying(isPlayingItem(indexPath), for: cell)
        decidePlayablePage()
    }

    public func collectionView(_ collectionView: UICollectionView,
                               didEndDisplaying cell: UICollectionViewCell,
                               forItemAt indexPath: IndexPath) {
        setPlaying(false, for: cell)
    }

    private func setPlaying(_ playing: Bool, for cell: UICollectionViewCell) {
        (cell as? RoomParticipantCell)?.setPlaying(playing)
    }

    public func scrollViewDidScroll(_ scrollView: UIScrollView) {
        updatePageIndicator()
        decidePlayablePage()
    }

    public func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        pageBeforeDrag = currentPageIndex
        decidePlayablePage()
    }

    public func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { decidePlayablePage() }
    }

    public func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        if currentPageIndex != pageBeforeDrag { pageIndicator.show() }
        decidePlayablePage()
    }

    public func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        decidePlayablePage()
    }
}
