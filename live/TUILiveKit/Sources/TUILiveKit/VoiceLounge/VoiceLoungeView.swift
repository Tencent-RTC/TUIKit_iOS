import AtomicXCore
import AVFoundation
import Combine
import TXLiteAVSDK_Professional
import UIKit

public final class VoiceLoungeView: UIView {
    public enum Mode {
        case create(liveID: String)
        case join(liveID: String)
    }

    public var onClose: (() -> Void)?
    public var onSwitchLive: ((LiveInfo) -> Void)? {
        didSet {
            guard !isCreating else { return }
            audienceEndView.onSwipeUp = onSwitchLive == nil ? nil : { [weak self] in self?.switchToNextLive() }
        }
    }

    public var prepareAccessoryView: UIView? {
        get { isCreating ? prepareView.accessoryView : nil }
        set {
            guard isCreating, stage == .prepare, !didReleaseSession else { return }
            prepareView.accessoryView = newValue
        }
    }

    public var prepareTitle: String {
        get { isCreating ? prepareView.title : "" }
        set {
            guard isCreating, stage == .prepare, !didReleaseSession else { return }
            prepareView.title = newValue
        }
    }

    private let liveID: String
    private let role: VoiceLoungeRole
    private var isCreating: Bool { role == .host }

    private let livingView: VoiceLoungeLivingView
    private let roomSettings: VoiceLoungeSettings
    private let livingActions = VoiceLoungeLivingActions()
    private let giftRankStore = VoiceLoungeGiftRankStore()
    private let coGuest: VoiceLoungeCoGuestStore
    private let seatUIStore: VoiceLoungeSeatStore
    private var seatStore: LiveSeatStore?
    private let liveClock = VoiceLoungeLiveClock()
    private var sessionCancellables = Set<AnyCancellable>()
    private var accountCancellables = Set<AnyCancellable>()
    private var lifecycleCancellables = Set<AnyCancellable>()
    private let screenAwakeOwner = UUID()
    private var pushSessionID: UUID?
    private var isPusherAttached = false
    private var hasRequestedPreviewMicrophone = false
    private var didCloseOccupiedMicrophone = false
    private var isReopeningMicrophone = false
    private var didReleaseSession = false
    private var hasConnected = false
    private var lounge: VoiceLounge?
    private static weak var currentAudience: VoiceLoungeView?

    private enum Stage { case prepare, living, summary }
    private var stage: Stage = .prepare { didSet { updateScreenAwake() } }
    private lazy var prepareView = VoiceLoungePrepareView()
    private lazy var endPanel = VoiceLoungeEndPanel()
    private lazy var summaryView = VoiceLoungeSummaryView()
    private lazy var alertView = VoiceLoungeAlertView()
    private lazy var audienceEndView = VoiceLoungeAudienceEndView()
    private var isFetchingNextLive = false
    private var latestLoungeInfo = LoungeInfo()
    private var loungeConfig: LoungeInfo?
    private var hasConfiguredSeatMode = false
    private var isEndingLive = false
    private var isMuted = false

    private var isLiving = false { didSet { updateScreenAwake() } }
    private var hasJoinedLive = false
    private var sessionToken = 0

    public init(mode: Mode) {
        let id: String
        let role: VoiceLoungeRole
        switch mode {
        case .create(let liveID):
            id = liveID
            role = .host
        case .join(let liveID):
            id = liveID
            role = .audience
        }
        liveID = id
        self.role = role
        roomSettings = VoiceLoungeSettings(role: role)
        if role == .host { lounge = VoiceLounge() } else if !id.isEmpty { Self.currentAudience?.release() }
        let coGuest = VoiceLoungeCoGuestStore(liveID: id, role: role)
        self.coGuest = coGuest
        let seatUIStore = VoiceLoungeSeatStore(liveID: id, role: role, coGuest: coGuest, settings: roomSettings)
        self.seatUIStore = seatUIStore
        self.livingView = VoiceLoungeLivingView(
            liveID: id, seatStore: seatUIStore, giftRankStore: giftRankStore, clock: liveClock,
            livingActions: livingActions)
        super.init(frame: .zero)
        setupViews()
        setupConstraints()
        setupStyles()
        setupBindings()
        configureMode()
        if isCreating { subscribeAccountEvents() }
        subscribeAppLifecycle()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        if isCreating, window == nil { releasePushSession() }
        updateScreenAwake()
        if window != nil { openPreviewMicrophone() }
    }

    /// Releases an audience view before its host removes it. Does not close the host page.
    public func release() {
        guard !isCreating, !didReleaseSession else { return }
        didReleaseSession = true
        isLiving = false
        sessionToken += 1
        liveClock.stop()
        lifecycleCancellables.removeAll()
        releasePlaySession()
    }

