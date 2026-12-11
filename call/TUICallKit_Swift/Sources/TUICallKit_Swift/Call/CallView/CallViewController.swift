import AtomicXCore
import Combine
import SnapKit
import UIKit

final class CallViewController: UIViewController {

    private let callView: CallView
    private var previousIdleTimerDisabled: Bool?

    init(restoredFromFloating: Bool = false) {
        callView = CallView(restoredFromFloating: restoredFromFloating)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        view = callView
        callView.onSystemBarStyleChange = { [weak self] in self?.setNeedsStatusBarAppearanceUpdate() }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        previousIdleTimerDisabled = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = true
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        callView.setPageVisible(true)
    }

    func handOverCameraPreview() -> Bool {
        callView.handOverCameraPreview()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        callView.setPageVisible(false)
        if let previousIdleTimerDisabled {
            UIApplication.shared.isIdleTimerDisabled = previousIdleTimerDisabled
            self.previousIdleTimerDisabled = nil
        }
    }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        callView.isInvitePagePresented ? .darkContent : .lightContent
    }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        switch CallKitConfig.shared.screenOrientation {
        case 1: return .landscape
        case 2: return .all
        default: return .portrait
        }
    }

    override var shouldAutorotate: Bool {
        CallKitConfig.shared.screenOrientation == 2
    }
}

final class CallView: UIView {

    private let gradientLayer = CallKitTheme.makeAudioGradient()
    private let backdropImageView = UIImageView()
    private let callCoreView = CallCoreView(frame: .zero)
    private let overlayContainer = UIView()
    private var identityOverlay: CallIdentityOverlay?
    private var videoCallingOverlay: VideoCallingOverlay?
    private let topBar = TopBarView()
    private let controlPanel = CallControlPanel()
    private let routeBubble = AudioRouteBubble()
    private let bubbleDismissOverlay = UIControl()
    private let transcriptView = TranscriptView()
    private let tapHintPill = TapHintPill()
    private weak var inviteMemberPage: InviteMemberPage?
    private(set) var isInvitePagePresented = false
    var onSystemBarStyleChange: (() -> Void)?
    private var cancellables = Set<AnyCancellable>()
    private var hasConnected = false
    private var didOpenCameraPreview = false
    private var isImmersive = false
    private var openSheetCount = 0
    private var lastTranscriptionEnabled = false
    private var lastParticipantStatuses: [String: CallParticipantStatus] = [:]
    private var isNetworkWeak = false
    private var lastSignalWeakToastAt: Date?
    private static let signalWeakMinInterval: TimeInterval = 10
    private var backdropToken = 0
    private var didEnterMultiMode = false
    private var wasIncomingRinging = false
    private var simpleHintWorkItem: DispatchWorkItem?
    private var isPageVisible = false
    private let isRestoredFromFloating: Bool

    private var isIncomingRinging: Bool {
        let state = CallStore.shared.state.value
        let selfID = LoginStore.shared.state.value.loginUserInfo?.userID ?? ""
        return state.selfInfo.status == .waiting
            && !state.activeCall.inviterId.isEmpty
            && state.activeCall.inviterId != selfID
    }

    private var isOutgoingCall: Bool {
        let inviterID = CallStore.shared.state.value.activeCall.inviterId
        let selfID = LoginStore.shared.state.value.loginUserInfo?.userID ?? ""
        return !inviterID.isEmpty && inviterID == selfID
    }

    private var isVideo: Bool { CallStore.shared.state.value.isVideoCall }
    private var isMulti: Bool { CallStore.shared.state.value.isMultiCall }

    private static var defaultAvatar: UIImage? {
        CallKitResources.image(named: "callkit_default_avatar")
    }

