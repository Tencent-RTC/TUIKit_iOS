import AtomicXCore
import SnapKit
import UIKit

@MainActor final class PortraitLivingView: SwipeCleanScreenView {
    private enum Constants {
        static let bottomBarBottomInset: CGFloat = 3
        static let bottomBarHeight: CGFloat = 39
    }

    var videoSeatRegions: (() -> [CGRect])?
    var onToast: ((String) -> Void)?
    var onFloatingWindowRequested: (() -> Void)?
    var onCommentComposerPresentationChanged: ((Bool) -> Void)?
    var player: AtomicPlayer?
    var onCoGuestUiStateChanged: ((CoGuestStatus) -> Void)? {
        get { coGuestView.onUiStateChanged }
        set { coGuestView.onUiStateChanged = newValue }
    }

    private let coHostStatusScrim = LivingScrimView(direction: .horizontalCenter)
    private let coHostStatusLabel = UILabel()
    private var isCoHostConnected = false

    func setCoHostConnected(_ connected: Bool) {
        guard isCoHostConnected != connected else { return }
        isCoHostConnected = connected
        updateCoHostStatus()
    }

    private func updateCoHostStatus() {
        guard isCoHostConnected else {
            coHostStatusScrim.isHidden = true
            return
        }
        let stageTop = (videoSeatRegions?() ?? []).filter { !$0.isEmpty && $0.intersects(bounds) }.map(\.minY).min()
        coHostStatusScrim.isHidden = !isJoinedChannel || isCleanMode || stageTop == nil || (stageTop ?? 0) < 22
        if let stageTop { coHostStatusScrim.frame = CGRect(x: 0, y: stageTop - 22, width: bounds.width, height: 22) }
    }

    private let movableContentView = UIView()
    private let audienceView = AudienceView()
    private let messageListView = BarrageStreamView()
    private let likeAnimationView = LikeAnimationView()

    private let bottomBarContainer = UIView()
    private let commentButton = UIButton(type: .custom)
    private let commentEmojiButton = UIButton(type: .custom)
    private let coGuestView = CoGuestIcon()
    private let giftButton = UIButton(type: .custom)
    private let moreButton = UIButton(type: .custom)
    private let likeButton = UIButton(type: .custom)

    private let cleanScreenButton = UIButton(type: .custom)

    private let commentComposerView = BarrageInputView()
    private let giftSendPanel = GiftSendPanelView()
    private let audienceListView = AudienceListPanel()
    private let morePanel = MorePanel()
    private var giftDisplayView: GiftDisplayView?

    private let hostInfoView = HostInfoView(frame: .zero)

    private var liveInfo: LiveInfo?
    private var isJoinedChannel = false
    private var isLandscapeMode = false
    private var activatedRoomLiveID: String?