    private var stackedViews: [UIView] {
        isCreating
            ? [prepareView, livingView, summaryView, endPanel, alertView] : [livingView, audienceEndView, alertView]
    }

    private func setupViews() {
        stackedViews.forEach { child in
            child.translatesAutoresizingMaskIntoConstraints = false
            addSubview(child)
        }
    }

    private func setupConstraints() {
        stackedViews.forEach { child in
            NSLayoutConstraint.activate([
                child.leadingAnchor.constraint(equalTo: leadingAnchor),
                child.trailingAnchor.constraint(equalTo: trailingAnchor),
                child.topAnchor.constraint(equalTo: topAnchor), child.bottomAnchor.constraint(equalTo: bottomAnchor),
            ])
        }
    }

    private func setupStyles() {
        backgroundColor = .black
        livingView.isHidden = true
        summaryView.isHidden = true
    }

    private func setupBindings() {
        coGuest.onMicrophoneDenied = { [weak self] in
            guard let self else { return }
            self.showMicrophonePermissionAlert()
        }
        livingActions.confirm = { [weak self] title, message, confirmTitle, action in
            guard let self else { return {} }
            return self.alertView.show(
                title: title, message: message, confirmTitle: confirmTitle, skin: self.roomSettings.skin,
                onConfirm: action)
        }
        livingActions.confirmDestructive = { [weak self] title, message, confirmTitle, action in
            guard let self else { return {} }
            return self.alertView.show(
                title: title, message: message, confirmTitle: confirmTitle, skin: self.roomSettings.skin,
                destructive: true, onConfirm: action)
        }
        if isCreating { bindCreateSession() } else { bindJoinSession() }
    }

    private func configureMode() {
        guard !liveID.isEmpty else {
            exitForEmptyLiveID()
            return
        }
        if isCreating {
            loadHostUserInfo()
            VoiceLoungeMicrophonePermission.request(
                onGranted: {}, onDenied: { [weak self] in self?.showMicrophonePermissionAlert() })
        } else {
            joinLiving()
        }
    }

    deinit {
        MainActor.assumeIsolated {
            if role == .audience {
                release()
            } else if isPusherAttached {
                livingView.stopVoiceChanger()
                lounge?.leave()
            }
        }
        Task { @MainActor [screenAwakeOwner] in LiveScreenAwake.setEnabled(screenAwakeOwner, false) }
    }
}

extension VoiceLoungeView: BottomSheetThemeProviding {
    var bottomSheetGlowPalette: BottomSheetGlowPalette {
        let skin = roomSettings.skin
        return BottomSheetGlowPalette(deep: skin.deep, mid: skin.mid, light: skin.light)
    }

    var bottomSheetThemeChanges: AnyPublisher<Void, Never> { roomSettings.changes }
}

private extension VoiceLoungeView {
    var selfUserID: String { LoginStore.shared.state.value.loginUserInfo?.userID ?? "" }

    func updateScreenAwake() {
        let inRoom = isCreating ? stage == .living : isLiving
        let awake =
            window != nil && !didReleaseSession && inRoom && UIApplication.shared.applicationState != .background
        LiveScreenAwake.setEnabled(screenAwakeOwner, awake)
    }

    func subscribeAppLifecycle() {
        NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification).sink { [weak self] _ in
            self?.updateScreenAwake()
        }.store(in: &lifecycleCancellables)
        NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification).sink { [weak self] _ in
            self?.updateScreenAwake()
        }.store(in: &lifecycleCancellables)
    }

    func showMicrophonePermissionAlert() {
        alertView.show(
            title: .micPermissionTitle, message: .micPermissionMessage, confirmTitle: .micPermissionSettings,
            skin: roomSettings.skin
        ) { VoiceLoungeMicrophonePermission.openSystemSettings() }
    }

    func exitForEmptyLiveID() {
        LiveKitLog.error("[VoiceLounge] liveID is empty, role=\(isCreating ? "host" : "audience")")
        DispatchQueue.main.async { [weak self] in
            LiveToast.show(.emptyLiveId)
            self?.onClose?()
        }
    }

    func syncHostInfo() {
        if !isCreating { roomSettings.updateHost(latestLoungeInfo.ownerInfo) }
        giftRankStore.updateHostUserID(roomSettings.hostUserID)
    }

    func activateInteractions(hostUserID: String) {
        guard let lounge else { return }
        giftRankStore.activate(liveID: liveID, role: role, hostUserID: hostUserID, lounge: lounge)
        livingView.activateInteractions(hostUserID: hostUserID, lounge: lounge)
    }

    func deactivateInteractions() {
        giftRankStore.deactivate()
        livingView.deactivateInteractions()
    }
}

