import AtomicXCore
import Combine
import SnapKit
import UIKit

private struct VoiceLoungeGiftNoticeLayout {
    let noticeBottom: CGFloat
    let barrageHeightLimit: CGFloat

    init(
        barrageViewportHeight: CGFloat, barrageBottom: CGFloat, barrageContentHeight: CGFloat,
        minimumNoticeBottom: CGFloat, welcomeSpace: CGFloat, spacing: CGFloat
    ) {
        let availableHeight = max(0, barrageBottom - minimumNoticeBottom - welcomeSpace - spacing)
        barrageHeightLimit = min(barrageViewportHeight / 2, availableHeight)
        let visibleHeight = min(barrageContentHeight, barrageHeightLimit)
        noticeBottom = max(minimumNoticeBottom, barrageBottom - visibleHeight - welcomeSpace - spacing)
    }
}

final class VoiceLoungeLivingView: UIView {
    var onClose: (() -> Void)?

    let role: VoiceLoungeRole
    private let liveID: String
    private let seatStore: VoiceLoungeSeatStore
    private let livingActions: VoiceLoungeLivingActions

    private let backgroundView = VoiceLoungeBackgroundView()
    private let backgroundDimView = UIView()
    private let headerView: VoiceLoungeTopBar
    private let seatStage: VoiceLoungeSeatAreaView
    private let messageListView = BarrageStreamView()
    private let bottomBar: VoiceLoungeBottomBar

    private let invitationView: VoiceLoungeCoGuestBannerView
    private let applicationPanel = VoiceLoungeApplicationPanel()
    private lazy var selfSeatPanel = VoiceLoungeSelfSeatPanel(store: seatStore)
    private lazy var audienceMorePanel = VoiceLoungeLivingMorePanel(
        settings: seatStore.settings, livingActions: livingActions, role: .audience)
    private var audiencePanels: [BottomSheetView] {
        role == .audience ? [applicationPanel, selfSeatPanel, audienceMorePanel] : []
    }
    private let voiceLoungeBarrage = VoiceLoungeBarrage()
    private let audienceWelcomeView = AudienceWelcomeView()
    private var audienceWelcomeBottomConstraint: Constraint?
    private var audienceEventCancellables = Set<AnyCancellable>()
    private var messageBanCancellables = Set<AnyCancellable>()

    private let likeAnimationView = LikeAnimationView()
    private let likeButton: VoiceLoungeLikeButton
    private static let likeMargin: CGFloat = 14
    private var likeOffset: CGPoint = .zero
    private var likePanStartOffset: CGPoint = .zero
    private var hostLikeCancellables = Set<AnyCancellable>()
    private var lastHostLikeTotal: UInt?
    private let giftPanel = GiftSendPanelView()
    private weak var floatingGiftSendCombo: GiftSendComboButton?

    private let commentComposer = BarrageInputView()
    private var giftPlayView: GiftDisplayView?
    private lazy var giftSettingsPanel = VoiceLoungeGiftSettingsPanel(role: role)
    private var isFullscreenGiftAnimationEnabled = true
    private let commentStore = BarrageUIStore()
    private let likeStore = LiveUIStore()
    private let giftBarrageStore = GiftBarrageStore()

    private let audioEffectPanel = VoiceLoungeAudioEffectPanel(showsVoiceChanger: false)
    private let voiceChangerPanel = VoiceLoungeVoiceChangerPanel()
    private var didOpenVoiceChanger = false
    private var voiceUnsupportedAlert: VoiceLoungeAlertView?
    private let cardOverlay = VoiceLoungeCardOverlay()
    private let cardEffectView = VoiceLoungeCardEffectView()
    private let cardStore = VoiceLoungeCardStore()
    private let giftCardPage = VoiceLoungeGiftCardPage()
    private var cardCancellables = Set<AnyCancellable>()
    private var cardSession: VoiceLounge?
    private var cardSessionGeneration = 0
    /// 主播端当前已应用的卡角色，避免同角色累加时重复切换变声。
    private var cardRoleIndex: Int?
    /// 魔音卡浮窗默认贴底栏；第一排麦位有位置时改为停在麦位下方、「邀请」行之上。
    private var cardOverlayBottomConstraint: Constraint?
    private var captureVolume = 100
    private var audioEffectCancellables = Set<AnyCancellable>()
    private let musicView: VoiceLoungeMusicView
    private var musicLifecycleCancellables = Set<AnyCancellable>()
    private var isInBackground = false
    private var cancellables = Set<AnyCancellable>()

    private var skin = VoiceLoungeSkin.defaultSkin

