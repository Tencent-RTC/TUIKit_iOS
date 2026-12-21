import UIKit
import AtomicXCore
import Combine
import SnapKit

final class PusherLivingView: UIView {
    // MARK: - Outputs

    var onShowBeauty: (() -> Void)?
    var onEnd: (() -> Void)?
    var onToggleMute: (() -> Void)?
    var onPause: (() -> Void)?
    var onResume: (() -> Void)?
    var onFlipCamera: (() -> Void)?
    weak var settingsActionHandler: PusherSettingsActionHandling? {
        didSet { settingsView.settingsActionHandler = settingsActionHandler }
    }
    weak var coGuestActionHandler: PusherCoGuestActionHandling? {
        didSet {
            coGuestSettingsView.actionHandler = coGuestActionHandler
            coGuestAudienceManageView.actionHandler = coGuestActionHandler
        }
    }
    weak var coHostStore: PusherCoHostStore?
    var onCoGuestStageTap: ((CGPoint) -> Bool)?
    var coGuestSmallWindowRegions: (() -> [CGRect])?
    var coGuestGridRegions: (() -> [CGRect])?

    // MARK: - Feature Dependencies

    private let liveID: String
    private let audienceStore: PusherAudienceStore
    private let likeStore: LikeStore
    private var commentToast: LiveToast?
    private let musicView: PusherMusicView

    // MARK: - Child Views

    private let topScrim = LivingScrimView(direction: .top)
    private let bottomScrim = LivingScrimView(direction: .bottom)
    private let likeAnimationView = LikeAnimationView()
    private var giftDisplayView: GiftDisplayView?
    private let headerView = LiveHeaderView()
    private let messageListView = BarrageStreamView()
    private let bottomToolbar = LiveBottomToolbarView()
    private let settingsView = PusherLivingSettingsView()
    private let commentComposer = BarrageInputView()
    private let pauseOverlay = PusherPauseOverlayView()
    private let audienceListView = PusherAudienceListView()
    private let audienceManageView = PusherAudienceManageView()
    private let endConfirmationView = PusherEndConfirmationView()
    private let coGuestSettingsView = PusherCoGuestSettingsView()
    private let coGuestAudienceManageView = PusherCoGuestAudienceManageView()
    private let coHostCandidateListView = PusherCoHostCandidateListView()
    private let coHostActionsView = PusherCoHostActionsView()
    private let coHostIncomingInviteView = PusherCoHostIncomingInviteView()
    private let coHostDurationScrim = LivingScrimView(direction: .horizontalCenter)
    private let coHostDurationLabel = UILabel()
    private let liveStatusView: PusherLiveStatusView

    // MARK: - Presentation State

    private var viewerCount = 0
    private var isPaused = false
    private var isMusicInBackground = false
    private var musicLifecycleCancellables = Set<AnyCancellable>()
    private var lastStageTapTime: TimeInterval = 0
    private var coHostState = PusherCoHostStore.State()
    private var coHostNextPanel: (() -> Void)?
    private var incomingPresentationID: UUID?
    private var coGuestState = PusherCoGuestStore.State()
    private var audienceState = PusherAudienceStore.State()
    private var renderedAudienceState: PusherAudienceStore.State?
    private var likeCancellables = Set<AnyCancellable>()
    private var likeSessionID: UUID?
    private var likeCount = 0
    private var isLikeActive = false

    init(liveID: String) {
        self.liveID = liveID
        audienceStore = PusherAudienceStore(liveID: liveID)
        likeStore = LikeStore.create(liveID: liveID)
        musicView = PusherMusicView(liveID: liveID)
        liveStatusView = PusherLiveStatusView(liveID: liveID)
        super.init(frame: .zero)
        configureUI()
        bindAudienceStore()
        renderLikes()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func layoutSubviews() {
        super.layoutSubviews()
        messageListView.setNeedsLayout()
        updateCoHostDurationLayout()
    }
}

// MARK: - Stage Rendering

extension PusherLivingView {
    func updateHost(name: String, avatarURL: String) {
        headerView.bindHost(name: name, avatarURL: avatarURL)
        coHostCandidateListView.bindHostAvatar(avatarURL)
    }