private extension VoiceLoungeView {
    func bindCreateSession() {
        prepareView.onExit = { [weak self] in self?.closeHost() }
        prepareView.onStart = { [weak self] input in
            VoiceLoungeMicrophonePermission.request(
                onGranted: { self?.enterLiving(with: input) }, onDenied: { self?.showMicrophonePermissionAlert() })
        }
        prepareView.onCaptureVolumeChange = { [weak self] volume in self?.livingView.setCaptureVolume(volume) }
        prepareView.onSkinChanged = { [weak self] skin in self?.roomSettings.config.skin = skin }
        livingView.onClose = { [weak self] in
            guard let self else { return }
            let online = LiveAudienceStore.create(liveID: self.liveID).state.value.audienceCount
            self.endPanel.show(viewerCount: Int(min(online, UInt(Int.max))))
        }
        endPanel.onConfirmEnd = { [weak self] in self?.confirmEndLive() }
        summaryView.onExit = { [weak self] in self?.closeHost() }
        bindLivingActions()
        giftRankStore.onPublish = { [weak self] in self?.syncRoomMetaToAudience() }
    }

    func loadHostUserInfo() {
        if stage == .prepare {
            let name = roomSettings.hostName
            prepareView.updateHost(avatarURL: roomSettings.hostAvatarURL, name: name.isEmpty ? selfUserID : name)
        }
        roomSettings.notifyLocalProfileChanged()
        syncHostInfo()
    }

    func syncHostMicOff() { seatUIStore.isHostMicOff = isMuted }

    func openPreviewMicrophone() {
        guard isCreating, stage == .prepare, !didReleaseSession, !hasRequestedPreviewMicrophone else { return }
        hasRequestedPreviewMicrophone = true
        VoiceLoungeMicrophonePermission.request(
            onGranted: { [weak self] in self?.openGrantedPreviewMicrophone() }, onDenied: {})
    }

    func openGrantedPreviewMicrophone() {
        guard stage == .prepare, !didReleaseSession, window != nil else { return }
        if DeviceStore.shared.state.value.microphoneStatus == .on {
            applyPreviewAudioEffects()
            return
        }
        DeviceStore.shared.openLocalMicrophone { [weak self] result in
            Task { @MainActor in
                guard case .success = result else { return }
                guard let self, !self.didReleaseSession else {
                    DeviceStore.shared.closeLocalMicrophone()
                    return
                }
                if self.stage == .prepare { self.applyPreviewAudioEffects() }
            }
        }
    }

    func applyPreviewAudioEffects() {
        livingView.setCaptureVolume(prepareView.captureVolume)
        livingView.reapplySavedAudioEffects()
    }

    func enterLiving(with input: VoiceLoungeConfig) {
        guard stage == .prepare, !didReleaseSession, window != nil else { return }
        loadHostUserInfo()
        var input = input
        if input.roomName.isEmpty { input.roomName = prepareView.title }
        stage = .living
        liveClock.start()
        isEndingLive = false
        roomSettings.config = input
        prepareView.deactivate()
        livingView.setCaptureVolume(prepareView.captureVolume)
        loadHostUserInfo()
        syncHostMicOff()

        livingView.isHidden = false
        summaryView.isHidden = true
        prepareView.isHidden = true

        startPush(with: roomSettings.displayRoomName)
    }

    func confirmEndLive() {
        guard stage == .living, !didReleaseSession, !isEndingLive, isPusherAttached, let lounge else { return }
        isEndingLive = true
        lounge.end(liveID: liveID)
    }

    func enterSummary(_ summary: LoungeEvent.LoungeSummary? = nil) {
        guard stage == .living, !didReleaseSession else { return }
        stage = .summary
        coGuest.deactivate(roomEnded: true)
        pushSessionID = nil
        sessionCancellables.removeAll()
        summaryView.bind(VoiceLoungeSummaryData(startTime: liveClock.startDate, endSummary: summary))
        liveClock.stop()
        livingView.stopVoiceChanger()
        BottomSheetView.dismissAll()
        alertView.dismiss()
        endEditing(true)

        summaryView.isHidden = false
        livingView.isHidden = true
    }

    func closeHost() {
        guard !didReleaseSession else { return }
        releasePushSession()
        onClose?()
    }

    func startPush(with liveName: String) {
        guard let lounge else { return }
        pushSessionID = UUID()
        didCloseOccupiedMicrophone = false
        isReopeningMicrophone = false
        hasConnected = false
        subscribeLounge()
        isPusherAttached = true
        var config = LoungeInfo()
        config.liveID = liveID
        config.liveName = liveName
        config.coverURL = roomSettings.config.coverURL
        config.notice = roomSettings.config.topic
        config.metaData = roomSettings.config.metaData
        config.metaData[VoiceLoungeConfig.hostNameMetaKey] =
            roomSettings.hostName.isEmpty ? selfUserID : roomSettings.hostName
        loungeConfig = config
        lounge.create(config: config)
        seatStore = LiveSeatStore.create(liveID: liveID)
        seatUIStore.activate()
        seatUIStore.activateAudienceList()
        openHostMicrophone()
    }