    private static func makeWaitingDotsImage() -> UIImage? {
        let dot: CGFloat = 8
        let gap: CGFloat = 7
        let size = CGSize(width: dot * 3 + gap * 2, height: dot)
        let period: TimeInterval = 1.2
        let delays: [TimeInterval] = [0, 0.2, 0.4]
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        var frames: [UIImage] = []
        for frame in 0..<12 {
            let t = TimeInterval(frame) * 0.1
            let image = UIGraphicsImageRenderer(size: size).image { ctx in
                ctx.cgContext.setShadow(offset: CGSize(width: 0, height: 1),
                                        blur: 4,
                                        color: UIColor.black.withAlphaComponent(0.3).cgColor)
                for (index, delay) in delays.enumerated() {
                    let phase = max(0, (t - delay).truncatingRemainder(dividingBy: period) / period)
                    let p = phase < 0.35 ? phase / 0.35 : (phase < 0.7 ? 1 - (phase - 0.35) / 0.35 : 0)
                    let alpha: CGFloat = reduceMotion ? 0.9 : 0.28 + 0.72 * p
                    let diameter = dot * (reduceMotion ? 1 : 0.8 + 0.2 * p)
                    let centerX = dot / 2 + CGFloat(index) * (dot + gap)
                    let rect = CGRect(x: centerX - diameter / 2,
                                      y: (size.height - diameter) / 2,
                                      width: diameter,
                                      height: diameter)
                    UIColor.white.withAlphaComponent(0.92 * alpha).setFill()
                    ctx.cgContext.fillEllipse(in: rect)
                }
            }
            frames.append(image)
        }
        return UIImage.animatedImage(with: frames, duration: period)
    }

    init(restoredFromFloating: Bool) {
        isRestoredFromFloating = restoredFromFloating && CallStore.shared.state.value.selfInfo.status == .accept
        super.init(frame: .zero)
        setupCoreViewStaticResources()
        setupViews()
        bindState()
        applyBackdrop(Self.defaultAvatar)
        if isIncomingRinging {
            enterRingingMode()
        } else if isMulti {
            enterMultiMode()
        } else if isVideo {
            enterVideoCallingMode()
        } else {
            enterAudioCallingMode()
        }
        loadPeerProfile()
    }

    deinit {
        simpleHintWorkItem?.cancel()
        if didOpenCameraPreview {
            DeviceStore.shared.closeLocalCamera()
        }
    }

    private func setupCoreViewStaticResources() {
        CallCoreView.defaultAvatarImage = Self.defaultAvatar
        CallCoreView.waitingAnimationImage = Self.makeWaitingDotsImage()
        let badges: [VolumeLevel: String] = [.mute: "micoff", .low: "volume_low", .medium: "volume_medium",
                                             .high: "volume_high", .peak: "volume_peak"]
        callCoreView.setVolumeLevelIcons(icons: badges.compactMapValues { CallKitResources.badgeIconPath("callkit_badge_\($0).png") })
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        gradientLayer.frame = bounds
        applyTranscriptConstraints()
        applyTranscriptMaxHeight()
    }

    private func hitsGridItem(at point: CGPoint) -> Bool {
        guard let grid = findGridCollectionView(in: callCoreView) else { return false }
        return grid.indexPathForItem(at: grid.convert(point, from: self)) != nil
    }