    func updateSettings(_ settings: PusherSettingsState) { settingsView.bind(settings) }

    func updateDeviceStatus(_ status: PusherDeviceStatusState, isMuted: Bool, captureVolume: Int) {
        headerView.bindNetworkQuality(status.networkQuality)
        liveStatusView.updateDeviceStatus(status, isMuted: isMuted, captureVolume: captureVolume)
    }

    func updateElapsedSeconds(_ seconds: Int) {
        headerView.bindElapsedSeconds(seconds)
        updateCoHostDuration()
        coHostIncomingInviteView.updateCountdown()
        liveStatusView.updateElapsedSeconds(seconds)
    }

    func updatePause(isPaused: Bool, seconds: Int) {
        if self.isPaused != isPaused {
            self.isPaused = isPaused
            messageListView.setSuspended(isPaused)
            giftDisplayView?.setSuspended(isPaused)
        }
        updateMusicSuspension()
        pauseOverlay.bind(isPaused: isPaused, seconds: seconds)
    }

}

// MARK: - Audience Lifecycle

extension PusherLivingView {
    func activateAudience() { audienceStore.activate() }

    func refreshAudience() { audienceStore.refresh() }

    func deactivateAudience(resetState: Bool) { audienceStore.deactivate(resetState: resetState) }
}

// MARK: - Like Lifecycle

extension PusherLivingView {
    func activateLikes() {
        guard !isLikeActive else { return }
        isLikeActive = true
        let sessionID = UUID()
        likeSessionID = sessionID
        updateLikeCount(likeStore.state.value.totalLikeCount)
        likeStore.state.subscribe().receive(on: DispatchQueue.main).sink { [weak self] state in
            guard let self, self.isLikeActive, self.likeSessionID == sessionID else { return }
            self.updateLikeCount(state.totalLikeCount)
        }.store(in: &likeCancellables)
        likeAnimationView.bind(liveID: liveID)
    }

    func deactivateLikes(resetState: Bool) {
        likeSessionID = nil
        isLikeActive = false
        likeCancellables.removeAll()
        likeAnimationView.unbind()
        if resetState {
            likeCount = 0
            renderLikes()
        }
    }
}

// MARK: - Comment Lifecycle

extension PusherLivingView {
    func activateComments() {
        messageListView.bind(liveID: liveID, presentationSuspended: isPaused)
        // Subscribe before startPush: the SDK gift stream does not replay events on connection.
        let display = GiftDisplayView(liveID: liveID)
        display.setSuspended(isPaused)
        giftDisplayView = display
        insertSubview(display, belowSubview: settingsView)
        display.snp.makeConstraints { $0.edges.equalToSuperview() }
    }

    func deactivateComments(resetState: Bool) {
        giftDisplayView?.removeFromSuperview()
        giftDisplayView = nil
        commentComposer.reset()
        messageListView.unbind(keepingMessages: !resetState)
        commentToast?.dismiss()
        commentToast = nil
    }
}

// MARK: - Music Lifecycle

extension PusherLivingView {
    func activateMusic() {
        musicLifecycleCancellables.removeAll()
        isMusicInBackground = UIApplication.shared.applicationState == .background
        musicView.activate()
        updateMusicSuspension()
        NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification).sink { [weak self] _ in
            self?.isMusicInBackground = true
            self?.updateMusicSuspension()
        }.store(in: &musicLifecycleCancellables)
        NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification).sink { [weak self] _ in
            self?.isMusicInBackground = false
            self?.updateMusicSuspension()
        }.store(in: &musicLifecycleCancellables)
    }

    func deactivateMusic() {
        musicLifecycleCancellables.removeAll()
        musicView.deactivate()
    }

    private func updateMusicSuspension() { musicView.setSuspended(isPaused || isMusicInBackground) }
}