    func openHostMicrophone() {
        guard let sessionID = pushSessionID else { return }
        let open: () -> Void = { [weak self] in
            guard let self, self.stage == .living, !self.didReleaseSession, self.pushSessionID == sessionID,
                self.window != nil, !self.didCloseOccupiedMicrophone || self.isReopeningMicrophone
            else { return }
            let isManualRetry = self.isReopeningMicrophone
            if !isManualRetry, DeviceStore.shared.state.value.microphoneStatus == .on {
                if !self.isMuted { self.seatStore?.unmuteMicrophone(completion: nil) }
                self.livingView.reapplySavedAudioEffects()
                return
            }
            DeviceStore.shared.openLocalMicrophone { [weak self] result in
                Task { @MainActor in
                    guard let self, !self.didReleaseSession, self.pushSessionID == sessionID, self.stage == .living,
                        !self.didCloseOccupiedMicrophone || (isManualRetry && self.isReopeningMicrophone)
                    else { return }
                    self.isReopeningMicrophone = false
                    guard case .success = result else {
                        if DeviceStore.shared.state.value.microphoneLastError == .occupiedError {
                            self.closeOccupiedMicrophone()
                        }
                        return
                    }
                    if isManualRetry {
                        self.didCloseOccupiedMicrophone = false
                        self.isMuted = false
                        self.seatStore?.unmuteMicrophone(completion: nil)
                        self.syncHostMicOff()
                    }
                    self.livingView.reapplySavedAudioEffects()
                    if self.isMuted { self.seatStore?.muteMicrophone() }
                }
            }
        }
        VoiceLoungeMicrophonePermission.request(
            onGranted: open,
            onDenied: { [weak self] in
                guard let self, self.stage == .living, !self.didReleaseSession, self.pushSessionID == sessionID,
                    self.window != nil
                else { return }
                self.isReopeningMicrophone = false
                self.showMicrophonePermissionAlert()
            })
    }

    func syncRoomMetaToAudience() {
        guard stage == .living, !didReleaseSession, var config = loungeConfig else { return }
        config.metaData.merge(roomSettings.config.metaData) { _, current in current }
        config.metaData.merge(giftRankStore.publishedMetaData()) { _, rank in rank }
        loungeConfig = config
        lounge?.setMetaData(config.metaData)
    }

    func subscribeLounge() {
        sessionCancellables.removeAll()
        guard let sessionID = pushSessionID, let lounge else { return }

        lounge.state.subscribe().receive(on: DispatchQueue.main).sink { [weak self] state in
            guard let self, !self.didReleaseSession, self.pushSessionID == sessionID, self.stage == .living,
                state.currentLounge.liveID == self.liveID
            else { return }
            self.applyLoungeState(state)
        }.store(in: &sessionCancellables)

        lounge.loungeEvent.receive(on: DispatchQueue.main).sink { [weak self] event in
            guard let self, !self.didReleaseSession, self.pushSessionID == sessionID, self.window != nil else { return }
            self.handleLoungeEvent(event)
        }.store(in: &sessionCancellables)

        DeviceStore.shared.state.subscribe().map(\.microphoneLastError).removeDuplicates().dropFirst().receive(
            on: DispatchQueue.main
        ).sink { [weak self] error in
            guard let self, self.pushSessionID == sessionID, error == .occupiedError else { return }
            self.closeOccupiedMicrophone()
        }.store(in: &sessionCancellables)
    }

    func closeOccupiedMicrophone() {
        guard isCreating, stage == .living, !didReleaseSession, !didCloseOccupiedMicrophone || isReopeningMicrophone
        else { return }
        didCloseOccupiedMicrophone = true
        isReopeningMicrophone = false
        isMuted = true
        DeviceStore.shared.closeLocalMicrophone()
        seatStore?.muteMicrophone()
        syncHostMicOff()
    }

    func applyLoungeState(_ state: LoungeState) {
        if state.connectState == .CONNECTED, !isEndingLive, !hasConfiguredSeatMode, let seatStore {
            hasConnected = true
            hasConfiguredSeatMode = true
            applyHifiAudioConfig()
            livingView.reapplySavedAudioEffects()
            coGuest.activate()
            seatUIStore.enableStaleCleanup()
            activateInteractions(hostUserID: selfUserID)
            let sessionID = pushSessionID
            seatStore.setSeatMode(mode: .apply) { [weak self] result in
                Task { @MainActor in
                    guard let self, !self.didReleaseSession, self.pushSessionID == sessionID, self.stage == .living
                    else { return }
                    if case .failure(let error) = result { LiveToast.show(LiveKitErrorText.message(error)) }
                }
            }
        }
    }