    private func setupViews() {
        layer.insertSublayer(gradientLayer, at: 0)

        backdropImageView.contentMode = .scaleAspectFill
        backdropImageView.clipsToBounds = true

        let immersiveTap = UITapGestureRecognizer(target: self, action: #selector(handleImmersiveTap))
        immersiveTap.delegate = self
        immersiveTap.cancelsTouchesInView = false
        addGestureRecognizer(immersiveTap)

        [backdropImageView, callCoreView, overlayContainer, transcriptView, tapHintPill, topBar, controlPanel, bubbleDismissOverlay, routeBubble].forEach { addSubview($0) }
        [callCoreView, bubbleDismissOverlay, routeBubble, transcriptView].forEach { $0.isHidden = true }
        [backdropImageView, callCoreView, overlayContainer, bubbleDismissOverlay].forEach { $0.snp.makeConstraints { $0.edges.equalToSuperview() } }

        overlayContainer.isUserInteractionEnabled = false
        bubbleDismissOverlay.addAction(UIAction { [weak self] _ in self?.dismissBubbles() }, for: .touchUpInside)

        controlPanel.onSpeakerBubbleToggle = { [weak self] in
            guard let self else { return }
            self.toggleBubble(self.routeBubble, anchor: self.controlPanel.speakerAnchor, width: BubbleWidth.route)
        }
        controlPanel.onExpand = { [weak self] in self?.setImmersive(false) }
        transcriptView.onTap = { [weak self] in self?.handleTranscriptTap() }
        applyTranscriptConstraints()
        lastTranscriptionEnabled = CallKitConfig.shared.enableAITranscriber
        tapHintPill.snp.makeConstraints { make in
            make.center.equalToSuperview()
        }
        topBar.onInviteTap = { [weak self] in self?.presentInvitePage() }
        topBar.onMinimizeTap = { CallLauncher.shared.minimize() }
        routeBubble.onSelect = { [weak self] device in
            DeviceStore.shared.setCurrentSpeaker(device)
            self?.dismissBubbles()
        }

        topBar.snp.makeConstraints { make in
            make.top.equalTo(safeAreaLayoutGuide.snp.top)
            make.leading.trailing.equalToSuperview()
            make.height.equalTo(CallKitTheme.topBarHeight)
        }
        applyControlPanelConstraints(barMode: false)
    }

    private func toggleBubble(_ bubble: CallKitBubble, anchor: UIView?, width: CGFloat) {
        let shouldShow = bubble.isHidden
        dismissBubbles()
        guard shouldShow, let anchor else { return }
        layoutIfNeeded()
        if bubble === routeBubble {
            reloadRouteBubble()
        }
        bubbleDismissOverlay.isHidden = false
        bubble.show(anchoredTo: anchor, width: width)
    }

    private func reloadRouteBubble() {
        let state = DeviceStore.shared.state.value
        routeBubble.reload(devices: state.speakerList, current: state.currentSpeaker)
    }

    private var lastTranscriptConstraintKey = ""

    private func applyTranscriptConstraints() {
        let topLimit: CGFloat = didEnterMultiMode ? CallKitTheme.topBarHeight + 8 : 399
        let key = "\(topLimit)"
        guard key != lastTranscriptConstraintKey else { return }
        lastTranscriptConstraintKey = key
        transcriptView.snp.remakeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(24)
            make.bottom.equalTo(controlPanel.snp.top).offset(-8)
            make.top.greaterThanOrEqualTo(safeAreaLayoutGuide.snp.top).offset(topLimit)
        }
    }

    private func applyTranscriptMaxHeight() {
        let topLimit: CGFloat = didEnterMultiMode ? CallKitTheme.topBarHeight + 8 : 399
        let top = safeAreaInsets.top + topLimit
        let bottom = controlPanel.frame.minY - 8
        transcriptView.maxHeight = max(0, bottom - top)
    }

    private func refreshTranscriptVisibility() {
        transcriptView.isHidden = !CallKitConfig.shared.enableAITranscriber || !hasConnected
            || (isImmersive && !didEnterMultiMode)
    }

    private func presentTranscriptionSettings() {
        let content = TranscriptionSettingsSheet()
        content.onPickLanguage = { [weak self] in self?.presentLanguagePicker() }
        let sheet = presentSheet(content)
        content.onClose = { [weak sheet] in sheet?.dismiss() }
    }

    private func presentLanguagePicker() {
        let picker = LanguagePickerSheet()
        let sheet = presentSheet(picker)
        picker.onFinish = { [weak sheet] in sheet?.dismiss() }
    }

    private func presentSheet(_ content: UIView) -> CallKitBottomSheet {
        let sheet = CallKitBottomSheet()
        sheet.onDismiss = { [weak self] in self?.openSheetCount -= 1 }
        openSheetCount += 1
        sheet.show(in: self, content: content)
        return sheet
    }

    private func dismissBubbles() {
        routeBubble.isHidden = true
        bubbleDismissOverlay.isHidden = true
    }

    private func presentInvitePage() {
        dismissBubbles()
        inviteMemberPage?.removeFromSuperview()
        let page = InviteMemberPage()
        addSubview(page)
        page.snp.makeConstraints { make in make.edges.equalToSuperview() }
        inviteMemberPage = page
        isInvitePagePresented = true
        onSystemBarStyleChange?()
        page.onClose = { [weak self, weak page] in
            guard let self else { return }
            self.isInvitePagePresented = false
            self.onSystemBarStyleChange?()
            page?.removeFromSuperview()
        }
    }

