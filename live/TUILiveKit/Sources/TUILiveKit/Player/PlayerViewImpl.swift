import AtomicXCore
import Combine
import SnapKit
import UIKit

@MainActor final class PlayerViewImpl: UIView {
    static let onJoinChannelResultNotification = Notification.Name(
        "\(PlayerView.eventKeyPlayerView).\(PlayerView.eventSubKeyOnJoinChannelResult)")

    var onCloseClicked: (() -> Void)?
    var onJoinLiveClicked: (() -> Void)?

    private let videoView = PlayerVideoView()
    private let overlayView = PortraitLivingView()
    private let previewView = PreviewView()
    private let summaryView = SummaryView()
    private let closeButton = UIButton(type: .custom)
    private var isLandscapeAvailable = false
    private var isCommentComposerPresented = false
    private let orientationToggle = UIButton(type: .custom)
    private let landscapeOverlay = LandscapeLivingView()
    private var orientation: PlayerOrientation = .portrait
    private let player: AtomicPlayer

    let statusPublisher: CurrentValueSubject<PlayerStatus, Never>
    let isLandscapePublisher = CurrentValueSubject<Bool, Never>(false)

    var joinLiveEntranceEnabled = true {
        didSet {
            guard joinLiveEntranceEnabled != oldValue else { return }
            applyStatusPresentation()
        }
    }

    private(set) var liveInfo: LiveInfo?
    private var activeToast: LiveToast?
    private let screenAwakeOwner = UUID()
    private var isJoinedChannel = false
    private var isEntranceInitiatedJoin = false
    private var joiningLiveID: String?
    private var isClosing = false
    private var isPlayerHandedOver = false
    private var activatedRoomLiveID: String?
    private var playingLiveID: String?
    private var backgroundCamera: (liveID: String, isFront: Bool)?
    private var cameraRestoreID: UUID?
    private var backgroundMicrophone: String?
    private var microphoneRestoreID: UUID?
    private var pendingJoinCompletions: [(Result<LiveInfo, Error>) -> Void] = []
    private var pendingLeaveCompletions: [(Result<Void, Error>) -> Void] = []
    private var cancellables = Set<AnyCancellable>()

    override convenience init(frame: CGRect) { self.init(frame: frame, liveInfo: nil) }