    func handleLoungeEvent(_ event: LoungeEvent) {
        switch event {
        case let .loungeError(code, message):
            guard code != .OK else { return }
            LiveKitLog.error("[VoiceLounge] lounge failed liveID=\(liveID) code=\(code.rawValue) message=\(message)")
            if isEndingLive, code == .ERROR_END_FAILED || code == .ERROR_INVALID_STATE {
                isEndingLive = false
                if let state = lounge?.state.value, state.connectState == .CONNECTED {
                    if hasConfiguredSeatMode { coGuest.refreshHostSession() } else { applyLoungeState(state) }
                }
            }
            if code == .ERROR_CREATE_FAILED, !hasConnected, !isEndingLive { returnToPrepareAfterStartFailure() }
            let key: String
            switch code {
            case .ERROR_CREATE_FAILED, .ERROR_UPDATE_FAILED:
                // The SDK exposes only a category code; the upstream code is embedded in the SSO message.
                let isContentRejected =
                    message.range(of: #"^\s*error_code:\s*100026(?:\s*[,|]|\s*$)"#, options: .regularExpression) != nil
                if isContentRejected {
                    key = "content_rejected"
                } else {
                    key = code == .ERROR_CREATE_FAILED ? "start_failed" : "update_failed"
                }
            default: key = "operation_failed"
            }
            LiveToast.show(LiveKitResources.localizedString("tuilivekit.pusher.error.\(key)"))
        case let .onloungeEnded(_, summary): enterSummary(summary)
        case .onkickedOut: enterSummary()
        @unknown default: break
        }
    }

    func releasePushSession() {
        guard !didReleaseSession else { return }
        didReleaseSession = true
        updateScreenAwake()
        let hadSession = pushSessionID != nil
        pushSessionID = nil
        sessionCancellables.removeAll()
        accountCancellables.removeAll()
        prepareView.deactivate()
        liveClock.stop()
        coGuest.deactivate()
        deactivateInteractions()
        resetAudioEffects()
        hasConfiguredSeatMode = false
        loungeConfig = nil
        seatStore = nil
        seatUIStore.deactivate()
        livingView.removeFromSuperview()
        if hasRequestedPreviewMicrophone || isPusherAttached { DeviceStore.shared.closeLocalMicrophone() }
        guard isPusherAttached else { return }
        isPusherAttached = false
        if hadSession, stage == .living, !isEndingLive { lounge?.end(liveID: liveID) }
    }

    func resetAudioEffects() {
        AudioEffectStore.shared.reset()
        livingView.setCaptureVolume(Self.defaultCaptureVolume)
    }

    func returnToPrepareAfterStartFailure() {
        pushSessionID = nil
        sessionCancellables.removeAll()
        coGuest.deactivate()
        deactivateInteractions()
        seatUIStore.deactivate()
        seatStore = nil
        loungeConfig = nil
        hasConfiguredSeatMode = false
        liveClock.stop()
        stage = .prepare
        livingView.isHidden = true
        summaryView.isHidden = true
        prepareView.isHidden = false
    }

    func subscribeAccountEvents() {
        LoginStore.shared.state.subscribe().map {
            [$0.loginUserInfo?.userID, $0.loginUserInfo?.nickname, $0.loginUserInfo?.avatarURL]
        }.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] _ in
            guard let self, !self.didReleaseSession, self.stage != .summary else { return }
            self.loadHostUserInfo()
        }.store(in: &accountCancellables)