    private func enterRingingMode() {
        wasIncomingRinging = true
        controlPanel.isHidden = true

        let overlay = CallIdentityOverlay(mode: .ringing)
        overlay.onAccept = { CallLauncher.shared.acceptIncoming() }
        overlay.onReject = { CallLauncher.shared.rejectIncoming() }
        identityOverlay = overlay
        installOverlay(overlay)
        overlay.reload()

        if isVideo {
            callCoreView.setLayoutTemplate(.float)
            callCoreView.isHidden = false
            CallLauncher.shared.prepareVideoBeautyIfNeeded()
            DeviceStore.shared.openLocalCamera(isFront: true) { result in
                guard case .failure(let error) = result else { return }
                CallKitLog.error("ringing preview openLocalCamera failed: code=\(error.code) message=\(error.message)")
            }
            didOpenCameraPreview = true
        }
    }

    private func enterAudioCallingMode() {
        let overlay = CallIdentityOverlay(mode: .calling)
        identityOverlay = overlay
        installOverlay(overlay)
    }

    private func enterVideoCallingMode() {
        backdropImageView.isHidden = true
        callCoreView.isHidden = false
        let overlay = VideoCallingOverlay()
        overlay.setCameraOff(DeviceStore.shared.state.value.cameraStatus != .on)
        videoCallingOverlay = overlay
        installOverlay(overlay)
        overlay.reload()
    }

    private func installOverlay(_ overlay: UIView) {
        overlayContainer.isUserInteractionEnabled = true
        overlayContainer.addSubview(overlay)
        overlay.snp.makeConstraints { $0.edges.equalToSuperview() }
    }

    private func enterMultiMode() {
        didEnterMultiMode = true
        applyBackdrop(Self.defaultAvatar, radius: 30, brightness: 0.8)
        backdropImageView.isHidden = false
        identityOverlay?.enterMultiMode()
        videoCallingOverlay?.isHidden = true
        if identityOverlay?.isHidden == true {
            overlayContainer.isUserInteractionEnabled = false
        }
        callCoreView.isHidden = false
        callCoreView.setLayoutTemplate(.grid)
        if isImmersive {
            setImmersive(false)
        } else {
            applyMultiControlPanel(collapsed: false)
        }
        applyTranscriptConstraints()
        loadAllParticipantAvatars()
    }

    private func handleSelfNetworkQuality() {
        let state = CallStore.shared.state.value
        let weak: Bool
        switch state.networkQualities[state.selfInfo.id] {
        case .poor, .bad, .veryBad, .down: weak = true
        default: weak = false
        }
        let wasWeak = isNetworkWeak
        isNetworkWeak = weak
        guard weak, !wasWeak, hasConnected else { return }
        let now = Date()
        if let last = lastSignalWeakToastAt, now.timeIntervalSince(last) < Self.signalWeakMinInterval { return }
        lastSignalWeakToastAt = now
        CallKitToast.show(CallKitResources.text("callkit.call.signal_weak"))
    }

    private func diffParticipantChanges() {
        let state = CallStore.shared.state.value
        let selfID = state.selfInfo.id
        let current = Dictionary(uniqueKeysWithValues: state.allParticipants
            .filter { $0.id != selfID }
            .map { ($0.id, $0.status) })
        defer { lastParticipantStatuses = current }

        guard !lastParticipantStatuses.isEmpty, !state.activeCall.callId.isEmpty,
              state.selfInfo.status == .accept, isMulti || didEnterMultiMode else { return }

        for (id, status) in current where status == .accept && lastParticipantStatuses[id] != .accept {
            showMemberToast("callkit.call.member_joined", userID: id)
        }
    }

    private func showMemberToast(_ key: String, userID: String) {
        CallKitContactLoader.load(userIDs: [userID]) { _, nickname, _ in
            let name = nickname.flatMap { $0.isEmpty ? nil : $0 } ?? userID
            CallKitToast.show(String(format: CallKitResources.text(key), name))
        }
    }