// MARK: - Root Coordination

extension PusherLivingView {
    func resetAfterStartFailure() {
        lastStageTapTime = 0
        deactivateAudience(resetState: true)
        deactivateLikes(resetState: true)
        deactivateComments(resetState: true)
        deactivateMusic()
        updatePause(isPaused: false, seconds: 0)
        updateElapsedSeconds(0)
        settingsView.cancelPendingAction()
        audienceListView.cancelPendingSelection()
        let sheets: [BottomSheetView] = [
            settingsView, musicView, audienceListView, audienceManageView, endConfirmationView, coGuestSettingsView,
            liveStatusView, coGuestAudienceManageView,
        ]
        sheets.forEach { $0.dismiss() }
    }

    func updateCoGuest(_ state: PusherCoGuestStore.State) {
        coGuestState = state
        coGuestSettingsView.bind(state)
        coGuestAudienceManageView.bind(state)
        bottomToolbar.setCoGuestUnread(state.hasUnreadApplicant)
        // Requests arriving while the drawer is already open are visible to the
        // host, so they must not leave the dot lit after the drawer closes.
        if state.hasUnreadApplicant, !coGuestSettingsView.isHidden { coGuestActionHandler?.markApplicantsSeen() }
    }

    func setCoGuestStageActive(_ isActive: Bool) { bottomToolbar.setCoGuestStageActive(isActive) }

    func showCoGuestActions(userID: String) {
        guard let user = coGuestState.connected.first(where: { $0.userID == userID }) else { return }
        coGuestAudienceManageView.show(user: user, isPending: coGuestState.pendingUserIDs.contains(userID))
    }
}

// MARK: - Host Connection

extension PusherLivingView {
    func updateCoHost(_ state: PusherCoHostStore.State) {
        let changedConnection = state.isConnected != coHostState.isConnected
        coHostState = state
        coHostCandidateListView.bind(state)
        coHostActionsView.bind(state)
        coHostIncomingInviteView.bind(state)
        updateCoHostDuration()
        if changedConnection {
            dismissCoHost()
            setNeedsLayout()
        }
        showPendingCoHostInvitation()
    }

    func dismissCoHost() {
        coHostNextPanel = nil
        incomingPresentationID = nil
        coHostCandidateListView.dismiss()
        coHostActionsView.dismiss()
        coHostIncomingInviteView.dismiss()
    }

    func showPendingCoHostInvitation() {
        guard coHostState.applicant != nil else {
            incomingPresentationID = nil
            coHostIncomingInviteView.dismiss()
            return
        }
        guard coGuestState.connected.isEmpty else { return }
        guard coHostStore != nil, window != nil, !isHidden, UIApplication.shared.applicationState == .active,
            let deadline = coHostState.applicantDeadline, deadline > Date(), !coHostIncomingInviteView.isPresented,
            incomingPresentationID == nil
        else { return }
        coHostNextPanel = nil
        let otherPanels = subviews.compactMap { $0 as? BottomSheetView }.filter {
            $0 !== coHostIncomingInviteView && !$0.isHidden
        }
        guard !otherPanels.isEmpty else {
            coHostIncomingInviteView.show()
            return
        }
        let presentationID = UUID()
        incomingPresentationID = presentationID
        var remaining = otherPanels.count
        for panel in otherPanels {
            panel.dismissWithCompletion { [weak self] completed in
                guard let self, self.incomingPresentationID == presentationID else { return }
                guard completed else {
                    self.incomingPresentationID = nil
                    DispatchQueue.main.async { [weak self] in self?.showPendingCoHostInvitation() }
                    return
                }
                remaining -= 1
                guard remaining == 0 else { return }
                self.incomingPresentationID = nil
                self.showPendingCoHostInvitation()
            }
        }
    }

    private func showCoHost() {
        guard coHostStore != nil, coGuestState.connected.isEmpty || coHostState.isConnected else { return }
        if coHostState.applicant != nil {
            showPendingCoHostInvitation()
            return
        }
        if coHostState.isConnected {
            coHostActionsView.show()
        } else {
            coHostCandidateListView.show(isAdding: false)
            coHostStore?.refresh()
        }
    }