        LoginStore.shared.loginEventPublisher.receive(on: DispatchQueue.main).sink { [weak self] event in
            guard let self, !self.didReleaseSession, self.window != nil, case .kickedOffline = event else { return }
            if self.stage == .living {
                self.confirmEndLive()
            } else if self.stage == .prepare {
                DispatchQueue.main.async { [weak self] in self?.closeHost() }
            }
        }.store(in: &accountCancellables)
    }

    func bindLivingActions() {
        livingActions.isMuted = { [weak self] in self?.isMuted ?? false }
        livingActions.toggleMute = { [weak self] in self?.handleLivingToggleMute() }
        livingActions.changeLayout = { [weak self] layout in
            guard let self else { return }
            if layout == .duo {
                BottomSheetView.dismissAll()
                self.confirmSwitchToDuo(layout)
            } else {
                self.applyLivingLayout(layout)
            }
        }
        livingActions.changeTopic = { [weak self] topic in self?.commitTopic(topic) }
    }

    func handleLivingToggleMute() {
        guard stage == .living, !didReleaseSession, !isEndingLive, !isReopeningMicrophone else { return }
        if didCloseOccupiedMicrophone {
            isReopeningMicrophone = true
            openHostMicrophone()
            return
        }
        isMuted.toggle()
        if let seatStore {
            if isMuted { seatStore.muteMicrophone() } else { seatStore.unmuteMicrophone(completion: nil) }
        }
        syncHostMicOff()
    }

    func applyLivingLayout(_ layout: VoiceLoungeSeatLayout) {
        kickGuestsOutsideLayout(layout)
        roomSettings.config.seatLayout = layout
        syncRoomMetaToAudience()
    }

    func kickGuestsOutsideLayout(_ layout: VoiceLoungeSeatLayout) {
        guard let seatStore else { return }
        let capacity = VoiceLoungeSeatTemplate.seats(for: layout, hostName: "", hostAvatarURL: "").count
        let userIDs = seatStore.state.value.seatList.filter { $0.index >= capacity }.map(\.userInfo.userID).filter {
            !$0.isEmpty && $0 != selfUserID
        }
        for userID in userIDs { seatStore.kickUserOutOfSeat(userID: userID, completion: nil) }
    }

    func confirmSwitchToDuo(_ layout: VoiceLoungeSeatLayout) {
        alertView.show(
            title: .duoConfirmTitle, message: .duoConfirmMessage, confirmTitle: .duoConfirmOk, skin: roomSettings.skin
        ) { [weak self] in self?.kickAllGuestsThenApply(layout) }
    }

    func kickAllGuestsThenApply(_ layout: VoiceLoungeSeatLayout) {
        let coGuestState = CoGuestStore.create(liveID: liveID).state.value
        for invitee in coGuestState.invitees where !invitee.userID.isEmpty {
            coGuest.cancelInvitation(userID: invitee.userID)
        }
        for applicant in coGuestState.applicants where !applicant.userID.isEmpty {
            coGuest.rejectApplication(userID: applicant.userID)
        }
        if let seatStore {
            let guestIDs = seatStore.state.value.seatList.map(\.userInfo.userID).filter {
                !$0.isEmpty && $0 != selfUserID
            }
            for userID in guestIDs { seatStore.kickUserOutOfSeat(userID: userID, completion: nil) }
        }
        applyLivingLayout(layout)
    }

    func commitTopic(_ topic: String) {
        let trimmed = topic.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != roomSettings.topic else { return }
        roomSettings.config.topic = trimmed
        syncRoomMetaToAudience()
        if stage == .living, !didReleaseSession, var config = loungeConfig {
            config.notice = trimmed
            loungeConfig = config
            lounge?.updateLoungeInfo(config: config, modifyFlag: .notice)
        }
        let text: String = trimmed.isEmpty ? .topicCleared : .topicChanged(trimmed)
        BarrageStore.create(liveID: liveID).sendTextMessage(text: text, extensionInfo: nil) { [liveID] result in
            guard case .failure(let error) = result else { return }
            LiveKitLog.error(
                "[VoiceLounge] send topic barrage failed liveID=\(liveID) code=\(error.code) message=\(error.message)")
        }
    }
}

private extension VoiceLoungeView {
    func bindJoinSession() {
        livingView.onClose = { [weak self] in self?.leaveRoom() }
        audienceEndView.onBack = { [weak self] in self?.onClose?() }
        coGuest.onMicOpenRequested = { [weak self] in
            guard let self, self.coGuest.isOnSeat else { return }
            let selfID = self.selfUserID
            let seatList = self.seatStore?.state.value.seatList ?? []
            let info = seatList.first { $0.userInfo.userID == selfID }?.userInfo
            guard info?.allowOpenMicrophone != false else { return }
            let isDeviceOn = DeviceStore.shared.state.value.microphoneStatus == .on
            guard info?.microphoneStatus != .on || !isDeviceOn else { return }
            LiveKitLog.info("[VoiceLounge] mic open requested, unmute self microphone")
            self.seatUIStore.unmuteSelfMicrophone()
        }
    }

    func joinLiving() {
        isLiving = true
        liveClock.start()

        var config = VoiceLoungeConfig()
        config.roomName = .loadingName
        roomSettings.config = config
        syncHostInfo()

        startPlay()
        subscribeRoom()
    }

    func leaveRoom() {
        release()
        onClose?()
    }

    func startPlay() {
        sessionToken += 1
        let lounge = VoiceLounge()
        self.lounge = lounge
        Self.currentAudience = self
        lounge.join(liveID: liveID)
        seatStore = LiveSeatStore.create(liveID: liveID)
        seatUIStore.activate()
    }

    func onAudienceJoined() {
        guard isLiving, !hasJoinedLive, let lounge else { return }
        hasJoinedLive = true
        let info = lounge.state.value.currentLounge
        applyHifiAudioConfig()
        activateInteractions(
            hostUserID: info.ownerInfo.userID.isEmpty ? roomSettings.hostUserID : info.ownerInfo.userID)
        coGuest.activate()
        seatUIStore.activateAudienceList()
        applyLoungeInfo(info)
        livingView.isHidden = false
    }