    private func loadAllParticipantAvatars() {
        let state = CallStore.shared.state.value
        var ids = state.allParticipants.map(\.id)
        for id in state.activeCall.inviteeIds + [state.activeCall.inviterId, state.selfInfo.id] where !id.isEmpty && !ids.contains(id) {
            ids.append(id)
        }
        guard !ids.isEmpty else { return }
        let apply: ([String: String]) -> Void = { [weak self] avatars in
            guard let self else { return }
            self.callCoreView.setParticipantAvatars(avatars: avatars)
            guard self.didEnterMultiMode,
                  let path = avatars[CallStore.shared.state.value.selfInfo.id],
                  let image = UIImage(contentsOfFile: path) else { return }
            self.applyBackdrop(image, radius: 30, brightness: 0.8)
        }
        CallKitContactLoader.fetch(userIDs: ids, success: { infos in
            var results: [String: String] = [:]
            let group = DispatchGroup()
            for info in infos {
                group.enter()
                CallKitAvatarLoader.file(from: info.avatarURL, name: info.userID) { path in
                    results[info.userID] = path
                    group.leave()
                }
            }
            group.notify(queue: .main) { apply(results) }
        }, failure: { code, desc in
            CallKitLog.error("multi avatar getContactInfo failed: code=\(code) desc=\(desc)")
            DispatchQueue.main.async { apply([:]) }
        })
    }

    @objc private func handleImmersiveTap() {
        setImmersive(!isImmersive)
    }

    private func handleTranscriptTap() {
        guard hasConnected, openSheetCount == 0, routeBubble.isHidden else { return }
        presentTranscriptionSettings()
    }

    private func setImmersive(_ immersive: Bool) {
        isImmersive = immersive
        dismissBubbles()
        topBar.setConcealed(immersive && !didEnterMultiMode)
        if immersive {
            simpleHintWorkItem?.cancel()
            simpleHintWorkItem = nil
            tapHintPill.hide()
        }
        refreshTranscriptVisibility()
        if isMulti {
            applyMultiControlPanel(collapsed: immersive)
        } else {
            controlPanel.isHidden = immersive
        }
    }

    private func applyMultiControlPanel(collapsed: Bool) {
        controlPanel.isHidden = false
        controlPanel.setCollapsed(collapsed)
        controlPanel.setBarBackground(true)
        applyControlPanelConstraints(barMode: true)
    }