    override init(frame: CGRect) {
        super.init(frame: frame)
        configureUI()
        likeAnimationView.enableTouchInteraction()
        bindActions()
        refresh()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        messageListView.setNeedsLayout()
        updateCoHostStatus()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard let window else {
            setCoHostConnected(false)
            giftSendPanel.dismiss()
            morePanel.dismissAll()
            return
        }
        [audienceListView, morePanel].forEach { panel in
            guard panel.superview !== window else { return }
            panel.removeFromSuperview()
            window.addSubview(panel)
            panel.snp.remakeConstraints { make in make.edges.equalToSuperview() }
        }
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func bind(_ liveInfo: LiveInfo) {
        updateLiveInfo(liveInfo)
        refresh()
    }

    func updateLiveInfo(_ liveInfo: LiveInfo) {
        self.liveInfo = liveInfo
        hostInfoView.bind(liveInfo)
        audienceView.bind(liveInfo)
        coGuestView.activate(liveInfo)
    }

    func setContentSafeAreaInsets(_ insets: UIEdgeInsets) {
        guard layoutMargins != insets else { return }
        layoutMargins = insets
    }

    func setJoinedChannel(_ joined: Bool) {
        if isJoinedChannel == joined {
            refresh()
            return
        }
        isJoinedChannel = joined
        if !joined {
            dismissInteractionOverlays(resetCommentDraft: true)
            if isCleanMode { setCleanMode(false, animated: false) }
        }
        refresh()
    }

    /// Hides the portrait controls while the rotated overlay owns the screen.
    func setLandscapeMode(_ landscape: Bool) {
        guard isLandscapeMode != landscape else { return }
        isLandscapeMode = landscape
        if landscape { dismissInteractionOverlays() }
        messageListView.setLandscapeMode(landscape)
        giftDisplayView?.setLandscapeMode(landscape)
        refresh()
    }

    func refresh() {
        let showBusiness = isJoinedChannel && !isCleanMode && !isLandscapeMode
        movableContentView.isHidden = !showBusiness
        likeAnimationView.isHidden = !isJoinedChannel || isLandscapeMode

        movableContentView.isUserInteractionEnabled = showBusiness
        movableContentView.accessibilityElementsHidden = !showBusiness

        let showJoinedChrome = isJoinedChannel && !isCleanMode && !isLandscapeMode
        audienceView.isHidden = !showJoinedChrome

        cleanScreenButton.isHidden = !(isJoinedChannel && isCleanMode)
    }

    func activateCoGuest(_ liveInfo: LiveInfo) { coGuestView.activate(liveInfo) }

    func deactivateCoGuest() { coGuestView.deactivate() }

    var isCoGuestOpeningCamera: Bool { coGuestView.isOpeningCamera }

    @discardableResult func invalidateCoGuestCameraRequests(allowRestore: Bool) -> Bool {
        coGuestView.invalidateCameraRequests(allowRestore: allowRestore)
    }

    func activateRoomFeatures(liveID: String, hostUserID: String) {
        guard !liveID.isEmpty, activatedRoomLiveID != liveID else { return }
        deactivateRoomFeatures()
        messageListView.bind(
            liveID: liveID, hostUserID: hostUserID, presentationSuspended: isCleanMode,
            canPresentWelcome: { [weak self] in
                guard let self else { return false }
                return self.isJoinedChannel && !self.isCleanMode
            })
        let display = GiftDisplayView(liveID: liveID)
        display.setLandscapeMode(isLandscapeMode)
        display.setSuspended(isCleanMode)
        giftDisplayView = display
        insertSubview(display, belowSubview: commentComposerView)
        display.snp.makeConstraints { $0.edges.equalToSuperview() }
        audienceListView.activate(liveID: liveID)
        hostInfoView.activateLikeCount(liveID: liveID)
        likeAnimationView.bind(liveID: liveID)
        activatedRoomLiveID = liveID
    }

    func deactivateRoomFeatures() {
        setCoHostConnected(false)
        guard activatedRoomLiveID != nil else { return }
        giftSendPanel.dismiss()
        giftDisplayView?.removeFromSuperview()
        giftDisplayView = nil
        messageListView.unbind()
        audienceListView.deactivate()
        hostInfoView.deactivateLikeCount()
        likeAnimationView.unbind()
        activatedRoomLiveID = nil
    }

    func prepareForReuse() {
        hostInfoView.prepareForReuse()
        audienceView.unbind()
        messageListView.unbind()
        setCleanMode(false, animated: false)
        dismissInteractionOverlays(resetCommentDraft: true)
        likeAnimationView.unbind()
        likeAnimationView.enableTouchInteraction()
        liveInfo = nil
        isJoinedChannel = false
        coGuestView.deactivate()
        refresh()
    }

    private func configureUI() {
        backgroundColor = .clear
        preservesSuperviewLayoutMargins = false
        insetsLayoutMarginsFromSafeArea = false
        layoutMargins = .zero

        configureBottomBar()
        configureCleanScreenButton()

        addSubview(movableContentView)
        [hostInfoView, messageListView, bottomBarContainer, likeAnimationView].forEach(movableContentView.addSubview)
        coHostStatusScrim.isHidden = true
        coHostStatusLabel.text = LiveKitResources.localizedString("tuilivekit.player.cohost.connected")
        coHostStatusLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        coHostStatusLabel.textColor = UIColor(red: 246 / 255, green: 250 / 255, blue: 1, alpha: 1)
        coHostStatusLabel.textAlignment = .center
        movableContentView.addSubview(coHostStatusScrim)
        coHostStatusScrim.addSubview(coHostStatusLabel)
        coHostStatusLabel.snp.makeConstraints { $0.edges.equalToSuperview() }
        addSubview(audienceView)
        addSubview(cleanScreenButton)

        addSubview(commentComposerView)
        commentComposerView.snp.makeConstraints { make in make.edges.equalToSuperview() }
        let stageTap = UITapGestureRecognizer(target: self, action: #selector(handleStageLikeTap(_:)))
        stageTap.cancelsTouchesInView = false
        stageTap.delegate = self
        addGestureRecognizer(stageTap)

        movableContentView.snp.makeConstraints { make in make.edges.equalToSuperview() }
        hostInfoView.snp.makeConstraints { make in
            make.leading.equalTo(layoutMarginsGuide.snp.leading).offset(20)
            make.top.equalTo(layoutMarginsGuide.snp.top).offset(10)
            make.height.equalTo(36)
        }
        audienceView.snp.makeConstraints { make in
            make.trailing.equalTo(layoutMarginsGuide.snp.trailing).offset(-42)
            make.centerY.equalTo(hostInfoView)
            make.height.equalTo(26)
        }
        messageListView.bind(composer: commentComposerView, scene: .playerPortrait)
        messageListView.snp.makeConstraints { $0.leading.equalTo(layoutMarginsGuide.snp.leading).offset(12) }
        messageListView.pin(
            above: bottomBarContainer, composer: commentComposerView, panel: giftSendPanel,
            seatRegions: { [weak self] in self?.videoSeatRegions?() ?? [] }
        ) { [weak self] presented in self?.onCommentComposerPresentationChanged?(presented) }
        bottomBarContainer.snp.makeConstraints { make in
            make.leading.trailing.equalTo(layoutMarginsGuide).inset(12)
            make.bottom.equalTo(layoutMarginsGuide.snp.bottom).offset(-Constants.bottomBarBottomInset)
            make.height.equalTo(Constants.bottomBarHeight)
        }
        likeAnimationView.snp.makeConstraints { make in make.edges.equalToSuperview() }
        cleanScreenButton.snp.makeConstraints { make in
            make.width.equalTo(42)
            make.height.equalTo(40)
            make.trailing.equalTo(layoutMarginsGuide.snp.trailing).offset(-25)
            make.bottom.equalTo(layoutMarginsGuide.snp.bottom).offset(-12)
        }

        cleanScreenButton.alpha = 0
        cleanScreenButton.isHidden = true

        setCleanAnimationViews(
            movableView: movableContentView,
            audienceProgress: { [weak audienceView] progress, travelDistance in
                audienceView?.setCleanScreenProgress(progress, travelDistance: travelDistance)
            }, restoreView: cleanScreenButton, animationCompletion: { [weak self] in self?.refresh() })
    }

    private func configureBottomBar() {
        configureBarButton(commentButton, accessibilityKey: "tuilivekit.player.comment")
        commentButton.setTitle(LiveKitResources.localizedString("tuilivekit.player.comment_placeholder"), for: .normal)
        commentButton.setTitleColor(UIColor.white.withAlphaComponent(0.50), for: .normal)
        commentButton.titleLabel?.font = .systemFont(ofSize: 12.5, weight: .regular)
        commentButton.contentHorizontalAlignment = .left
        commentButton.contentEdgeInsets = UIEdgeInsets(top: 0, left: 15, bottom: 0, right: 48)
        commentButton.layer.borderColor = UIColor.white.withAlphaComponent(0.06).cgColor
        commentButton.layer.shadowOpacity = 0.20
        commentEmojiButton.setImage(LiveKitResources.image(named: "live_emoji_icon"), for: .normal)

        configureBarButton(
            giftButton, imageName: "livekit_player_gift", imageSize: CGSize(width: 39, height: 39),
            accessibilityKey: "tuilivekit.player.gift", hasBackground: false)
        configureBarButton(
            moreButton, imageName: "livekit_player_floating", imageSize: CGSize(width: 26, height: 26),
            accessibilityKey: "tuilivekit.player.more", hasBackground: true)
        configureBarButton(
            likeButton, imageName: "livekit_player_like", imageSize: CGSize(width: 39, height: 39),
            accessibilityKey: "tuilivekit.player.like", hasBackground: false)

        let stack = UIStackView(arrangedSubviews: [commentButton, coGuestView, giftButton, moreButton, likeButton])
        stack.axis = .horizontal
        stack.spacing = 8.5
        stack.alignment = .center
        bottomBarContainer.addSubview(stack)
        stack.snp.makeConstraints { make in make.edges.equalToSuperview() }
        stack.addSubview(commentEmojiButton)
        commentEmojiButton.snp.makeConstraints { make in
            make.trailing.equalTo(commentButton.snp.trailing).offset(-10)
            make.centerY.equalTo(commentButton)
            make.width.height.equalTo(28)
        }
        [coGuestView, giftButton, moreButton, likeButton].forEach { button in
            button.snp.makeConstraints { make in make.width.height.equalTo(39) }
        }
        commentButton.snp.makeConstraints { make in make.height.equalTo(39) }
        commentButton.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    }

    private func configureBarButton(
        _ button: UIButton, imageName: String? = nil, imageSize: CGSize? = nil, accessibilityKey: String,
        hasBackground: Bool = true
    ) {
        if let imageName, let imageSize {
            button.setImage(resizedImage(named: imageName, size: imageSize), for: .normal)
            button.imageView?.contentMode = .center
        }
        if hasBackground {
            button.backgroundColor = UIColor(red: 0.04, green: 0.04, blue: 0.06, alpha: 0.18)
            button.layer.cornerRadius = 19.5
            button.layer.borderWidth = 1
            button.layer.borderColor = UIColor.white.withAlphaComponent(0.06).cgColor
        }
        button.accessibilityLabel = LiveKitResources.localizedString(accessibilityKey)
        button.addTarget(self, action: #selector(beginBarButtonPress(_:)), for: [.touchDown, .touchDragEnter])
        button.addTarget(
            self, action: #selector(endBarButtonPress(_:)),
            for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
    }

    private func resizedImage(named name: String, size: CGSize) -> UIImage? {
        guard let image = LiveKitResources.image(named: name) else { return nil }
        return UIGraphicsImageRenderer(size: size).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
            .withRenderingMode(.alwaysOriginal)
    }

    private func configureCleanScreenButton() {
        cleanScreenButton.setImage(LiveKitResources.image(named: "livekit_ic_controls_restore"), for: .normal)
        cleanScreenButton.imageView?.contentMode = .center
        cleanScreenButton.imageEdgeInsets = UIEdgeInsets(top: 6, left: 6, bottom: 4, right: 6)
        cleanScreenButton.backgroundColor = UIColor(red: 18 / 255, green: 18 / 255, blue: 22 / 255, alpha: 0.28)
        cleanScreenButton.layer.cornerRadius = 15
        cleanScreenButton.layer.shadowColor = UIColor.black.cgColor
        cleanScreenButton.layer.shadowOpacity = 0.25
        cleanScreenButton.layer.shadowOffset = CGSize(width: 0, height: 4)
        cleanScreenButton.layer.shadowRadius = 4
        cleanScreenButton.adjustsImageWhenHighlighted = false
        cleanScreenButton.accessibilityLabel = LiveKitResources.localizedString(
            "tuilivekit.player.restore_controls_accessibility")
    }

    private func likeButtonCenter(in view: UIView) -> CGPoint {
        likeButton.convert(CGPoint(x: likeButton.bounds.midX, y: likeButton.bounds.midY), to: view)
    }

    @objc private func beginBarButtonPress(_ sender: UIButton) {
        let scale: CGFloat = sender === commentButton ? 0.99 : 0.92
        UIView.animate(withDuration: 0.12) { sender.transform = CGAffineTransform(scaleX: scale, y: scale) }
    }

    @objc private func endBarButtonPress(_ sender: UIButton) {
        UIView.animate(withDuration: 0.12) { sender.transform = .identity }
    }

    private func bindActions() {
        audienceView.onToast = { [weak self] message in
            guard let self, self.isJoinedChannel else { return }
            self.onToast?(message)
        }
        audienceView.onAudience = { [weak self] in self?.presentAudienceList() }
        hostInfoView.onError = { [weak self] message in
            guard let self, self.isJoinedChannel else { return }
            self.onToast?(message)
        }

        morePanel.onFloatingWindowRequested = { [weak self] in self?.onFloatingWindowRequested?() }
        commentButton.addAction(UIAction { [weak self] _ in self?.presentCommentComposer() }, for: .touchUpInside)
        commentEmojiButton.addAction(
            UIAction { [weak self] _ in self?.presentCommentComposer(showEmojiPanel: true) }, for: .touchUpInside)
        giftButton.addAction(UIAction { [weak self] _ in self?.presentGiftSendPanel() }, for: .touchUpInside)
        moreButton.addAction(UIAction { [weak self] _ in self?.presentMorePanel() }, for: .touchUpInside)
        likeButton.addAction(
            UIAction { [weak self] _ in
                guard let self else { return }
                let origin = self.likeButtonCenter(in: self.likeAnimationView)
                self.likeAnimationView.showButtonLike(from: origin)
            }, for: .touchUpInside)

        cleanScreenButton.addAction(
            UIAction { [weak self] _ in self?.setCleanMode(false, animated: true) }, for: .touchUpInside)

        messageListView.onSendError = { [weak self] message in
            guard let self, self.isJoinedChannel, self.window != nil, self.activatedRoomLiveID == self.liveInfo?.liveID
            else { return }
            self.onToast?(message)
        }
    }

    override func onSwipeRight() { applyCleanModePresentation() }

    override func onSwipeLeft() { applyCleanModePresentation() }

    private func applyCleanModePresentation() {
        dismissInteractionOverlays()
        likeAnimationView.resetStageTap()
        movableContentView.isUserInteractionEnabled = false
        messageListView.setSuspended(isCleanMode)
        giftDisplayView?.setSuspended(isCleanMode)
    }

    func dismissInteractionOverlays(resetCommentDraft: Bool = false) {
        if resetCommentDraft { commentComposerView.reset() } else { commentComposerView.dismiss() }
        giftSendPanel.dismiss()
        audienceListView.dismiss()
        morePanel.dismissAll()
    }

    private func presentCommentComposer(showEmojiPanel: Bool = false) {
        guard commentComposerView.show(emoji: showEmojiPanel) else { return }
        audienceListView.dismiss()
        giftSendPanel.dismiss()
        morePanel.dismissAll()
    }

    private func presentGiftSendPanel() {
        audienceListView.dismiss()
        morePanel.dismissAll()
        commentComposerView.dismiss()
        giftSendPanel.show(from: self, liveID: activatedRoomLiveID ?? "")
    }

    private func presentMorePanel() {
        if morePanel.isPresented {
            morePanel.dismissAll()
            return
        }
        commentComposerView.dismiss()
        giftSendPanel.dismiss()
        audienceListView.dismiss()
        morePanel.configure(player: player, liveID: activatedRoomLiveID)
        morePanel.show()
    }

    private func presentAudienceList() {
        commentComposerView.dismiss()
        giftSendPanel.dismiss()
        morePanel.dismissAll()
        audienceListView.show()
    }

    @objc private func handleStageLikeTap(_ recognizer: UITapGestureRecognizer) {
        guard isJoinedChannel, !isCleanMode else { return }
        let rawPoint = recognizer.location(in: likeAnimationView)
        let point = CGPoint(
            x: min(max(rawPoint.x, 28), max(likeAnimationView.bounds.width - 28, 28)),
            y: min(max(rawPoint.y - 8, 62), max(likeAnimationView.bounds.height - 24, 62)))
        likeAnimationView.handleStageTap(at: point)
    }

    override var swipeEnabled: Bool { isJoinedChannel }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard gestureRecognizer is UITapGestureRecognizer else { return true }
        var touchedView = touch.view
        while let current = touchedView, current !== self {
            if current is UIControl || current === hostInfoView || current === audienceView
                || current === messageListView || current === bottomBarContainer || current === cleanScreenButton
            {
                likeAnimationView.resetStageTap()
                return false
            }
            touchedView = current.superview
        }
        guard liveInfo != nil else {
            likeAnimationView.resetStageTap()
            return false
        }
        return true
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool { true }
}