    func subscribeRoom() {
        sessionCancellables.removeAll()
        guard let lounge else { return }
        let token = sessionToken

        lounge.state.subscribe().receive(on: DispatchQueue.main).sink { [weak self] state in
            guard let self, self.sessionToken == token else { return }
            let info = state.currentLounge
            if !info.liveID.isEmpty, info.liveID == self.liveID { self.applyLoungeInfo(info) }
            if !self.isCreating, state.connectState == .CONNECTED { self.onAudienceJoined() }
        }.store(in: &sessionCancellables)

        seatStore?.liveSeatEventPublisher.receive(on: DispatchQueue.main).sink { [weak self] event in
            switch event {
            case .onLocalMicrophoneClosedByAdmin:
                guard let self, self.coGuest.isOnSeat else { return }
                let selfID = self.selfUserID
                let seatList = self.seatStore?.state.value.seatList ?? []
                let info = seatList.first { $0.userInfo.userID == selfID }?.userInfo
                guard info?.microphoneStatus != .on else { return }
                LiveKitLog.info("[VoiceLounge] mic closed by admin, mute local microphone")
                self.seatStore?.muteMicrophone()
            case .onLocalMicrophoneOpenedByAdmin:
                guard let self, self.coGuest.isOnSeat else { return }
                LiveKitLog.info("[VoiceLounge] mic opened by admin, unmute self microphone")
                self.seatUIStore.unmuteSelfMicrophone()
            default: break
            }
        }.store(in: &sessionCancellables)

        lounge.loungeEvent.receive(on: DispatchQueue.main).sink { [weak self] event in
            guard let self, self.sessionToken == token else { return }
            switch event {
            case let .loungeError(code, message):
                guard code != .OK else { return }
                LiveKitLog.error(
                    "[VoiceLounge] audience lounge error liveID=\(self.liveID) code=\(code.rawValue) message=\(message)"
                )
                // Same as Player handleJoinFailure: an ended or missing lounge shows the end page.
                if code == .ERROR_JOIN_FAILED, !self.hasJoinedLive { self.showAudienceEnd() }
            case .onloungeEnded(_, _): self.showAudienceEnd()
            case let .onkickedOut(reason, _):
                let key: String
                switch reason {
                case .BY_ADMIN: key = "removed"
                case .BY_LOGGED_ON_OTHER_DEVICE: key = "other_device"
                case .BY_SERVER: key = "server"
                case .FOR_NETWORK_DISCONNECTED: key = "network"
                case .FOR_LOUNGE_CHANNEL_EXPIRED: key = "expired"
                @unknown default: key = "removed"
                }
                let message = LiveKitResources.localizedString("tuilivekit.player.interruption." + key)
                self.showAudienceEnd(reason: message)
            default: break
            }
        }.store(in: &sessionCancellables)
    }

    func showAudienceEnd(reason: String? = nil) {
        guard isLiving else { return }
        isLiving = false
        liveClock.stop()
        BottomSheetView.dismissAll()
        endEditing(true)
        releasePlaySession(roomEnded: true)
        livingView.isHidden = true
        audienceEndView.show(lounge: endPageLoungeInfo(), reason: reason)
    }

    // A lounge that ended before joining never reports its owner, so fall back to the list cache.
    func endPageLoungeInfo() -> LoungeInfo {
        guard latestLoungeInfo.ownerInfo.userID.isEmpty else { return latestLoungeInfo }
        var info = LoungeInfo()
        info.liveID = liveID
        if let cached = LiveListStore.shared.state.value.liveList.first(where: { $0.liveID == liveID }) {
            info.ownerInfo = cached.liveOwner
        }
        return info
    }

    func switchToNextLive() {
        guard !isFetchingNextLive, window != nil, onSwitchLive != nil else { return }
        isFetchingNextLive = true
        fetchNextLive(cursor: "", visitedCursors: [], token: sessionToken, selfID: selfUserID)
    }