    private func applyControlPanelConstraints(barMode: Bool) {
        controlPanel.snp.remakeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(barMode ? 0 : 16)
            make.bottom.equalToSuperview()
        }
    }

    private func bindState() {
        CallKitConfig.shared.transcriptionChanged.sinkOnMain(in: &cancellables) { [weak self] in
            guard let self else { return }
            self.refreshTranscriptVisibility()
            let enabled = CallKitConfig.shared.enableAITranscriber
            if enabled, !self.lastTranscriptionEnabled, self.hasConnected {
                self.transcriptView.showEnabledHint()
            }
            self.lastTranscriptionEnabled = enabled
        }
        DeviceStore.shared.state
            .subscribe(StatePublisherSelector { "\($0.currentSpeaker.deviceId)|\($0.speakerList.map { $0.deviceId }.joined(separator: ","))" })
            .sinkOnMain(in: &cancellables) { [weak self] _ in
                guard let self, !self.routeBubble.isHidden else { return }
                self.reloadRouteBubble()
            }
        CallStore.shared.state
            .subscribe(StatePublisherSelector { $0.allParticipants.map { "\($0.id):\($0.status.rawValue)" }.joined(separator: ",") })
            .sinkOnMain(in: &cancellables) { [weak self] _ in self?.diffParticipantChanges() }
        CallStore.shared.state
            .subscribe(StatePublisherSelector { $0.allParticipants.count })
            .sinkOnMain(in: &cancellables) { [weak self] _ in
                guard let self else { return }
                if !self.didEnterMultiMode, !self.isIncomingRinging, self.isMulti {
                    self.enterMultiMode()
                }
            }
        CallStore.shared.state
            .subscribe(StatePublisherSelector { $0.selfInfo.status })
            .sinkOnMain(in: &cancellables) { [weak self] status in
                guard let self, status == .accept, !self.hasConnected else { return }
                self.hasConnected = true
                self.didOpenCameraPreview = false
                self.refreshTranscriptVisibility()
                self.topBar.isHidden = false
                self.controlPanel.isHidden = false
                if self.isMulti {
                    self.enterMultiMode()
                } else if !self.didEnterMultiMode, self.isOutgoingCall, !self.isRestoredFromFloating {
                    CallKitToast.show(CallKitResources.text("callkit.call.connected"))
                }
                self.topBar.handleConnected()
                self.transitionToConnected()
                if CallKitConfig.shared.enableAITranscriber, !self.isRestoredFromFloating {
                    self.layoutIfNeeded()
                    self.transcriptView.showEnabledHint()
                }
                self.scheduleSimpleHint()
            }
        CallStore.shared.state
            .subscribe(StatePublisherSelector { state in
                state.networkQualities[state.selfInfo.id].map { "\($0.rawValue)" } ?? ""
            })
            .sinkOnMain(in: &cancellables) { [weak self] _ in self?.handleSelfNetworkQuality() }
        DeviceStore.shared.state
            .subscribe(StatePublisherSelector { $0.cameraStatus })
            .sinkOnMain(in: &cancellables) { [weak self] status in
                self?.videoCallingOverlay?.setCameraOff(status != .on)
            }
    }

    func handOverCameraPreview() -> Bool {
        defer { didOpenCameraPreview = false }
        return didOpenCameraPreview
    }

    func setPageVisible(_ visible: Bool) {
        isPageVisible = visible
        if !visible {
            simpleHintWorkItem?.cancel()
            simpleHintWorkItem = nil
            tapHintPill.hide()
        }
    }

    private func scheduleSimpleHint() {
        simpleHintWorkItem?.cancel()
        guard !CallKitConfig.shared.simpleViewHintShown else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.simpleHintWorkItem = nil
            self.showSimpleHintIfReady()
        }
        simpleHintWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    private func showSimpleHintIfReady() {
        let config = CallKitConfig.shared
        guard !config.simpleViewHintShown, hasConnected, !didEnterMultiMode, !isMulti, !isImmersive,
              isPageVisible, window?.isHidden == false,
              window?.windowScene?.activationState == .foregroundActive else { return }
        config.simpleViewHintShown = true
        tapHintPill.showTemporarily()
    }

    private func transitionToConnected() {
        let isAudioOneToOne = !isVideo && !didEnterMultiMode && !isMulti
        if wasIncomingRinging {
            controlPanel.alpha = 0
        }

        callCoreView.isHidden = isAudioOneToOne
        overlayContainer.isUserInteractionEnabled = false
        identityOverlay?.transitionToConnected(audioOneToOne: isAudioOneToOne)
        UIView.animate(withDuration: 0.25) {
            self.videoCallingOverlay?.alpha = 0
            self.topBar.alpha = 1
            self.controlPanel.alpha = 1
        } completion: { _ in
            self.videoCallingOverlay?.isHidden = true
            self.videoCallingOverlay?.alpha = 1
        }
    }

    private func loadPeerProfile() {
        let state = CallStore.shared.state.value
        let peerID = isIncomingRinging ? state.activeCall.inviterId : state.primaryPeerID
        guard let peerID, !peerID.isEmpty else { return }
        identityOverlay?.setName(peerID)
        CallKitContactLoader.fetch(userIDs: [peerID], success: { [weak self] infos in
            let info = infos.first
            DispatchQueue.main.async {
                if let nickname = info?.nickname, !nickname.isEmpty {
                    self?.identityOverlay?.setName(nickname)
                }
            }
            CallKitAvatarLoader.file(from: info?.avatarURL, name: peerID) { [weak self] path in
                guard let self, let path, !self.didEnterMultiMode else { return }
                self.callCoreView.setParticipantAvatars(avatars: [peerID: path])
                let image = UIImage(contentsOfFile: path)
                self.identityOverlay?.setAvatar(image)
                if let image, !self.isVideo {
                    self.applyBackdrop(image)
                }
            }
        }, failure: { code, desc in
            CallKitLog.error("peer avatar getContactInfo failed: code=\(code) desc=\(desc)")
        })
    }

    private func applyBackdrop(_ image: UIImage?, radius: Double = 26, brightness: CGFloat = 1.0) {
        backdropToken += 1
        let token = backdropToken
        guard let image else {
            backdropImageView.image = nil
            return
        }
        let targetSize = bounds.isEmpty ? UIScreen.main.bounds.size : bounds.size
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let blurred = CallKitImageBlur.blurred(image, targetSize: targetSize, radius: radius, brightness: brightness)
            DispatchQueue.main.async {
                guard let self, self.backdropToken == token else { return }
                self.backdropImageView.image = blurred ?? image
            }
        }
    }

    private enum BubbleWidth {
        static let route: CGFloat = 264
    }
}