    init(
        liveID: String, seatStore: VoiceLoungeSeatStore, giftRankStore: VoiceLoungeGiftRankStore,
        clock: VoiceLoungeLiveClock, livingActions: VoiceLoungeLivingActions
    ) {
        let role = seatStore.role
        self.role = role
        self.liveID = liveID
        self.seatStore = seatStore
        self.livingActions = livingActions
        self.headerView = VoiceLoungeTopBar(
            role: role, liveID: liveID, settings: seatStore.settings, giftRankStore: giftRankStore, clock: clock)
        self.bottomBar = VoiceLoungeBottomBar(liveID: liveID, seatStore: seatStore, livingActions: livingActions)
        self.seatStage = VoiceLoungeSeatAreaView(store: seatStore, livingActions: livingActions)
        self.invitationView = VoiceLoungeCoGuestBannerView(store: seatStore)
        self.musicView = VoiceLoungeMusicView(liveID: liveID)
        self.likeButton = VoiceLoungeLikeButton(isInteractive: role == .audience)
        super.init(frame: .zero)
        setupViews()
        setupConstraints()
        setupStyles()
        setupBindings()
        applySettings()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func activateInteractions(hostUserID: String, lounge: VoiceLounge) {
        guard !liveID.isEmpty else { return }
        commentStore.activate(liveID: liveID, hostUserID: hostUserID)
        likeStore.activate(liveID: liveID)
        headerView.activate()
        activateLikes()
        installGiftPlayView(liveID: liveID, hostUserID: hostUserID)
        // 礼物弹幕按首次收到排序，避免 2 秒连击合并后排到随后送出的魔音卡提示之后。
        commentStore.ordersByArrival = true
        giftBarrageStore.onGiftBarrageSettled = { [weak self] gift in self?.commentStore.appendGiftBarrage(gift) }
        giftBarrageStore.hostUserID = hostUserID
        // 魔音卡有自己的送出特效、通知弹幕和主播浮窗，不再进普通礼物弹幕。
        giftBarrageStore.giftNameFilter = { !AIVoice.isCardGift($0) }
        giftBarrageStore.activate(liveID: liveID)
        voiceLoungeBarrage.activate(liveID: liveID, voiceLounge: lounge, fallbackTopic: settings.topic)
        activateAudienceWelcome()
        activateAudioEffects()
        activateMessageBan()
        if role == .host { activateMusic() }
        activateCards(hostUserID: hostUserID, lounge: lounge)
    }

    func updateHostUserID(_ hostUserID: String) {
        giftPlayView?.hostUserID = hostUserID
        commentStore.activate(liveID: liveID, hostUserID: hostUserID)
        giftBarrageStore.hostUserID = hostUserID
        cardStore.updateHostUserID(hostUserID)
    }

    func setHifiEnabled(_ enabled: Bool) { headerView.setHifiEnabled(enabled) }

    func setCaptureVolume(_ volume: Int) { applyCaptureVolume(volume) }

    func deactivateInteractions() {
        stopFloatingGiftSendCombo()
        giftBarrageStore.onGiftBarrageSettled = nil
        giftBarrageStore.deactivate()
        voiceLoungeBarrage.deactivate()
        audienceEventCancellables.removeAll()
        messageBanCancellables.removeAll()
        bottomBar.setCommentBanned(false)
        audienceWelcomeView.reset()
        commentStore.deactivate()
        likeStore.deactivate()
        headerView.deactivate()
        likeAnimationView.deactivate()
        likeAnimationView.removeAllAnimations()
        hostLikeCancellables.removeAll()
        lastHostLikeTotal = nil
        giftPlayView?.setActive(false)
        giftPlayView?.removeFromSuperview()
        giftPlayView = nil
        isFullscreenGiftAnimationEnabled = true
        giftSettingsPanel.dismiss()
        audiencePanels.forEach { $0.dismiss() }
        commentComposer.reset()
        giftPanel.dismiss()
        audioEffectCancellables.removeAll()
        audioEffectPanel.dismiss()
        stopVoiceChanger()
        VoiceChangerPreviewClip.shared.stop()
        VoiceChangerPreviewClip.shared.finishCaptureProtection()
        VoiceLoungeVoiceTuner.shared.reset()
        deactivateMusic()
    }

    func stopVoiceChanger() {
        hidesUnsupportedVoiceNotice = false
        voiceChangerPanel.dismiss()
        voiceUnsupportedAlert?.removeFromSuperview()
        voiceUnsupportedAlert = nil
        let wasActive = didOpenVoiceChanger || cardSession != nil
        didOpenVoiceChanger = false
        deactivateCards()
        if wasActive { VoiceChangerStore.shared.endVoiceSession() }
    }

    private func setupViews() {
        addSubview(backgroundView)
        addSubview(backgroundDimView)
        addSubview(headerView)
        addSubview(seatStage)
        addSubview(messageListView)
        addSubview(audienceWelcomeView)
        addSubview(bottomBar)
        addSubview(likeButton)
        addSubview(invitationView)
        addSubview(likeAnimationView)
        addSubview(giftPanel)
        addSubview(commentComposer)
        addSubview(audioEffectPanel)
        addSubview(giftSettingsPanel)
        addSubview(voiceChangerPanel)
        addSubview(cardOverlay)
        addSubview(cardEffectView)
        addSubview(musicView)
        audiencePanels.forEach(addSubview)
    }

    private func setupConstraints() {
        backgroundView.snp.makeConstraints { $0.edges.equalToSuperview() }
        backgroundDimView.snp.makeConstraints { $0.edges.equalToSuperview() }
        likeAnimationView.snp.makeConstraints { $0.edges.equalToSuperview() }
        giftPanel.snp.makeConstraints { $0.edges.equalToSuperview() }
        commentComposer.snp.makeConstraints { $0.edges.equalToSuperview() }
        audioEffectPanel.snp.makeConstraints { $0.edges.equalToSuperview() }
        giftSettingsPanel.snp.makeConstraints { $0.edges.equalToSuperview() }
        voiceChangerPanel.snp.makeConstraints { $0.edges.equalToSuperview() }
        musicView.snp.makeConstraints { $0.edges.equalToSuperview() }
        audiencePanels.forEach { panel in panel.snp.makeConstraints { $0.edges.equalToSuperview() } }

        headerView.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview()
            make.top.equalTo(safeAreaLayoutGuide.snp.top).offset(10)
            make.height.equalTo(82)
        }
        seatStage.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(16)
            make.top.equalTo(headerView.snp.bottom).offset(14)
        }
        bottomBar.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview()
            make.bottom.equalToSuperview()
            make.top.equalTo(safeAreaLayoutGuide.snp.bottom).offset(-62)
        }
        likeButton.snp.makeConstraints { make in
            make.trailing.equalTo(safeAreaLayoutGuide.snp.trailing).offset(-Self.likeMargin)
            make.bottom.equalTo(bottomBar.snp.top).offset(-Self.likeMargin)
            make.width.equalTo(VoiceLoungeLikeButton.size)
        }
        invitationView.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(14)
            make.bottom.equalTo(bottomBar.snp.top).offset(-10)
        }
        messageListView.snp.makeConstraints { make in
            make.leading.equalToSuperview().inset(14)
            make.width.equalToSuperview().multipliedBy(0.78)
            make.bottom.equalTo(bottomBar.snp.top).offset(-8)
            make.top.equalTo(seatStage.barrageTopAnchor).offset(12)
        }
        audienceWelcomeView.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview()
            make.height.equalTo(28)
            audienceWelcomeBottomConstraint = make.bottom.equalTo(bottomBar.snp.top).offset(-18).constraint
        }
        cardOverlay.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(12)
            cardOverlayBottomConstraint = make.bottom.equalTo(bottomBar.snp.top).offset(-10).constraint
        }
        cardEffectView.snp.makeConstraints { $0.edges.equalToSuperview() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateGiftNoticeLayout()
        updateCardOverlayLayout()
        cardOverlay.clampDrag()
        guard seatStage.frame.height > 0, bottomBar.frame.height > 0 else { return }
        let likeHomeTop = bottomBar.frame.minY - Self.likeMargin - VoiceLoungeLikeButton.size
        seatStage.updateColumnLimit(maxHeight: likeHomeTop - 12 - seatStage.frame.minY)
    }

    /// 魔音卡浮窗停在第一排麦位下方，避免压住麦位或邀请行；单列布局没有横向第二排，保持贴底栏。
    private func updateCardOverlayLayout() {
        guard let rowBottom = seatStage.firstSeatRowBottom, let constraint = cardOverlayBottomConstraint else { return }
        let wantedBottom = seatStage.frame.minY + rowBottom + 12 + cardOverlay.bounds.height
        let offset = min(bottomBar.frame.minY - 10, wantedBottom) - bottomBar.frame.minY
        guard abs((constraint.layoutConstraints.first?.constant ?? 0) - offset) > 0.5 else { return }
        constraint.update(offset: offset)
    }

    /// 魔音卡浮窗可拖的纵向位移范围：上不越过头部，下不压住底栏。
    private func cardOverlayDragRange() -> ClosedRange<CGFloat> {
        let home = cardOverlay.frame.offsetBy(dx: 0, dy: -cardOverlay.transform.ty)
        let upper = headerView.frame.maxY + 8 - home.minY
        let lower = bottomBar.frame.minY - 10 - home.maxY
        return min(upper, 0)...max(lower, 0)
    }

    private func updateGiftNoticeLayout() {
        guard let giftPlayView, bottomBar.frame.minY > 0 else { return }
        let spacing = LiveInteractionLayout.noticeSpacing
        let reservedNoticeHeight: CGFloat = 44 * 2 + 4
        let layout = VoiceLoungeGiftNoticeLayout(
            barrageViewportHeight: max(0, messageListView.bounds.height), barrageBottom: messageListView.frame.maxY,
            barrageContentHeight: messageListView.isHidden
                ? 0 : min(messageListView.contentHeight, messageListView.bounds.height),
            minimumNoticeBottom: min(bounds.height, headerView.frame.maxY + spacing + reservedNoticeHeight),
            welcomeSpace: audienceWelcomeView.isHidden ? 0 : audienceWelcomeView.bounds.height + 10, spacing: spacing)
        messageListView.setVisibleHeight(layout.barrageHeightLimit)
        giftPlayView.updateNoticeLayout(bottom: layout.noticeBottom, topBoundary: nil)
    }

    private func setupStyles() {
        backgroundColor = LiveTheme.Color.canvasBackground
        backgroundView.clipsToBounds = true
        backgroundDimView.backgroundColor = UIColor(red: 0.051, green: 0.055, blue: 0.078, alpha: 0.45)
        backgroundDimView.isUserInteractionEnabled = false
        likeButton.isHidden = role == .host
    }

    private func setupBindings() {
        giftPanel.onSendGift = { [weak self] gift, count in
            guard let self else { return }
            self.sendGift(
                gift, count: count, receiverID: self.giftPanel.receiverID ?? "",
                receiverName: self.giftPanel.receiverName)
        }
        giftPanel.extraPage = giftCardPage
        giftCardPage.canSend = { [weak self] in
            guard let self else { return false }
            return self.canSendCard()
        }
        giftPanel.selectedTabColor = skin.textStrong
        giftPanel.onAdvancedComboStart = { [weak self] gift in self?.beginFloatingGiftSendCombo(with: gift) }
        commentComposer.onSend = { [weak self] text in self?.commentStore.sendComment(text) }
        audioEffectPanel.canEditAudioEffects = { [weak self] in self?.canEditAudioEffects == true }
        audioEffectPanel.onSetCaptureVolume = { [weak self] volume in
            guard let self, self.canEditAudioEffects else { return }
            self.applyCaptureVolume(volume)
        }

        headerView.onClose = { [weak self] in self?.onClose?() }
        bottomBar.onComment = { [weak self] in self?.presentCommentComposer() }
        likeButton.onLike = { [weak self] in self?.sendLike() }
        if role == .audience {
            likeButton.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(handleLikePan(_:))))
        }
        cardOverlay.dragRange = { [weak self] in self?.cardOverlayDragRange() ?? 0...0 }
        bottomBar.onGiftSettings = { [weak self] in
            guard let self else { return }
            self.presentGiftSettings()
        }
        if role == .host {
            giftSettingsPanel.onToggleCardEffects = { [weak self] in
                guard let self else { return }
                self.toggleCardEffects()
            }
        }
        giftSettingsPanel.onFullscreenEffectsChanged = { [weak self] enabled in
            self?.setFullscreenGiftAnimationEnabled(enabled)
        }
        bottomBar.onGift = { [weak self] in self?.presentGiftPanel() }
        seatStage.onSendGift = { [weak self] userID, name in
            self?.presentGiftPanel(receiver: (userID: userID, name: name))
        }
        bottomBar.onAudioEffects = { [weak self] in self?.presentAudioEffects() }
        bottomBar.onBackgroundMusic = { [weak self] in self?.presentBackgroundMusic() }
        bottomBar.onVoiceChanger = { [weak self] in self?.presentVoiceChanger() }
        bottomBar.onAudienceLeftSeat = { [weak self] in
            guard let self else { return }
            self.voiceChangerPanel.dismiss()
            self.voiceUnsupportedAlert?.dismiss()
            self.audioEffectPanel.dismiss()
        }
        messageListView.onVisibleContentHeightChanged = { [weak self] height in
            guard let self else { return }
            self.audienceWelcomeBottomConstraint?.update(offset: -(height + 18))
            self.setNeedsLayout()
        }
        audienceWelcomeView.onVisibilityChanged = { [weak self] _ in self?.setNeedsLayout() }

        commentStore.onStateChanged = { [weak self] state in
            guard let self, state.liveID == self.liveID else { return }
            self.renderBarrage(state.comments)
        }
        commentStore.onSendError = { message in LiveToast.show(message) }

        seatStore.settings.changes.sink { [weak self] in self?.applySettings() }.store(in: &cancellables)
        if role == .audience { bindAudienceControls() }
    }

    private func bindAudienceControls() {
        let showApplication: (Int) -> Void = { [weak self] seatIndex in
            guard let self else { return }
            self.showApplicationPanel(seatIndex: seatIndex)
        }
        seatStage.onApplication = showApplication
        bottomBar.onApplication = showApplication
        seatStage.onSelfSeat = { [weak self] in
            guard let self else { return }
            self.showSelfSeatPanel()
        }
        applicationPanel.onConfirm = { [weak self] seatIndex in
            guard let self else { return }
            self.seatStore.coGuest.applyForSeat(seatIndex: seatIndex) { [weak self] in
                guard let self else { return false }
                return self.seatStore.validateApplicationTarget(seatIndex)
            }
        }
        applicationPanel.onCancelApplication = { [weak self] in
            guard let self, self.window != nil else { return }
            self.seatStore.coGuest.cancelApplication()
        }
        bottomBar.onAudienceMore = { [weak self] in self?.audienceMorePanel.show() }
        audienceMorePanel.onAudioEffects = { [weak self] in self?.presentAudioEffects() }
        audienceMorePanel.onGiftSettings = { [weak self] in self?.presentGiftSettings() }
        seatStore.coGuest.changes.sink { [weak self] in
            guard let self else { return }
            let coGuest = self.seatStore.coGuest
            if coGuest.isOnSeat
                || (self.applicationPanel.isShowingCancellation && coGuest.audienceSentApplicationSeatIndex == nil)
            {
                self.applicationPanel.dismiss()
            }
        }.store(in: &cancellables)
        seatStore.coGuest.invitationEvents.sink { [weak self] event in
            guard let self, case .received = event else { return }
            self.applicationPanel.dismiss()
            self.insertSubview(self.invitationView, aboveSubview: self.likeButton)
        }.store(in: &cancellables)
    }

    private func showApplicationPanel(seatIndex: Int) {
        let coGuest = seatStore.coGuest
        guard window != nil else { return }
        if coGuest.isOnSeat {
            if seatIndex == -1 { showSelfSeatPanel() }
            return
        }
        guard !coGuest.showHostInvitationIfPending() else { return }
        let isCancellation = coGuest.audienceSentApplicationSeatIndex != nil
        if !isCancellation {
            guard coGuest.canApplyForSeat, seatStore.validateApplicationTarget(seatIndex) else { return }
        }
        let avatarURL = LoginStore.shared.state.value.loginUserInfo?.avatarURL ?? ""
        applicationPanel.show(
            seatIndex: isCancellation ? nil : seatIndex, hostAvatarURL: settings.hostAvatarURL,
            selfAvatarURL: avatarURL, skin: skin)
    }

    private func showSelfSeatPanel() {
        guard window != nil else { return }
        selfSeatPanel.show()
    }

    private var settings: VoiceLoungeSettings { seatStore.settings }

    private func applySettings() {
        skin = settings.skin
        giftCardPage.skin = skin
        giftPanel.selectedTabColor = skin.textStrong
        musicView.applySkin(skin)
        audioEffectPanel.applySkin(skin)
        voiceChangerPanel.applySkin(skin)
        giftSettingsPanel.applySkin(skin)
        backgroundView.show(settings.background)
        if !liveID.isEmpty, commentStore.state.liveID == liveID { renderBarrage(commentStore.state.comments) }
    }

    private func activateAudienceWelcome() {
        audienceEventCancellables.removeAll()
        LiveAudienceStore.create(liveID: liveID).liveAudienceEventPublisher.receive(on: DispatchQueue.main).sink {
            [weak self] event in
            guard let self, case .onAudienceJoined(let user) = event, !user.userID.isEmpty else { return }
            self.audienceWelcomeView.enqueue(
                AudienceWelcome(
                    userID: user.userID, userName: user.userName.isEmpty ? user.userID : user.userName,
                    level: max(0, user.level)))
        }.store(in: &audienceEventCancellables)
    }

    private func activateMusic() {
        musicLifecycleCancellables.removeAll()
        isInBackground = UIApplication.shared.applicationState == .background
        musicView.activate()
        updateMusicSuspension()
        NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification).sink { [weak self] _ in
            self?.isInBackground = true
            self?.updateMusicSuspension()
        }.store(in: &musicLifecycleCancellables)
        NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification).sink { [weak self] _ in
            self?.isInBackground = false
            self?.updateMusicSuspension()
        }.store(in: &musicLifecycleCancellables)
    }

    private func deactivateMusic() {
        musicLifecycleCancellables.removeAll()
        musicView.deactivate()
        musicView.dismiss()
    }

    private func updateMusicSuspension() { musicView.setSuspended(isInBackground) }

    private func presentBackgroundMusic() { musicView.show() }

    private func renderBarrage(_ comments: [BarrageUIStore.Comment]) {
        let hostName = settings.hostName
        messageListView.bind(
            comments.filter { $0.gift != nil || !$0.text.isEmpty }.map {
                let name = $0.gift == nil && $0.role == .owner && !hostName.isEmpty ? hostName : $0.senderName
                return BarrageStreamView.Message(
                    id: $0.id, userName: name, content: $0.text, level: $0.level, role: $0.role, gift: $0.gift)
            })
    }

    private func presentCommentComposer() {
        if commentStore.isSelfMessageBanned() {
            LiveToast.show(BarrageUIStore.sendErrorMessage(code: 10017))
            return
        }
        giftPanel.dismiss()
        commentComposer.show()
    }

    private func presentGiftPanel(receiver: (userID: String, name: String)? = nil) {
        guard giftPlayView != nil else { return }
        stopFloatingGiftSendCombo()
        commentComposer.dismiss()
        renderCardState()
        giftPanel.setReceiver(userID: receiver?.userID, name: receiver?.name, hostUserID: giftBarrageStore.hostUserID)
        giftPanel.present(liveID: liveID)
    }

    private func sendLike() {
        likeAnimationView.showButtonLike(from: likeButton.heartCenter(in: likeAnimationView))
        likeStore.sendLike()
    }

    @objc private func handleLikePan(_ gesture: UIPanGestureRecognizer) {
        switch gesture.state {
        case .began: likePanStartOffset = likeOffset
        case .changed:
            let translation = gesture.translation(in: self)
            likeOffset = clampedLikeOffset(
                CGPoint(x: likePanStartOffset.x + translation.x, y: likePanStartOffset.y + translation.y))
            likeButton.transform = CGAffineTransform(translationX: likeOffset.x, y: likeOffset.y)
        case .ended, .cancelled, .failed:
            let range = likeOffsetRange()
            let snapToLeft = likeOffset.x < (range.minX + range.maxX) / 2
            likeOffset = CGPoint(x: snapToLeft ? range.minX : range.maxX, y: likeOffset.y)
            UIView.animate(
                withDuration: 0.28, delay: 0, usingSpringWithDamping: 0.82, initialSpringVelocity: 0,
                options: [.allowUserInteraction, .beginFromCurrentState]
            ) { self.likeButton.transform = CGAffineTransform(translationX: self.likeOffset.x, y: self.likeOffset.y) }
        default: break
        }
    }

    private func likeOffsetRange() -> CGRect {
        let home = likeButton.frame.applying(likeButton.transform.inverted())
        let safe = bounds.inset(by: safeAreaInsets)
        let minX = safe.minX + Self.likeMargin - home.minX
        let minY = headerView.frame.maxY + Self.likeMargin - home.minY
        return CGRect(x: minX, y: min(minY, 0), width: max(0, -minX), height: max(0, -minY))
    }

    private func clampedLikeOffset(_ offset: CGPoint) -> CGPoint {
        let range = likeOffsetRange()
        return CGPoint(x: min(range.maxX, max(range.minX, offset.x)), y: min(range.maxY, max(range.minY, offset.y)))
    }

    private func activateLikes() {
        hostLikeCancellables.removeAll()
        lastHostLikeTotal = nil
        guard role == .host else {
            likeAnimationView.activate(liveID: liveID) { [weak self] in
                guard let self else { return .zero }
                return self.likeButton.heartCenter(in: self.likeAnimationView)
            }
            return
        }
        LikeStore.create(liveID: liveID).state.subscribe().map { $0.totalLikeCount }.removeDuplicates().receive(
            on: DispatchQueue.main
        ).sink { [weak self] total in
            guard let self else { return }
            defer { self.lastHostLikeTotal = total }
            guard let last = self.lastHostLikeTotal, total > last else { return }
            self.showReceivedLikes(Int(min(total - last, 8)))
        }.store(in: &hostLikeCancellables)
    }

    private func showReceivedLikes(_ count: Int) {
        likeButton.pulse()
        for index in 0..<max(1, count) {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(index) * 0.14) { [weak self] in
                guard let self, self.window != nil else { return }
                self.likeAnimationView.showButtonLike(from: self.likeButton.heartCenter(in: self.likeAnimationView))
            }
        }
    }

    // MARK: - 魔音卡

    /// 主播与观众各自按收礼回声排队，送出特效与弹幕在各端本地呈现；
    /// 只有主播端真正切换 AI 变声（头像随之同步给全房间），卡全部结束时静默还原原声。
    private func activateCards(hostUserID: String, lounge: VoiceLounge) {
        deactivateCards()
        cardStore.onCardEvent = { [weak self] event in self?.handleCardEvent(event) }
        cardStore.onAllCardsEnded = { [weak self] last in
            guard let self else { return }
            if self.role == .host, self.cardRoleIndex != nil { VoiceChangerStore.shared.restoreCard() }
            self.cardRoleIndex = nil
            self.cardOverlay.reset()
            guard AIVoice.catalog.indices.contains(last.roleIndex) else { return }
            self.voiceLoungeBarrage.showLocalBarrageTip(
                Self.cardSender(of: last),
                text: LiveKitResources.localizedFormat(
                    "tuilivekit.voicelounge.card.end", AIVoice.catalog[last.roleIndex].name))
        }
        let sessionGeneration = cardSessionGeneration
        cardStore.changes.receive(on: DispatchQueue.main).sink { [weak self] in
            guard let self, self.cardSessionGeneration == sessionGeneration else { return }
            self.renderCardState()
            self.renderCards()
        }.store(in: &cardCancellables)
        cardSession = lounge
        cardStore.activate(liveID: liveID, hostUserID: hostUserID, lounge: lounge, isHost: role == .host)
        renderCardState()
    }

    private func canSendCard() -> Bool {
        guard let cardSession else { return false }
        let room = cardSession.state.value.currentLounge
        guard room.liveID.isEmpty || room.liveID == liveID else { return false }
        if room.liveID == liveID, let receiverID = giftPanel.receiverID, !receiverID.isEmpty {
            let ownerID = room.ownerInfo.userID
            if receiverID != ownerID {
                let message = LiveKitResources.localizedString(
                    ownerID.isEmpty
                        ? "tuilivekit.voicelounge.card.room_syncing" : "tuilivekit.voicelounge.card.host_only")
                LiveToast.show(message, in: window?.windowScene)
                return false
            }
        }
        let message: String
        switch cardStore.sendBlock() {
        case .paused: message = LiveKitResources.localizedString("tuilivekit.voicelounge.card.reception_paused_button")
        case .syncing: message = LiveKitResources.localizedString("tuilivekit.voicelounge.card.room_syncing")
        case .waiting(let seconds):
            message = LiveKitResources.localizedFormat("tuilivekit.voicelounge.card.send_wait", seconds)
        case nil: return true
        }
        LiveToast.show(message, in: window?.windowScene)
        return false
    }

    private func toggleCardEffects() {
        guard role == .host, cardSession?.state.value.currentLounge.liveID == liveID else { return }
        guard !cardStore.isUpdatingCardEffects else { return }
        let sessionGeneration = cardSessionGeneration
        let wasDisabled = cardStore.areCardEffectsDisabled
        let targetDisabled = !wasDisabled
        let titleKey: String
        let messageKey: String
        let confirmKey: String
        if wasDisabled {
            titleKey = "tuilivekit.voicelounge.card.enable_confirm_title"
            messageKey = "tuilivekit.voicelounge.card.enable_confirm_message"
            confirmKey = "tuilivekit.voicelounge.card.enable_confirm_ok"
        } else {
            titleKey = "tuilivekit.voicelounge.card.disable_confirm_title"
            messageKey = "tuilivekit.voicelounge.card.disable_confirm_message"
            confirmKey = "tuilivekit.voicelounge.card.disable_confirm_ok"
        }
        let action: () -> Void = { [weak self] in
            guard let self else { return }
            guard self.role == .host, self.cardSessionGeneration == sessionGeneration,
                self.cardSession?.state.value.currentLounge.liveID == self.liveID
            else { return }
            guard !self.cardStore.isUpdatingCardEffects, self.cardStore.areCardEffectsDisabled == wasDisabled else {
                return
            }
            self.giftSettingsPanel.dismiss()
            self.cardStore.setCardEffectsDisabled(
                targetDisabled,
                onPaused: { [weak self] in
                    guard let self, self.cardSessionGeneration == sessionGeneration else { return }
                    self.commentStore.sendComment(
                        LiveKitResources.localizedString("tuilivekit.voicelounge.card.reception_stopped"))
                },
                onTimeout: { [weak self] in
                    guard let self, self.cardSessionGeneration == sessionGeneration else { return }
                    LiveToast.show(
                        LiveKitResources.localizedString("tuilivekit.pusher.error.operation_failed"),
                        in: self.window?.windowScene)
                })
            self.renderCardState()
        }
        let title = LiveKitResources.localizedString(titleKey)
        let message = LiveKitResources.localizedString(messageKey)
        let confirmTitle = LiveKitResources.localizedString(confirmKey)
        let showConfirm =
            wasDisabled ? livingActions.confirm : (livingActions.confirmDestructive ?? livingActions.confirm)
        _ = showConfirm(title, message, confirmTitle, action)
    }

    private func renderCardState() {
        let disabled = cardStore.areCardEffectsDisabled
        if disabled, !cardEffectView.isHidden { cardEffectView.hide() }
        if role == .host {
            giftSettingsPanel.setCardEffects(disabled: disabled, updating: cardStore.isUpdatingCardEffects)
        } else {
            giftCardPage.setCardSendState(paused: disabled, hasActiveCard: cardStore.snapshot.card != nil)
        }
    }

    private func deactivateCards() {
        cardSessionGeneration &+= 1
        cardSession = nil
        cardCancellables.removeAll()
        cardStore.onCardEvent = nil
        cardStore.onAllCardsEnded = nil
        cardStore.deactivate()
        renderCardState()
        if role == .host, cardRoleIndex != nil { VoiceChangerStore.shared.restoreCard() }
        cardRoleIndex = nil
        cardOverlay.reset()
        cardEffectView.hide()
        bottomBar.setCardCountdown(left: 0, total: 0)
    }

    private func handleCardEvent(_ event: VoiceLoungeCardStore.Event) {
        let isHost = role == .host
        if isHost, let current = cardStore.snapshot.card, current.roleIndex != cardRoleIndex,
            AIVoice.catalog.indices.contains(current.roleIndex)
        {
            if cardRoleIndex == nil { voiceChangerPanel.dismiss() }
            cardRoleIndex = current.roleIndex
            VoiceChangerStore.shared.applyCard(AIVoice.catalog[current.roleIndex])
        }
        defer { renderCards() }
        guard let sender = event.sender, AIVoice.catalog.indices.contains(event.card.roleIndex) else { return }
        let name = AIVoice.catalog[event.card.roleIndex].name
        let text =
            event.queued
            ? LiveKitResources.localizedFormat("tuilivekit.voicelounge.card.notice_queue", name, event.position)
            : LiveKitResources.localizedFormat("tuilivekit.voicelounge.card.notice_start", name, AIVoice.cardSeconds)
        voiceLoungeBarrage.showLocalBarrageTip(sender, text: text)
        guard cardStore.canPlayCardEffect(fullscreenEnabled: isFullscreenGiftAnimationEnabled) else { return }
        let selfID = LoginStore.shared.state.value.loginUserInfo?.userID ?? ""
        cardEffectView.show(event, isHost: isHost, isSelfSender: !selfID.isEmpty && selfID == sender.userID)
    }

    /// 浮窗、按钮外圈与名牌秒数只在主播端出现。
    private func renderCards() {
        guard role == .host else { return }
        let snapshot = cardStore.snapshot
        guard snapshot.card != nil else {
            cardOverlay.isHidden = true
            bottomBar.setCardCountdown(left: 0, total: 0)
            VoiceChangerStore.shared.setCardSecondsLeft(0)
            return
        }
        cardOverlay.update(snapshot)
        bottomBar.setCardCountdown(left: snapshot.left, total: snapshot.total)
        VoiceChangerStore.shared.setCardSecondsLeft(snapshot.left)
    }

    private static func cardSender(of card: VoiceCardQueue.Card) -> LiveUserInfo {
        var user = LiveUserInfo()
        user.userID = card.senderID
        user.userName = card.senderName
        user.avatarURL = card.senderAvatar
        return user
    }

    private var canEditAudioEffects: Bool { role == .host || seatStore.coGuest.isOnSeat }

    private func presentAudioEffects() {
        guard canEditAudioEffects else {
            LiveToast.show(LiveKitResources.localizedString("tuilivekit.voiceroom.audio.join_seat_first"))
            return
        }
        audioEffectPanel.show(captureVolume: captureVolume)
    }

    private func presentGiftSettings() {
        guard cardSession != nil, let window, window.windowScene?.activationState != .background else { return }
        if role == .host { renderCardState() }
        giftSettingsPanel.show(fullscreenEffectsEnabled: isFullscreenGiftAnimationEnabled)
    }

    private func setFullscreenGiftAnimationEnabled(_ enabled: Bool) {
        guard cardSession != nil, isFullscreenGiftAnimationEnabled != enabled else { return }
        isFullscreenGiftAnimationEnabled = enabled
        giftPlayView?.setFullscreenGiftAnimationEnabled(enabled)
        if !enabled { cardEffectView.hide() }
    }

    private func presentVoiceChanger() {
        guard !VoiceChangerAIEngine.unsupported else {
            presentVoiceUnsupportedAlert()
            return
        }
        if role == .host, cardStore.snapshot.card != nil {
            LiveToast.show(
                LiveKitResources.localizedString("tuilivekit.voicelounge.card.voice_change_blocked"),
                in: window?.windowScene)
            return
        }
        didOpenVoiceChanger = true
        voiceChangerPanel.show()
    }

    private var hidesUnsupportedVoiceNotice = false

    private func presentVoiceUnsupportedAlert() {
        guard window != nil else { return }
        if hidesUnsupportedVoiceNotice {
            LiveToast.show(
                LiveKitResources.localizedString("tuilivekit.voiceroom.voice.device_unsupported"),
                in: window?.windowScene)
            return
        }
        let alert = voiceUnsupportedAlert ?? VoiceLoungeAlertView()
        if alert.superview == nil {
            addSubview(alert)
            alert.snp.makeConstraints { $0.edges.equalToSuperview() }
            voiceUnsupportedAlert = alert
        }
        alert.showVoiceUnsupported { [weak self] in
            guard let self else { return }
            self.hidesUnsupportedVoiceNotice = true
        }
    }

    private func applyCaptureVolume(_ volume: Int) {
        captureVolume = volume
        VoiceChangerPreviewClip.shared.setRoomCaptureVolume(volume)
    }

    private func activateMessageBan() {
        messageBanCancellables.removeAll()
        guard role == .audience else { return }
        LiveAudienceStore.create(liveID: liveID).state.subscribe().map { state -> Bool in
            guard let userID = LoginStore.shared.state.value.loginUserInfo?.userID, !userID.isEmpty else {
                return false
            }
            return state.messageBannedUserList.contains { $0.userID == userID }
        }.removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] banned in
            guard let self else { return }
            self.bottomBar.setCommentBanned(banned)
            if banned { self.commentComposer.dismiss() }
        }.store(in: &messageBanCancellables)
    }

    private func activateAudioEffects() {
        audioEffectCancellables.removeAll()
        guard role == .audience else { return }
        DeviceStore.shared.state.subscribe().map { $0.microphoneStatus == .on }.removeDuplicates().receive(
            on: DispatchQueue.main
        ).sink { [weak self] isOn in
            guard isOn, let self, self.seatStore.coGuest.isOnSeat else { return }
            self.reapplySavedAudioEffects()
        }.store(in: &audioEffectCancellables)
    }

    func reapplySavedAudioEffects() {
        let effects = AudioEffectStore.shared
        let state = effects.state.value
        effects.setAudioChangerType(type: state.audioChangerType)
        effects.setAudioReverbType(type: state.audioReverbType)
        effects.setVoiceEarMonitorVolume(volume: state.earMonitorVolume)
        effects.setVoiceEarMonitorEnable(enable: state.isEarMonitorOpened)
        VoiceLoungeVoiceTuner.shared.reapply()
        VoiceChangerPreviewClip.shared.setRoomCaptureVolume(captureVolume)
    }

    private func sendGift(_ gift: GiftSendPanelView.GiftItem, count: Int, receiverID: String, receiverName: String) {
        guard let playView = giftPlayView else { return }
        let normalizedCount = UInt(max(1, count))
        let profile = LoginStore.shared.state.value.loginUserInfo
        let localGift = profile.map {
            GiftDisplayItem(
                giftID: gift.id, name: gift.name, iconURL: gift.iconURL?.absoluteString ?? "",
                resourceURL: gift.resourceURL?.absoluteString ?? "", coins: UInt(max(0, gift.coins)),
                count: normalizedCount, senderID: $0.userID, senderName: $0.nickname ?? "",
                senderAvatarURL: $0.avatarURL ?? "", receiverID: playView.noticeReceiverID(receiverID),
                receiverName: receiverName)
        }
        let reservationID = localGift.flatMap { playView.reserveLocalGift($0) }
        let giftID = gift.id
        GiftStore.create(liveID: liveID).sendGift(giftID: giftID, count: normalizedCount, receiver: receiverID) {
            [weak playView] result in
            Task { @MainActor in
                if case .failure(let error) = result {
                    LiveKitLog.error("[VoiceLounge] send gift failed gift=\(giftID) error=\(error)")
                }
                guard let reservationID else { return }
                if case .success = result {
                    playView?.confirmLocalGift(id: reservationID)
                } else {
                    playView?.cancelLocalGift(id: reservationID)
                }
            }
        }
    }

    private func installGiftPlayView(liveID: String, hostUserID: String) {
        giftPlayView?.removeFromSuperview()
        let playView = GiftDisplayView(liveID: liveID)
        playView.hostUserID = hostUserID
        // 魔音卡只走卡片特效与浮窗，不弹普通礼物提词条、不播礼物特效动画。
        playView.giftNameFilter = { !AIVoice.isCardGift($0) }
        playView.showsNoticeAvatarBorder = false
        playView.setFullscreenGiftAnimationEnabled(isFullscreenGiftAnimationEnabled)
        insertSubview(playView, belowSubview: giftPanel)
        playView.snp.makeConstraints { $0.edges.equalToSuperview() }
        playView.setActive(true)
        giftPlayView = playView
    }

    private func stopFloatingGiftSendCombo() {
        floatingGiftSendCombo?.end()
        floatingGiftSendCombo?.removeFromSuperview()
        floatingGiftSendCombo = nil
    }

    private func beginFloatingGiftSendCombo(with gift: GiftSendPanelView.GiftItem) {
        stopFloatingGiftSendCombo()

        let receiverID = giftPanel.receiverID ?? ""
        let receiverName = giftPanel.receiverName
        let combo = GiftSendComboButton()
        combo.onSendOnce = { [weak self, weak combo] in
            guard let self, let combo, self.floatingGiftSendCombo === combo else { return }
            self.sendGift(gift, count: 1, receiverID: receiverID, receiverName: receiverName)
        }
        combo.onExpired = { [weak self, weak combo] in
            guard let self, let combo, self.floatingGiftSendCombo === combo else { return }
            self.stopFloatingGiftSendCombo()
            self.giftPanel.dismiss()
        }
        addSubview(combo)
        combo.snp.makeConstraints { make in
            make.trailing.equalTo(safeAreaLayoutGuide.snp.trailing).offset(-16)
            make.bottom.equalTo(bottomBar.snp.top).offset(-(Self.likeMargin + VoiceLoungeLikeButton.size + 10))
            make.width.equalTo(72)
            make.height.equalTo(96)
        }
        floatingGiftSendCombo = combo
        combo.begin(with: gift)
    }
}

@MainActor final class VoiceLoungeLiveClock {
    private(set) var startDate: Date?

    private var startUptime: TimeInterval?

    var elapsedSeconds: Int {
        guard let startUptime else { return 0 }
        return max(0, Int(Self.now - startUptime))
    }

    func start() {
        startDate = Date()
        startUptime = Self.now
    }

    func stop() {
        startDate = nil
        startUptime = nil
    }

    private static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
}

@MainActor final class VoiceLoungeLivingActions {
    var isMuted: () -> Bool = { false }
    var toggleMute: () -> Void = {}
    var changeLayout: (VoiceLoungeSeatLayout) -> Void = { _ in }
    var changeTopic: (String) -> Void = { _ in }
    var updateTranscriber: (VoiceLoungeAITranscriberPanel.State) -> Void = { _ in }
    var showTranscriberPanel: () -> Void = {}
    var confirm:
        (_ title: String, _ message: String, _ confirmTitle: String, _ action: @escaping () -> Void) -> () -> Void = {
            _, _, _, _ in {}
        }
    var confirmDestructive:
        ((_ title: String, _ message: String, _ confirmTitle: String, _ action: @escaping () -> Void) -> () -> Void)?
}

enum VoiceLoungeRole: Equatable {
    case host
    case audience
}