    func fetchNextLive(cursor: String, visitedCursors: Set<String>, token: Int, selfID: String) {
        let visitedCursors = visitedCursors.union([cursor])
        LiveListStore.shared.fetchLiveList(cursor: cursor, count: 20) { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                guard self.window != nil, self.sessionToken == token, let onSwitchLive = self.onSwitchLive else {
                    self.isFetchingNextLive = false
                    return
                }
                switch result {
                case .success:
                    let state = LiveListStore.shared.state.value
                    let next = state.liveList.first {
                        !$0.liveID.isEmpty && $0.liveID != self.liveID
                            && (selfID.isEmpty || $0.liveOwner.userID != selfID)
                    }
                    if let next {
                        self.isFetchingNextLive = false
                        onSwitchLive(next)
                    } else if state.liveListCursor.isEmpty {
                        self.isFetchingNextLive = false
                        LiveToast.show(.noMoreLive)
                    } else if visitedCursors.contains(state.liveListCursor) {
                        self.isFetchingNextLive = false
                        LiveKitLog.error("[VoiceLounge] fetchLiveList returned a repeated cursor")
                        LiveToast.show(LiveKitResources.localizedString("tuilivekit.pusher.error.operation_failed"))
                    } else {
                        self.fetchNextLive(
                            cursor: state.liveListCursor, visitedCursors: visitedCursors, token: token, selfID: selfID)
                    }
                case .failure(let error):
                    self.isFetchingNextLive = false
                    LiveKitLog.error("[VoiceLounge] fetchLiveList failed code=\(error.code) message=\(error.message)")
                    LiveToast.show(LiveKitErrorText.message(error))
                }
            }
        }
    }

    func applyLoungeInfo(_ info: LoungeInfo) {
        if !info.ownerInfo.userID.isEmpty {
            if info.ownerInfo.userID != roomSettings.hostUserID { livingView.updateHostUserID(info.ownerInfo.userID) }
            latestLoungeInfo = info
            if let name = info.metaData[VoiceLoungeConfig.hostNameMetaKey], !name.isEmpty {
                latestLoungeInfo.ownerInfo.userName = name
            }
        }
        syncHostInfo()

        var config = roomSettings.config
        config.roomName = info.liveName.isEmpty ? liveID : info.liveName
        if VoiceLoungeConfig.hasMeta(in: info.metaData) { config.applyMeta(info.metaData) }
        if !VoiceLoungeConfig.hasTopicMeta(in: info.metaData), !info.notice.isEmpty { config.topic = info.notice }
        roomSettings.config = config
    }

    func releasePlaySession(roomEnded: Bool = false) {
        guard let lounge else { return }
        self.lounge = nil
        sessionToken += 1
        sessionCancellables.removeAll()
        hasJoinedLive = false
        coGuest.deactivate(roomEnded: roomEnded)
        deactivateInteractions()
        resetAudioEffects()
        livingView.setHifiEnabled(false)
        seatStore = nil
        seatUIStore.deactivate()
        if !roomEnded { lounge.leave() }
    }
}

private extension VoiceLoungeView {
    static let defaultCaptureVolume = 100
    static let hifiAudioQualityJSON = "{\"api\":\"setAudioQualityEx\",\"params\":{\"audioScene\":18}}"
    static let hifiPrivateConfigJSON =
        "{\"api\":\"setPrivateConfig\",\"params\":{\"configs\":["
        + "{\"key\":\"Liteav.Audio.common.agc.version\",\"default\":\"0\",\"value\":\"6\"},"
        + "{\"key\":\"Liteav.Audio.common.ai.ec.model.type\",\"default\":\"0\",\"value\":\"6\"}" + "]}}"

    func applyHifiAudioConfig() {
        // AIVC 新模型不再需要这些参数下发（见「使用最新的AIVC模型」）；主干的 HiFi 标识同步不点亮。
        // let cloud = TRTCCloud.sharedInstance()
        // cloud.callExperimentalAPI(Self.hifiAudioQualityJSON)
        // cloud.callExperimentalAPI(Self.hifiPrivateConfigJSON)
        // livingView.setHifiEnabled(true)
    }
}

private extension String {
    static var emptyLiveId: String { LiveKitResources.localizedString("tuilivekit.voiceroom.error.empty_live_id") }
    static func topicChanged(_ args: CVarArg...) -> String {
        LiveKitResources.localizedFormat("tuilivekit.voiceroom.topic.changed", args)
    }
    static var topicCleared: String { LiveKitResources.localizedString("tuilivekit.voiceroom.topic.cleared") }
    static var duoConfirmOk: String { LiveKitResources.localizedString("tuilivekit.voiceroom.layout.duo_confirm_ok") }
    static var duoConfirmMessage: String {
        LiveKitResources.localizedString("tuilivekit.voiceroom.layout.duo_confirm_message")
    }
    static var duoConfirmTitle: String {
        LiveKitResources.localizedString("tuilivekit.voiceroom.layout.duo_confirm_title")
    }
    static var noMoreLive: String { LiveKitResources.localizedString("tuilivekit.voiceroom.end.no_more_live") }
    static var loadingName: String { LiveKitResources.localizedString("tuilivekit.voiceroom.room.loading_name") }
    static var micPermissionTitle: String {
        LiveKitResources.localizedString("tuilivekit.voiceroom.mic_permission.title")
    }
    static var micPermissionMessage: String {
        LiveKitResources.localizedString("tuilivekit.voiceroom.mic_permission.message")
    }
    static var micPermissionSettings: String {
        LiveKitResources.localizedString("tuilivekit.voiceroom.mic_permission.settings")
    }
}