extension CallView: UIGestureRecognizerDelegate {
    fileprivate func findGridCollectionView(in view: UIView) -> UICollectionView? {
        (view as? UICollectionView) ?? view.subviews.lazy.compactMap { self.findGridCollectionView(in: $0) }.first
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard hasConnected, openSheetCount == 0, !isInvitePagePresented,
              routeBubble.isHidden else { return false }
        if touch.view?.isDescendant(of: transcriptView) == true { return false }
        let point = touch.location(in: self)
        if !topBar.isHidden, topBar.isUserInteractionEnabled, topBar.frame.contains(point) { return false }
        if !controlPanel.isHidden, controlPanel.frame.contains(point) { return false }
        if hitsGridItem(at: point) { return false }
        var view = hitTest(point, with: nil)
        while let current = view {
            if String(describing: type(of: current)) == "CallParticipantView",
               isMulti || current.bounds.width < 200 {
                return false
            }
            view = current.superview
        }
        return true
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        true
    }
}

extension CallState {
    var primaryPeerID: String? {
        allParticipants.first(where: { $0.id != selfInfo.id })?.id ?? activeCall.inviteeIds.first
    }

    var isVideoCall: Bool { activeCall.mediaType == .video }

    var isMultiCall: Bool {
        !activeCall.chatGroupId.isEmpty || activeCall.inviteeIds.count > 1 || allParticipants.count > 2
    }
}

private extension Publisher where Failure == Never {
    func sinkOnMain(in cancellables: inout Set<AnyCancellable>, _ handler: @escaping (Output) -> Void) {
        receive(on: RunLoop.main).sink(receiveValue: handler).store(in: &cancellables)
    }
}

private final class TapHintPill: UIView {

    private var hideWorkItem: DispatchWorkItem?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = CallKitTheme.toastBackground
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.25
        layer.shadowRadius = 8
        layer.shadowOffset = CGSize(width: 0, height: 6)
        alpha = 0
        transform = CGAffineTransform(translationX: 0, y: 6)

        let iconView = UIImageView(image: CallKitResources.image(named: "callkit_icon_tap_hint")?.withRenderingMode(.alwaysTemplate))
        iconView.tintColor = CallKitTheme.sheetText3
        iconView.contentMode = .scaleAspectFit
        iconView.snp.makeConstraints { make in
            make.size.equalTo(22)
        }

        let label = UILabel()
        label.text = CallKitResources.text("callkit.cc.tap_hint")
        label.font = .systemFont(ofSize: 13)
        label.textColor = CallKitTheme.sheetText3

        let row = UIStackView(arrangedSubviews: [iconView, label])
        row.spacing = 8
        row.alignment = .center
        addSubview(row)
        row.snp.makeConstraints { make in
            make.edges.equalToSuperview().inset(UIEdgeInsets(top: 8, left: 10, bottom: 8, right: 14))
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
    }

    func showTemporarily() {
        hideWorkItem?.cancel()
        UIView.animate(withDuration: 0.28) {
            self.alpha = 1
            self.transform = .identity
        }
        let work = DispatchWorkItem { [weak self] in self?.hide() }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }

    func hide() {
        hideWorkItem?.cancel()
        hideWorkItem = nil
        UIView.animate(withDuration: 0.2) {
            self.alpha = 0
            self.transform = CGAffineTransform(translationX: 0, y: 6)
        }
    }
}