    private func bindCoHostActions() {
        coHostIncomingInviteView.onAccept = { [weak self] in self?.coHostStore?.acceptInvitation() }
        coHostIncomingInviteView.onReject = { [weak self] in self?.coHostStore?.rejectInvitation() }
        coHostCandidateListView.onInvite = { [weak self] in self?.coHostStore?.invite(liveID: $0) }
        coHostCandidateListView.onCancel = { [weak self] in self?.coHostStore?.cancelInvitation(liveID: $0) }
        coHostCandidateListView.onRefresh = { [weak self] in self?.coHostStore?.refresh() }
        coHostCandidateListView.onLoadMore = { [weak self] in self?.coHostStore?.loadMore() }
        coHostCandidateListView.onBack = { [weak self] in
            guard let self else { return }
            self.coHostNextPanel = { [weak self] in self?.showCoHost() }
            self.coHostCandidateListView.dismiss()
        }
        coHostActionsView.onInviteMore = { [weak self] in
            guard let self else { return }
            self.coHostNextPanel = { [weak self] in
                self?.coHostCandidateListView.show(isAdding: true)
                self?.coHostStore?.refresh()
            }
            self.coHostActionsView.dismiss()
        }
        coHostActionsView.onEnd = { [weak self] in self?.coHostStore?.exitConnection() }
        coHostCandidateListView.onDidDismiss = { [weak self] in self?.showNextCoHostPanel() }
        coHostActionsView.onDidDismiss = { [weak self] in self?.showNextCoHostPanel() }
    }

    private func showNextCoHostPanel() {
        let next = coHostNextPanel
        coHostNextPanel = nil
        guard window != nil, !isHidden else { return }
        next?()
    }

    private func updateCoHostDuration() {
        guard coHostState.isConnected, let start = coHostState.connectionStartedAt else {
            coHostDurationScrim.isHidden = true
            return
        }
        let seconds = max(0, Int(Date().timeIntervalSince(start)))
        let duration = String(format: "%02d:%02d", seconds / 60, seconds % 60)
        coHostDurationLabel.text = LiveKitResources.localizedFormat("tuilivekit.pusher.cohost.duration", duration)
        updateCoHostDurationLayout()
    }

    private func updateCoHostDurationLayout() {
        guard coHostState.isConnected, coHostState.connectionStartedAt != nil,
            let stageTop = (coGuestGridRegions?() ?? []).filter({ !$0.isEmpty && $0.intersects(bounds) }).map(\.minY)
                .min(), stageTop >= 22
        else {
            coHostDurationScrim.isHidden = true
            return
        }
        // Keep the timer immediately above the SDK seats, including multi-host layouts.
        coHostDurationScrim.frame = CGRect(x: 0, y: stageTop - 22, width: bounds.width, height: 22)
        coHostDurationScrim.isHidden = false
    }
}

// MARK: - UI Assembly