    init(frame: CGRect, liveInfo: LiveInfo?) {
        var playing = false
        var joined = false
        let restoredPlayer = FloatingPlayerManager.getAtomicPlayer(liveID: liveInfo?.liveID ?? "") {
            restoredPlaying, restoredJoined in
            playing = restoredPlaying
            joined = restoredJoined
        }
        player = restoredPlayer ?? AtomicPlayer()
        statusPublisher = CurrentValueSubject(joined ? .inRoom : (playing ? .playing : .idle))
        super.init(frame: frame)
        configureUI()
        bindOverlay()
        bindGlobalState()
        NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification).sink { [weak self] _ in
            self?.updateScreenAwake()
            self?.suspendCapture()
        }.store(in: &cancellables)
        NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification).sink { [weak self] _ in
            self?.updateScreenAwake()
            self?.restoreCaptureIfNeeded()
            self?.restoreMicrophoneIfNeeded()
        }.store(in: &cancellables)
        if restoredPlayer != nil, let liveInfo {
            self.liveInfo = liveInfo
            isJoinedChannel = joined
            playingLiveID = playing ? liveInfo.liveID : nil
            videoView.setLiveInfo(liveInfo)
            previewView.bind(liveInfo)
            overlayView.bind(liveInfo)
            overlayView.setJoinedChannel(joined)
            if joined { activateRoomFeatures(liveID: liveInfo.liveID) }
            applyStatusPresentation()
        } else if let liveInfo {
            setLiveInfo(liveInfo)
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard !isPlayerHandedOver else { return }
        updateScreenAwake()
        if window != nil {
            AdvancedBeautySession.shared.acquire(self)
            if playingLiveID != nil || isJoinedChannel {
                player.setView(videoView.coreView)
                LiveKitLog.info(
                    "[PiP] attached liveID=\(liveID ?? "") player=\(ObjectIdentifier(player)) "
                        + "view=\(ObjectIdentifier(videoView.coreView))")
            }
        } else {
            AdvancedBeautySession.shared.release(self)
        }
        if window == nil {
            activeToast?.dismiss()
            backgroundCamera = nil
            cameraRestoreID = nil
            clearBackgroundMicrophone()
            overlayView.invalidateCoGuestCameraRequests(allowRestore: false)
        } else {
            restoreCaptureIfNeeded()
            restoreMicrophoneIfNeeded()
        }
    }

    func setLiveInfo(_ liveInfo: LiveInfo) {
        guard !isPlayerHandedOver else { return }
        let liveIDChanged = self.liveInfo?.liveID != liveInfo.liveID
        guard liveIDChanged else {
            self.liveInfo = liveInfo
            videoView.setLiveInfo(liveInfo)
            previewView.bind(liveInfo)
            overlayView.updateLiveInfo(liveInfo)
            landscapeOverlay.bind(liveInfo)
            return
        }
        activeToast?.dismiss()
        backgroundCamera = nil
        cameraRestoreID = nil
        clearBackgroundMicrophone()
        resetOrientation()
        stopPlay()
        leaveChannelSilently()
        isJoinedChannel = false
        overlayView.prepareForReuse()
        overlayView.dismissInteractionOverlays(resetCommentDraft: true)
        self.liveInfo = liveInfo
        videoView.setLiveInfo(liveInfo)
        previewView.bind(liveInfo)
        overlayView.bind(liveInfo)
        landscapeOverlay.bind(liveInfo)
        overlayView.setJoinedChannel(isJoinedChannel)
        updateStatus(.idle)
        applyStatusPresentation()
    }

    var contentSafeAreaInsets: UIEdgeInsets = .zero {
        didSet {
            guard contentSafeAreaInsets != oldValue else { return }
            overlayView.setContentSafeAreaInsets(contentSafeAreaInsets)
            layoutMargins = contentSafeAreaInsets
        }
    }

    func startPlay() {
        guard !isPlayerHandedOver else {
            LiveKitLog.info("startPlay skipped, player handed over")
            return
        }
        guard let liveID = liveInfo?.liveID else {
            LiveKitLog.error("startPlay failed, liveInfo is null")
            return
        }
        guard !liveID.isEmpty else {
            LiveKitLog.error("startPlay failed, roomId is empty")
            return
        }
        clearEndedState()
        if playingLiveID == liveID {
            LiveKitLog.info("startPlay skipped, already playing, roomId:\(liveID)")
            return
        }
        stopPlay()
        LiveKitLog.info("startPlay, roomId:\(liveID)")
        playingLiveID = liveID
        videoView.coreView.setLiveID(liveID)
        player.setView(videoView.coreView)
        player.startPlay(url: "livekit://liveid=\(liveID)")
        if !isJoinedChannel { updateStatus(.playing) }
    }

    func stopPlay() {
        guard !isPlayerHandedOver else { return }
        activeToast?.dismiss()
        guard playingLiveID != nil else { return }
        player.stopPlay()
        resetOrientation()
        playingLiveID = nil
        if statusPublisher.value == .playing { updateStatus(.idle) }
    }

    func setVolume(_ volume: Int) {
        guard !isPlayerHandedOver else { return }
        player.setVolume(volume)
    }

    func joinChannel(completion: ((Result<LiveInfo, Error>) -> Void)?) {
        guard !isPlayerHandedOver else { return }
        guard let liveInfo else {
            completion?(.failure(PlayerViewImplError.noLiveInfo))
            return
        }
        if isJoinedChannel {
            completion?(.success(liveInfo))
            return
        }
        if let completion { pendingJoinCompletions.append(completion) }
        if joiningLiveID == liveInfo.liveID { return }
        joiningLiveID = liveInfo.liveID
        videoView.setLiveInfo(liveInfo)
        KeyMetrics.reportAtomicMetrics(KeyMetrics.liveIntegrationSuccessful)
        KeyMetrics.setComponent(KeyMetrics.componentLiveStream)
        player.joinChannel(liveID: liveInfo.liveID) { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                guard self.joiningLiveID == liveInfo.liveID, self.liveInfo?.liveID == liveInfo.liveID else { return }
                self.joiningLiveID = nil
                switch result {
                case .success: self.handleJoinSuccess(liveInfo: liveInfo)
                case .failure(let error): self.handleJoinFailure(liveInfo: liveInfo, error: error)
                }
            }
        }
    }

    func leaveChannel(completion: ((Result<Void, Error>) -> Void)?) {
        guard !isPlayerHandedOver else { return }
        activeToast?.dismiss()
        guard liveInfo?.liveID != nil, isJoinedChannel else {
            completion?(.success(()))
            return
        }
        if let completion { pendingLeaveCompletions.append(completion) }
        performLeave()
    }

    var liveID: String? { liveInfo?.liveID }

    var canEnterFloating: Bool {
        !isPlayerHandedOver && window != nil && isJoinedChannel && statusPublisher.value == .inRoom
            && UIApplication.shared.applicationState != .background
    }

    func requestFloatingView() {
        guard canEnterFloating, let liveInfo else { return }
        _ = FloatingPlayerManager.enterFloatingView(
            player: player, liveID: liveInfo.liveID, hostUserID: liveInfo.liveOwner.userID,
            isPlaying: playingLiveID != nil, isJoinedChannel: isJoinedChannel,
            onHandedOver: { [weak self] in self?.handOverFloatingState() })
    }

    private func handOverFloatingState() {
        guard !isPlayerHandedOver else { return }
        isPlayerHandedOver = true
        activeToast?.dismiss()
        overlayView.deactivateCoGuest()
        deactivateRoomFeatures()
        overlayView.setJoinedChannel(false)
        BottomSheetView.dismissAll()
        cancellables.removeAll()
        AdvancedBeautySession.shared.release(self)
        LiveScreenAwake.setEnabled(screenAwakeOwner, false)
    }

    private func leaveChannelSilently() {
        guard isJoinedChannel, liveInfo?.liveID != nil else { return }
        performLeave()
    }

    private func performLeave() {
        guard !isPlayerHandedOver else { return }
        activeToast?.dismiss()
        backgroundCamera = nil
        cameraRestoreID = nil
        clearBackgroundMicrophone()
        overlayView.deactivateCoGuest()
        deactivateRoomFeatures()
        overlayView.setJoinedChannel(false)
        isJoinedChannel = false
        player.leaveChannel()
        if statusPublisher.value != .end { updateStatus(playingLiveID != nil ? .playing : .idle) }
        drainPendingLeaveCompletions(.success(()))
    }

    private func handleJoinSuccess(liveInfo: LiveInfo) {
        CoGuestStore.create(liveID: liveInfo.liveID).disConnect(completion: nil)
        isJoinedChannel = true
        let entranceInitiated = isEntranceInitiatedJoin
        isEntranceInitiatedJoin = false
        activateRoomFeatures(liveID: liveInfo.liveID)
        overlayView.setJoinedChannel(true)
        overlayView.bind(liveInfo)
        updateStatus(.inRoom)
        NotificationCenter.default.post(
            name: PlayerViewImpl.onJoinChannelResultNotification, object: nil,
            userInfo: [PlayerView.eventSubKeyOnJoinChannelParamsKey: liveInfo])
        if entranceInitiated { onJoinLiveClicked?() }
        drainPendingJoinCompletions(.success(liveInfo))
    }

    private func handleJoinFailure(liveInfo: LiveInfo, error: Error) {
        isEntranceInitiatedJoin = false
        showSummaryView()
        drainPendingJoinCompletions(.failure(error))
    }

    private func showSummaryView(reason: String? = nil) {
        guard let liveInfo else { return }
        summaryView.bind(liveInfo, reason: reason)
        updateStatus(.end)
        applyStatusPresentation()
    }

    private func clearEndedState() {
        guard statusPublisher.value == .end else { return }
        updateStatus(playingLiveID != nil ? .playing : .idle)
    }

    private func configureUI() {
        backgroundColor = LiveTheme.Color.canvasBackground
        preservesSuperviewLayoutMargins = false
        insetsLayoutMarginsFromSafeArea = false
        layoutMargins = .zero

        configureCloseButton()
        configureOrientationToggle()

        [videoView, overlayView, previewView, summaryView, closeButton, orientationToggle, landscapeOverlay].forEach(
            addSubview)

        [videoView, overlayView, previewView, summaryView].forEach { view in
            view.snp.makeConstraints { make in make.edges.equalToSuperview() }
        }

        orientationToggle.snp.makeConstraints { make in
            make.trailing.equalToSuperview().offset(-20)
            make.centerY.equalToSuperview().offset(70)
            make.size.equalTo(28)
        }
        landscapeOverlay.snp.makeConstraints { make in make.edges.equalToSuperview() }
        bindLandscape()

        closeButton.snp.makeConstraints { make in
            make.trailing.equalTo(layoutMarginsGuide.snp.trailing).offset(-12)
            // Match the 36pt header center at safe-area top + 28pt.
            make.centerY.equalTo(layoutMarginsGuide.snp.top).offset(28)
            make.width.height.equalTo(26)
        }

        applyStatusPresentation()
    }

    private func configureOrientationToggle() {
        orientationToggle.setImage(LiveKitResources.image(named: "livekit_landscape_switch"), for: .normal)
        orientationToggle.contentHorizontalAlignment = .fill
        orientationToggle.contentVerticalAlignment = .fill
        orientationToggle.imageView?.contentMode = .scaleAspectFit
        orientationToggle.adjustsImageWhenHighlighted = false
        orientationToggle.accessibilityLabel = "切换横屏"
        orientationToggle.addAction(
            UIAction { [weak self] _ in self?.applyOrientation(.landscape) }, for: .touchUpInside)
        orientationToggle.isHidden = true
    }

    private func configureCloseButton() {
        closeButton.setImage(LiveKitResources.image(named: "livekit_living_close"), for: .normal)
        closeButton.imageView?.contentMode = .center
        closeButton.backgroundColor = UIColor(red: 0.039, green: 0.047, blue: 0.071, alpha: 0.22)
        closeButton.layer.cornerRadius = 13
        closeButton.layer.masksToBounds = true
        closeButton.layer.borderColor = UIColor.white.withAlphaComponent(0.08).cgColor
        closeButton.layer.borderWidth = 1
        closeButton.accessibilityLabel = LiveKitResources.localizedString("tuilivekit.player.close_room")
        closeButton.addAction(UIAction { [weak self] _ in self?.handleClose() }, for: .touchUpInside)
    }

    private func applyStatusPresentation() {
        let status = statusPublisher.value
        let showsEntrance = joinLiveEntranceEnabled && (status == .idle || status == .playing)
        let showsOverlay = status == .inRoom || status == .coGuest
        let showsSummary = status == .end

        videoView.setPlayerStatus(status)
        previewView.isHidden = !showsEntrance
        overlayView.isHidden = !showsOverlay
        summaryView.isHidden = !showsSummary
        videoView.isHidden = showsSummary
        closeButton.isHidden = !showsOverlay

        if showsSummary { bringSubviewToFront(summaryView) }
        if showsOverlay { bringSubviewToFront(closeButton) }
        if showsEntrance { previewView.setEnabled(true) }
        applyOrientationPresentation()
    }

    private func applyOrientationPresentation() {
        let showsOverlay = statusPublisher.value == .inRoom || statusPublisher.value == .coGuest
        let landscape = orientation == .landscape
        landscapeOverlay.isHidden = !(showsOverlay && landscape)
        let showsOrientationToggle = showsOverlay && !landscape && isLandscapeAvailable && !isCommentComposerPresented
        orientationToggle.isHidden = !showsOrientationToggle
        closeButton.isHidden = !showsOverlay || landscape
    }

    private func bindLandscape() {
        landscapeOverlay.onExitLandscape = { [weak self] in self?.applyOrientation(.portrait) }
    }

    private func applyOrientation(_ next: PlayerOrientation) {
        if next == .landscape && !isLandscapeAvailable { return }
        guard orientation != next else { return }
        orientation = next
        isLandscapePublisher.send(next == .landscape)
        // liveInfo must already be initialized before the landscape view owns the screen.
        if next == .landscape, let liveInfo = liveInfo { landscapeOverlay.bind(liveInfo) }
        LandscapeManager.apply(next, from: self)
        overlayView.setLandscapeMode(next == .landscape)
        if next == .landscape { landscapeOverlay.showControls() } else { landscapeOverlay.closePanel() }
        applyOrientationPresentation()
    }

    /// Returns true when the landscape capability changed.
    private func update(videoWidth: Int, videoHeight: Int) -> Bool {
        guard videoWidth > 0, videoHeight > 0 else { return false }
        let value = videoWidth > videoHeight
        guard value != isLandscapeAvailable else { return false }
        isLandscapeAvailable = value
        return true
    }

    private func reset() { isLandscapeAvailable = false }

    private func handleStatistics(videoWidth: Int, videoHeight: Int) {
        guard update(videoWidth: videoWidth, videoHeight: videoHeight) else { return }
        if !isLandscapeAvailable, orientation == .landscape { applyOrientation(.portrait) }
        applyOrientationPresentation()
    }

    private func resetOrientation() {
        reset()
        applyOrientation(.portrait)
        applyOrientationPresentation()
    }

    private func bindOverlay() {
        overlayView.videoSeatRegions = { [weak self] in
            guard let self, self.isJoinedChannel else { return [] }
            return self.videoView.visibleSeatRegions(in: self.overlayView)
        }
        videoView.onGeometryChanged = { [weak self] in
            guard let self else { return }
            self.videoView.refreshConnectionPresentation()
            self.overlayView.setCoHostConnected(self.videoView.isCoHostConnected)
            self.overlayView.setNeedsLayout()
        }
        overlayView.onToast = { [weak self] message in
            guard let self, self.isJoinedChannel else { return }
            self.showToast(message)
        }
        overlayView.onCoGuestUiStateChanged = { [weak self] state in self?.handleCoGuestUiState(state) }
        overlayView.player = player
        landscapeOverlay.player = player
        overlayView.onFloatingWindowRequested = { [weak self] in
            guard let self else { return }
            self.requestFloatingView()
        }
        overlayView.onCommentComposerPresentationChanged = { [weak self] isPresented in
            guard let self, self.isCommentComposerPresented != isPresented else { return }
            self.isCommentComposerPresented = isPresented
            self.applyOrientationPresentation()
        }
        previewView.onTapEnter = { [weak self] in self?.handleJoinLiveEntranceTap() }
    }

    private func handleJoinLiveEntranceTap() {
        guard !isPlayerHandedOver, !isJoinedChannel else { return }
        previewView.setEnabled(false)
        isEntranceInitiatedJoin = true
        joinChannel(completion: nil)
    }

    private func handleClose() {
        guard !isPlayerHandedOver, !isClosing else { return }
        isClosing = true
        activeToast?.dismiss()
        leaveChannel { [weak self] _ in
            guard let self else { return }
            BottomSheetView.dismissAll()
            isClosing = false
            onCloseClicked?()
        }
    }

    private func bindGlobalState() {
        player.playerEvent.receive(on: DispatchQueue.main).sink { [weak self] event in
            guard let self, !self.isPlayerHandedOver else { return }
            switch event {
            case .liveEnded:
                guard self.isJoinedChannel || self.joiningLiveID != nil || self.playingLiveID != nil,
                    self.summaryView.isHidden
                else { return }
                self.finishRoom()
                self.showSummaryView()
            case let .kickedOut(reason, _):
                guard self.isJoinedChannel || self.joiningLiveID != nil else { return }
                let key: String
                switch reason {
                case .BY_ADMIN: key = "removed"
                case .BY_LOGGED_ON_OTHER_DEVICE: key = "other_device"
                case .BY_SERVER: key = "server"
                case .FOR_NETWORK_DISCONNECTED: key = "network"
                case .FOR_LIVE_CHANNEL_EXPIRED: key = "expired"
                @unknown default: key = "removed"
                }
                let message = LiveKitResources.localizedString("tuilivekit.player.interruption." + key)
                self.finishRoom()
                self.showSummaryView(reason: message)
            default: break
            }
        }.store(in: &cancellables)

        player.state.subscribe().receive(on: DispatchQueue.main).sink { [weak self] state in
            self?.handleStatistics(videoWidth: state.statistics.videoWidth, videoHeight: state.statistics.videoHeight)
        }.store(in: &cancellables)
    }

    private func isCurrentGuest(in liveID: String) -> Bool {
        guard let userID = LoginStore.shared.state.value.loginUserInfo?.userID, !userID.isEmpty else { return false }
        return CoGuestStore.create(liveID: liveID).state.value.connected.contains { $0.userID == userID }
    }

    private func suspendCapture() {
        guard !isPlayerHandedOver, window != nil, isJoinedChannel, statusPublisher.value == .coGuest,
            let liveID = liveInfo?.liveID
        else { return }
        let userID = LoginStore.shared.state.value.loginUserInfo?.userID ?? ""
        let seat = CoGuestStore.create(liveID: liveID).state.value.connected.first { $0.userID == userID }
        let onSeat = !userID.isEmpty && seat != nil
        let state = DeviceStore.shared.state.value
        if onSeat && backgroundCamera == nil && (state.cameraStatus == .on || overlayView.isCoGuestOpeningCamera) {
            backgroundCamera = (liveID, state.isFrontCamera)
        }
        cameraRestoreID = nil
        let wasOpening = overlayView.invalidateCoGuestCameraRequests(allowRestore: backgroundCamera != nil)
        if (onSeat && backgroundCamera != nil) || wasOpening { DeviceStore.shared.closeLocalCamera() }
        microphoneRestoreID = nil
        if seat?.microphoneStatus == .on {
            if backgroundMicrophone == nil { backgroundMicrophone = liveID }
            LiveSeatStore.create(liveID: liveID).muteMicrophone()
        }
    }

    private func restoreCaptureIfNeeded() {
        guard !isPlayerHandedOver, let camera = backgroundCamera, cameraRestoreID == nil, window != nil,
            UIApplication.shared.applicationState != .background, isJoinedChannel, statusPublisher.value == .coGuest,
            liveInfo?.liveID == camera.liveID, isCurrentGuest(in: camera.liveID)
        else { return }
        let operationID = UUID()
        cameraRestoreID = operationID
        BeautyPreferences.restore()
        DeviceStore.shared.openLocalCamera(isFront: camera.isFront) { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                guard self.cameraRestoreID == operationID else {
                    if shouldStopCaptureForHostUnavailable(window: self.window)
                        || (self.liveInfo?.liveID == camera.liveID
                            && (!self.isJoinedChannel || self.statusPublisher.value != .coGuest))
                    {
                        DeviceStore.shared.closeLocalCamera()
                    }
                    return
                }
                self.cameraRestoreID = nil
                guard !shouldStopCaptureForHostUnavailable(window: self.window), self.isJoinedChannel,
                    self.statusPublisher.value == .coGuest, self.liveInfo?.liveID == camera.liveID,
                    self.isCurrentGuest(in: camera.liveID)
                else {
                    self.backgroundCamera = nil
                    DeviceStore.shared.closeLocalCamera()
                    return
                }
                self.backgroundCamera = nil
                if case .failure = result { DeviceStore.shared.closeLocalCamera() }
            }
        }
    }

    private func clearBackgroundMicrophone() {
        backgroundMicrophone = nil
        microphoneRestoreID = nil
    }

    private func restoreMicrophoneIfNeeded() {
        guard !isPlayerHandedOver, let liveID = backgroundMicrophone, microphoneRestoreID == nil, window != nil,
            UIApplication.shared.applicationState != .background, isJoinedChannel, statusPublisher.value == .coGuest,
            liveInfo?.liveID == liveID, let userID = LoginStore.shared.state.value.loginUserInfo?.userID,
            !userID.isEmpty,
            let seat = CoGuestStore.create(liveID: liveID).state.value.connected.first(where: { $0.userID == userID })
        else { return }
        guard seat.allowOpenMicrophone else {
            clearBackgroundMicrophone()
            return
        }
        let operationID = UUID()
        microphoneRestoreID = operationID
        LiveSeatStore.create(liveID: liveID).unmuteMicrophone { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                guard self.microphoneRestoreID == operationID else {
                    if self.backgroundMicrophone == liveID, shouldStopCaptureForHostUnavailable(window: self.window) {
                        LiveSeatStore.create(liveID: liveID).muteMicrophone()
                    }
                    return
                }
                self.microphoneRestoreID = nil
                let currentSeat = CoGuestStore.create(liveID: liveID).state.value.connected.first {
                    $0.userID == userID
                }
                guard case .success = result, self.backgroundMicrophone == liveID,
                    !shouldStopCaptureForHostUnavailable(window: self.window), self.isJoinedChannel,
                    self.statusPublisher.value == .coGuest, self.liveInfo?.liveID == liveID,
                    currentSeat?.allowOpenMicrophone == true
                else {
                    self.clearBackgroundMicrophone()
                    if currentSeat != nil, self.liveInfo?.liveID == liveID,
                        shouldStopCaptureForHostUnavailable(window: self.window)
                    {
                        LiveSeatStore.create(liveID: liveID).muteMicrophone()
                    }
                    return
                }
                self.backgroundMicrophone = nil
            }
        }
    }

    private func handleCoGuestUiState(_ uiState: CoGuestStatus) {
        guard !isPlayerHandedOver, isJoinedChannel else { return }
        switch uiState {
        case .requesting, .coGuesting:
            updateStatus(.coGuest)
            if uiState == .coGuesting { restoreMicrophoneIfNeeded() }
        case .idle:
            backgroundCamera = nil
            cameraRestoreID = nil
            clearBackgroundMicrophone()
            if statusPublisher.value == .coGuest { updateStatus(.inRoom) }
        }
    }

    deinit {
        let handedOver = isPlayerHandedOver
        let playing = playingLiveID != nil
        let joined = isJoinedChannel
        let shouldStop = !handedOver && playing
        let shouldLeave = !handedOver && joined
        Task { @MainActor [screenAwakeOwner, player] in
            LiveScreenAwake.setEnabled(screenAwakeOwner, false)
            if shouldStop { player.stopPlay() }
            if shouldLeave { player.leaveChannel() }
        }
    }

    private func updateScreenAwake() {
        guard !isPlayerHandedOver else { return }
        let status = statusPublisher.value
        let playing = status == .playing || status == .inRoom || status == .coGuest
        LiveScreenAwake.setEnabled(
            screenAwakeOwner, window != nil && playing && UIApplication.shared.applicationState != .background)
    }

    private func updateStatus(_ newValue: PlayerStatus) {
        guard statusPublisher.value != newValue else { return }
        statusPublisher.send(newValue)
        updateScreenAwake()
        if newValue == .end { resetOrientation() }
        applyStatusPresentation()
    }

    private func showToast(_ message: String) {
        guard !isPlayerHandedOver, window != nil else { return }
        activeToast?.dismiss()
        activeToast = LiveToast.show(message)
    }

    private func finishRoom() {
        guard !isPlayerHandedOver else { return }
        joiningLiveID = nil
        backgroundCamera = nil
        cameraRestoreID = nil
        clearBackgroundMicrophone()
        isJoinedChannel = false
        isEntranceInitiatedJoin = false
        stopPlay()
        overlayView.deactivateCoGuest()
        deactivateRoomFeatures()
        overlayView.setJoinedChannel(false)
        BottomSheetView.dismissAll()
        drainPendingJoinCompletions(.failure(PlayerViewImplError.roomEnded))
    }

    private func drainPendingJoinCompletions(_ result: Result<LiveInfo, Error>) {
        let completions = pendingJoinCompletions
        pendingJoinCompletions.removeAll()
        completions.forEach { $0(result) }
    }

    private func drainPendingLeaveCompletions(_ result: Result<Void, Error>) {
        let completions = pendingLeaveCompletions
        pendingLeaveCompletions.removeAll()
        completions.forEach { $0(result) }
    }

    private func activateRoomFeatures(liveID: String) {
        guard activatedRoomLiveID != liveID else { return }
        let hostUserID = liveInfo?.liveOwner.userID ?? ""
        overlayView.activateRoomFeatures(liveID: liveID, hostUserID: hostUserID)
        activatedRoomLiveID = liveID
    }

    private func deactivateRoomFeatures() {
        guard activatedRoomLiveID != nil else { return }
        overlayView.deactivateRoomFeatures()
        activatedRoomLiveID = nil
    }

}

enum PlayerViewImplError: Error {
    case noLiveInfo
    case roomEnded
}