private extension PusherLivingView {
    private func configureUI() {
        backgroundColor = .clear

        [
            topScrim, bottomScrim, headerView, messageListView, bottomToolbar, likeAnimationView, settingsView,
            commentComposer, musicView, pauseOverlay, audienceListView, audienceManageView, endConfirmationView,
            coGuestSettingsView, liveStatusView, coGuestAudienceManageView,
        ].forEach { addSubview($0) }

        let stageTap = UITapGestureRecognizer(target: self, action: #selector(handleStageTap(_:)))
        stageTap.cancelsTouchesInView = false
        stageTap.delegate = self
        addGestureRecognizer(stageTap)

        coHostDurationLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        coHostDurationLabel.textColor = UIColor(red: 246 / 255, green: 250 / 255, blue: 1, alpha: 1)
        coHostDurationLabel.textAlignment = .center
        coHostDurationScrim.isHidden = true
        insertSubview(coHostDurationScrim, aboveSubview: topScrim)
        coHostDurationScrim.addSubview(coHostDurationLabel)
        addSubview(coHostCandidateListView)
        addSubview(coHostActionsView)
        addSubview(coHostIncomingInviteView)
        bindCoHostActions()
        bindActions()
        configureLayout()
    }

    private func bindActions() {
        headerView.onClose = { [weak self] in
            guard let self else { return }
            self.endConfirmationView.show(viewerCount: self.viewerCount)
        }
        headerView.onAudience = { [weak self] in self?.audienceListView.show() }
        headerView.onStatus = { [weak self] in self?.liveStatusView.show() }
        liveStatusView.onSetCaptureVolume = { [weak self] in self?.settingsActionHandler?.setCaptureVolume($0) }
        audienceListView.onRefresh = { [weak self] in self?.audienceStore.refresh() }
        audienceListView.onSelectAudience = { [weak self] user in
            guard let self else { return }
            self.audienceManageView.show(user: user, state: self.audienceState)
            self.audienceStore.refreshFollowStatus(userID: user.userID)
        }
        audienceManageView.onToggleFollow = { [weak self] in self?.audienceStore.toggleFollow(userID: $0) }
        audienceManageView.onToggleMessagePermission = { [weak self] in
            self?.audienceStore.toggleMessagePermission(userID: $0)
        }
        audienceManageView.onRemoveFromRoom = { [weak self] in self?.audienceStore.removeFromRoom(userID: $0) }
        endConfirmationView.onConfirmEnd = { [weak self] in self?.onEnd?() }
        bottomToolbar.onMore = { [weak self] in self?.settingsView.show() }
        bottomToolbar.onCoHost = { [weak self] in
            guard let self else { return }
            if !self.coGuestState.connected.isEmpty && !self.coHostState.isConnected {
                LiveToast.show(LiveKitResources.localizedString("tuilivekit.pusher.coguest.end_before_cohost"))
                return
            }
            self.showCoHost()
        }
        bottomToolbar.onCoGuest = { [weak self] in
            guard let self else { return }
            if self.coHostState.isConnected {
                LiveToast.show(LiveKitResources.localizedString("tuilivekit.pusher.cohost.end_before_coguest"))
                return
            }
            self.coGuestSettingsView.show()
            self.coGuestActionHandler?.markApplicantsSeen()
        }
        settingsView.onToggleMute = { [weak self] in self?.onToggleMute?() }
        settingsView.onPause = { [weak self] in self?.onPause?() }
        bottomToolbar.onFlipCamera = { [weak self] in self?.onFlipCamera?() }
        settingsView.onShowBeauty = { [weak self] in self?.onShowBeauty?() }
        settingsView.onShowComment = { [weak self] in self?.commentComposer.show() }
        messageListView.onSendError = { [weak self] message in
            guard let self, self.window != nil, !self.isHidden else { return }
            self.commentToast = LiveToast.show(message)
        }
        bottomToolbar.onShowBackgroundMusic = { [weak self] in self?.musicView.show() }
        pauseOverlay.onResume = { [weak self] in self?.onResume?() }
    }

    private func configureLayout() {
        topScrim.snp.makeConstraints { make in
            make.leading.trailing.top.equalToSuperview()
            make.height.equalTo(170)
        }
        bottomScrim.snp.makeConstraints { make in
            make.leading.trailing.bottom.equalToSuperview()
            make.height.equalTo(186)
        }
        likeAnimationView.snp.makeConstraints { make in make.edges.equalToSuperview() }
        headerView.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(12)
            make.top.equalTo(safeAreaLayoutGuide.snp.top).offset(-1)
            make.height.equalTo(67)
        }
        bottomToolbar.snp.makeConstraints { make in
            make.leading.trailing.bottom.equalToSuperview()
            make.top.equalTo(safeAreaLayoutGuide.snp.bottom).offset(-68)
        }
        coHostDurationLabel.snp.makeConstraints { make in make.edges.equalToSuperview() }
        [coHostCandidateListView, coHostActionsView, coHostIncomingInviteView].forEach {
            $0.snp.makeConstraints { make in make.edges.equalToSuperview() }
        }
        messageListView.bind(composer: commentComposer, scene: .pusher)
        messageListView.snp.makeConstraints { $0.leading.equalToSuperview().offset(12) }
        messageListView.pin(
            above: bottomToolbar, composer: commentComposer, noticesBelow: settingsView,
            seatRegions: { [weak self] in self?.coGuestGridRegions?() ?? [] },
            smallWindows: { [weak self] in self?.coGuestSmallWindowRegions?() ?? [] })
        [
            settingsView, commentComposer, musicView, pauseOverlay, audienceListView, audienceManageView,
            endConfirmationView, coGuestSettingsView, liveStatusView, coGuestAudienceManageView,
        ].forEach { $0.snp.makeConstraints { make in make.edges.equalToSuperview() } }
    }
}

// MARK: - Audience Binding And Rendering

private extension PusherLivingView {
    private func bindAudienceStore() {
        audienceStore.onStateChanged = { [weak self] state in
            self?.audienceState = state
            self?.renderAudience()
        }
        audienceStore.onActionCompleted = { [weak self] userID, action, succeeded in
            guard let self else { return }
            self.audienceManageView.completeAction(userID: userID, action: action, succeeded: succeeded)
            guard succeeded else { return }
            let toastKey: String
            switch action {
            case .mute: toastKey = "tuilivekit.pusher.audience.muted_toast"
            case .unmute: toastKey = "tuilivekit.pusher.audience.unmuted_toast"
            case .remove: toastKey = "tuilivekit.pusher.audience.removed_toast"
            case .follow, .unfollow: return
            }
            let name =
                self.audienceState.users.first(where: { $0.userID == userID }).map {
                    $0.userName.isEmpty ? $0.userID : $0.userName
                } ?? userID
            LiveToast.show(LiveKitResources.localizedFormat(toastKey, name))
        }
    }

    private func renderAudience() {
        let state = audienceState
        guard renderedAudienceState != state else { return }
        renderedAudienceState = state
        viewerCount = state.count
        audienceListView.bind(state.users)
        audienceManageView.bind(state)
        headerView.bindAudience(state.users, count: state.count)
        liveStatusView.updateOnlineCount(state.count)
    }
}

// MARK: - Like Interaction

private extension PusherLivingView {
    private func updateLikeCount(_ count: UInt) {
        let value = Int(min(count, UInt(Int.max)))
        guard likeCount != value else { return }
        likeCount = value
        renderLikes()
    }

    private func renderLikes() {
        let count = likeCount
        headerView.bindLikeCount(count)
        liveStatusView.updateLikeCount(count)
    }

}

// MARK: - Stage Gestures

extension PusherLivingView: UIGestureRecognizerDelegate {
    @objc private func handleStageTap(_ recognizer: UITapGestureRecognizer) {
        guard canHandleStageLike else {
            lastStageTapTime = 0
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        let stagePoint = recognizer.location(in: self)
        if onCoGuestStageTap?(stagePoint) == true {
            lastStageTapTime = 0
            return
        }
        let isContinuousTap = now - lastStageTapTime <= 0.42
        lastStageTapTime = now
        guard isContinuousTap else { return }

        let point = recognizer.location(in: likeAnimationView)
        likeAnimationView.showStageLike(at: point)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        var view = touch.view
        while let current = view, current !== self {
            if current is UIControl || current is BottomSheetView { return false }
            view = current.superview
        }
        return true
    }

    private var canHandleStageLike: Bool {
        !isPaused && settingsView.isHidden && commentComposer.isHidden && musicView.isHidden
            && audienceListView.isHidden && audienceManageView.isHidden && endConfirmationView.isHidden
            && coGuestSettingsView.isHidden && liveStatusView.isHidden && coGuestAudienceManageView.isHidden
    }

}
