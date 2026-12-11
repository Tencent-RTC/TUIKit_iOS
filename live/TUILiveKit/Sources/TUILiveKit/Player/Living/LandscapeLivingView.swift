import AtomicXCore
import SnapKit
import UIKit

/// Full-screen landscape canvas shown after the window scene is physically
/// rotated. No transform is needed: the system rotates every view,
/// including AtomicLiveView, panels and like animations.
/// Controls are independent views reading the shared stores, never moved from
/// PortraitLivingView.
@MainActor final class LandscapeLivingView: UIView, UIGestureRecognizerDelegate {
    var onExitLandscape: (() -> Void)?
    var player: AtomicPlayer?

    /// Panels and stores are owned by the landscape view itself.
    private let commentComposerView = BarrageInputView()
    private let qualityPanel = QualityPanel(frame: .zero)
    private let messageListView = BarrageStreamView()
    private let barrageStore = BarrageUIStore()
    private let giftBarrageStore = GiftBarrageStore()
    private var activatedLiveID: String?
    private let likeStore = LiveUIStore()
    private let likeAnimationView = LikeAnimationView()
    private weak var likeView: UIButton?
    /// Same member shape as PortraitLivingView; ready before landscape is entered.
    private var liveInfo: LiveInfo?

    /// Panel host at the right side, occupying 40% of the landscape screen width.
    let drawerContainer = UIView()

    private let topBar = UIStackView()
    private let bottomBar = UIStackView()
    private let hostInfoView = HostInfoView(likeStore: LiveUIStore())
    private let topGradient = CAGradientLayer()
    private let bottomGradient = CAGradientLayer()
    private let topGradientView = UIView()
    private let bottomGradientView = UIView()
    private var giftPanelShown = false
    private var danmakuEnabled = true
    private weak var danmakuToggleButton: UIButton?
    private weak var commentEntryView: UIView?
    private weak var danmakuSettingsButton: UIButton?
    private var controlsVisible = true
    private var idleGeneration = 0

    init() {
        super.init(frame: .zero)
        clipsToBounds = true
        qualityPanel.landscape = true
        configureGradients()
        configureLikeAnimation()
        configureTopBar()
        configureBottomBar()
        configureBarrageStream()
        configureDrawer()
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleCanvasTap))
        tap.cancelsTouchesInView = false
        tap.delaysTouchesEnded = false
        tap.delegate = self
        addGestureRecognizer(tap)
        showControls()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard gestureRecognizer is UITapGestureRecognizer else { return true }
        scheduleControlsHide()
        let barsShown = topBar.alpha > 0
        var touchedView = touch.view
        while let current = touchedView, current !== self {
            if current is UIControl || current === topBar || current === bottomBar || current === drawerContainer
                || (barsShown && current === messageListView)
            {
                return false
            }
            touchedView = current.superview
        }
        return true
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        topGradient.frame = topGradientView.bounds
        bottomGradient.frame = bottomGradientView.bounds
    }

    func bind(_ liveInfo: LiveInfo) {
        if self.liveInfo?.liveID != liveInfo.liveID { likeAnimationView.removeAllAnimations() }
        self.liveInfo = liveInfo
        hostInfoView.bind(liveInfo)
        barrageStore.activate(liveID: liveInfo.liveID, hostUserID: liveInfo.liveOwner.userID)
        likeStore.activate(liveID: liveInfo.liveID)
        updateGiftBarrageCollection()
    }

    override var isHidden: Bool {
        didSet {
            guard isHidden != oldValue else { return }
            if isHidden { likeAnimationView.removeAllAnimations() }
            updateGiftBarrageCollection()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            likeAnimationView.removeAllAnimations()
            activatedLiveID = nil
            giftBarrageStore.deactivate()
            giftBarrageStore.onGiftBarrageSettled = nil
            barrageStore.deactivate()
            likeStore.deactivate()
        } else if let liveInfo = liveInfo {
            bind(liveInfo)
        }
    }

    private func updateGiftBarrageCollection() {
        guard window != nil, !isHidden, let liveID = liveInfo?.liveID, !liveID.isEmpty else {
            activatedLiveID = nil
            giftBarrageStore.deactivate()
            return
        }
        guard activatedLiveID != liveID else { return }
        activatedLiveID = nil
        giftBarrageStore.deactivate()
        giftBarrageStore.onGiftBarrageSettled = { [weak self] gift in
            guard let self, self.activatedLiveID == liveID, self.liveInfo?.liveID == liveID else { return }
            self.barrageStore.appendGiftBarrage(gift)
        }
        activatedLiveID = liveID
        giftBarrageStore.activate(liveID: liveID)
    }

    func showControls() {
        applyControlsVisibility(true)
        scheduleControlsHide()
    }

    func hideControls() {
        idleGeneration += 1
        applyControlsVisibility(false)
    }

    func closePanel() {
        commentComposerView.dismiss()
        GiftSendPanelView.dismissPanel()
        qualityPanel.dismiss()
        commentComposerView.isHidden = true
        drawerContainer.isHidden = true
    }

    private func openQualityPanel() {
        guard let window, let player, let liveID = liveInfo?.liveID else { return }
        qualityPanel.configure(player: player, liveID: liveID)
        qualityPanel.refresh()
        if qualityPanel.superview !== window {
            window.addSubview(qualityPanel)
            qualityPanel.snp.remakeConstraints { make in make.edges.equalToSuperview() }
        }
        qualityPanel.present()
    }

    @objc private func handleCanvasTap() {
        if giftPanelShown {
            giftPanelShown = false
            GiftSendPanelView.dismissPanel()
            showControls()
            return
        }
        if controlsVisible && topBar.alpha > 0 { hideControls() } else { showControls() }
    }

    private func scheduleControlsHide() {
        idleGeneration += 1
        let generation = idleGeneration
        guard !giftPanelShown else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self, self.idleGeneration == generation, !self.giftPanelShown else { return }
            self.applyControlsVisibility(false)
        }
    }

    private func applyControlsVisibility(_ visible: Bool) {
        controlsVisible = visible
        let alpha: CGFloat = visible && !giftPanelShown ? 1 : 0
        topBar.alpha = alpha
        bottomBar.alpha = alpha
        topGradientView.alpha = alpha
        bottomGradientView.alpha = alpha
        let interactive = visible && !giftPanelShown
        topBar.subviews.forEach { $0.isUserInteractionEnabled = interactive }
        bottomBar.subviews.forEach { $0.isUserInteractionEnabled = interactive }
    }

    private func openComment(emoji: Bool = false) {
        GiftSendPanelView.dismissPanel()
        commentComposerView.show(emoji: emoji, landscape: true)
    }

    private func openGift() {
        commentComposerView.dismiss()
        commentComposerView.isHidden = true
        drawerContainer.isHidden = true
        GiftSendPanelView.show(
            liveID: liveInfo?.liveID ?? "", landscape: true, onDismiss: { [weak self] in self?.onGiftPanelDismissed() })
        // show() dismisses a previous presentation first, so set the state after it.
        giftPanelShown = true
        idleGeneration += 1
        applyControlsVisibility(controlsVisible)
    }

    private func onGiftPanelDismissed() {
        guard giftPanelShown else { return }
        giftPanelShown = false
        showControls()
    }

    private func sendLike() {
        guard let likeView else { return }
        let origin = likeView.convert(CGPoint(x: likeView.bounds.midX, y: likeView.bounds.minY), to: likeAnimationView)
        likeAnimationView.showButtonLike(from: origin)
        likeStore.sendLike()
    }

    private func toggleBarrage() {
        danmakuEnabled.toggle()
        let name = danmakuEnabled ? "livekit_barrage_toggle_on" : "livekit_barrage_toggle_off"
        danmakuToggleButton?.setImage(LiveKitResources.image(named: name), for: .normal)
        commentEntryView?.isHidden = !danmakuEnabled
        danmakuSettingsButton?.isHidden = !danmakuEnabled
        messageListView.isHidden = !danmakuEnabled
    }

    private func showStayTuned() { LiveToast.show(LiveKitResources.localizedString("tuilivekit.stay_tuned")) }

    private func configureGradients() {
        topGradient.colors = [
            UIColor.black.withAlphaComponent(0.64).cgColor, UIColor.black.withAlphaComponent(0.22).cgColor,
            UIColor.clear.cgColor,
        ]
        topGradient.locations = [0, 0.52, 1]
        topGradientView.layer.addSublayer(topGradient)
        topGradientView.isUserInteractionEnabled = false
        addSubview(topGradientView)
        topGradientView.snp.makeConstraints { make in
            make.leading.trailing.top.equalToSuperview()
            make.height.equalTo(d(105))
        }

        bottomGradient.colors = [
            UIColor.black.withAlphaComponent(0.78).cgColor, UIColor.black.withAlphaComponent(0.42).cgColor,
            UIColor.clear.cgColor,
        ]
        bottomGradient.locations = [0, 0.55, 1]
        bottomGradient.startPoint = CGPoint(x: 0.5, y: 1)
        bottomGradient.endPoint = CGPoint(x: 0.5, y: 0)
        bottomGradientView.layer.addSublayer(bottomGradient)
        bottomGradientView.isUserInteractionEnabled = false
        addSubview(bottomGradientView)
        bottomGradientView.snp.makeConstraints { make in
            make.leading.trailing.bottom.equalToSuperview()
            make.height.equalTo(d(96))
        }
    }

    private func configureLikeAnimation() {
        addSubview(likeAnimationView)
        likeAnimationView.snp.makeConstraints { make in make.edges.equalToSuperview() }
    }

    private func configureTopBar() {
        topBar.axis = .horizontal
        topBar.alignment = .center
        topBar.spacing = d(12)
        addSubview(topBar)
        topBar.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(d(30))
            make.top.equalToSuperview().offset(d(28))
            make.height.equalTo(d(36))
        }
        let backButton = UIButton(type: .custom)
        backButton.setImage(LiveKitResources.image(named: "livekit_return_arrow_icon"), for: .normal)
        backButton.imageView?.contentMode = .scaleAspectFit
        backButton.addAction(UIAction { [weak self] _ in self?.onExitLandscape?() }, for: .touchUpInside)
        topBar.addArrangedSubview(backButton)
        backButton.snp.makeConstraints { make in make.width.equalTo(d(28)) }

        topBar.addArrangedSubview(hostInfoView)
        hostInfoView.snp.makeConstraints { make in make.height.equalTo(d(36)) }
        let spacer = UIView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        topBar.addArrangedSubview(spacer)
        let quality = qualityButton()
        topBar.addArrangedSubview(quality)
        quality.snp.makeConstraints { make in
            make.height.equalTo(d(30))
            make.width.greaterThanOrEqualTo(d(72))
        }
    }

    private func configureBottomBar() {
        bottomBar.axis = .horizontal
        bottomBar.alignment = .center
        bottomBar.spacing = d(14)
        addSubview(bottomBar)
        bottomBar.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(d(30))
            make.bottom.equalToSuperview().offset(-d(18))
            make.height.equalTo(d(40))
        }
        let comment = commentEntry()
        commentEntryView = comment
        bottomBar.addArrangedSubview(comment)
        comment.snp.makeConstraints { make in
            make.height.equalTo(d(40))
            make.width.equalTo(d(120))
        }

        let toggle = imageButton("livekit_barrage_toggle_on") { [weak self] in self?.toggleBarrage() }
        danmakuToggleButton = toggle
        let settings = imageButton("livekit_barrage_toggle_settings") { [weak self] in self?.showStayTuned() }
        danmakuSettingsButton = settings
        let glyphs: [UIButton] = [toggle, settings]
        let spacer = UIView()
        let like = imageButton("livekit_player_like") { [weak self] in self?.sendLike() }
        likeView = like
        let trailingGlyphs: [UIButton] = [imageButton("livekit_player_gift") { [weak self] in self?.openGift() }, like]
        glyphs.forEach(bottomBar.addArrangedSubview)
        bottomBar.addArrangedSubview(spacer)
        trailingGlyphs.forEach(bottomBar.addArrangedSubview)
        (glyphs + trailingGlyphs).forEach { button in button.snp.makeConstraints { make in make.width.equalTo(d(34)) } }
    }

    /// Left-side barrage stream: 50pt from leading, 200x150pt, 10pt above bottomBar.
    private func configureBarrageStream() {
        addSubview(messageListView)
        messageListView.snp.makeConstraints { make in
            make.leading.equalToSuperview().offset(d(50))
            make.width.equalTo(d(200))
            make.height.equalTo(d(150))
            make.bottom.equalTo(bottomBar.snp.top).offset(-d(10))
        }
        barrageStore.onStateChanged = { [weak self] state in self?.renderComments(state.comments) }
    }

    private func renderComments(_ comments: [BarrageUIStore.Comment]) {
        let announcement = BarrageStreamView.Message(
            id: "player-system-announcement", userName: "",
            content: LiveKitResources.localizedString("tuilivekit.player.system_announcement"), level: 0,
            isSystemAnnouncement: true)
        messageListView.bind(
            [announcement]
                + comments.map {
                    BarrageStreamView.Message(
                        id: $0.id, userName: $0.senderName, content: $0.text, level: $0.level, role: $0.role,
                        gift: $0.gift)
                })
        messageListView.isHidden = !danmakuEnabled
    }

    private func configureDrawer() {
        drawerContainer.isHidden = true
        drawerContainer.isUserInteractionEnabled = false
        drawerContainer.layer.borderWidth = d(1)
        drawerContainer.layer.borderColor = UIColor.white.withAlphaComponent(0.1).cgColor
        addSubview(drawerContainer)
        drawerContainer.snp.makeConstraints { make in
            make.top.bottom.trailing.equalToSuperview()
            make.width.equalTo(360)
        }
        drawerContainer.addSubview(commentComposerView)
        commentComposerView.snp.makeConstraints { make in make.edges.equalToSuperview() }
        commentComposerView.isHidden = true
        commentComposerView.onSend = { [weak self] text in self?.barrageStore.sendComment(text) }
        commentComposerView.onPresentationChanged = { [weak self] isPresented in
            guard let self else { return }
            self.drawerContainer.isHidden = !isPresented
            self.drawerContainer.isUserInteractionEnabled = isPresented
        }
    }

    private func qualityButton() -> UIButton {
        let button = UIButton(type: .custom)
        button.setTitle(LiveKitResources.localizedString("tuilivekit.player.more.quality"), for: .normal)
        button.titleLabel?.font = .boldSystemFont(ofSize: d(14))
        button.setTitleColor(.white, for: .normal)
        button.backgroundColor = UIColor(red: 10 / 255, green: 10 / 255, blue: 15 / 255, alpha: 0.5)
        button.layer.cornerRadius = d(15)
        button.layer.borderWidth = d(1)
        button.layer.borderColor = UIColor.white.cgColor
        button.addAction(UIAction { [weak self] _ in self?.openQualityPanel() }, for: .touchUpInside)
        return button
    }

    private func commentEntry() -> UIView {
        let container = UIView()
        let entry = UIButton(type: .custom)
        entry.setTitle(LiveKitResources.localizedString("tuilivekit.player.comment_placeholder"), for: .normal)
        entry.titleLabel?.font = .systemFont(ofSize: d(12))
        entry.setTitleColor(UIColor.white.withAlphaComponent(0.5), for: .normal)
        entry.contentHorizontalAlignment = .left
        entry.contentEdgeInsets = UIEdgeInsets(top: 0, left: d(14), bottom: 0, right: d(48))
        entry.titleLabel?.lineBreakMode = .byTruncatingTail
        entry.backgroundColor = UIColor(red: 10 / 255, green: 10 / 255, blue: 15 / 255, alpha: 0.18)
        entry.layer.cornerRadius = d(18)
        entry.layer.borderWidth = d(1)
        entry.layer.borderColor = UIColor.white.withAlphaComponent(0.06).cgColor
        entry.addAction(UIAction { [weak self] _ in self?.openComment() }, for: .touchUpInside)
        container.addSubview(entry)
        entry.snp.makeConstraints { make in make.edges.equalToSuperview() }

        let emoji = UIButton(type: .custom)
        emoji.setImage(LiveKitResources.image(named: "live_emoji_icon"), for: .normal)
        emoji.imageView?.contentMode = .scaleAspectFit
        emoji.addAction(UIAction { [weak self] _ in self?.openComment(emoji: true) }, for: .touchUpInside)
        container.addSubview(emoji)
        emoji.snp.makeConstraints { make in
            make.centerY.equalToSuperview()
            make.trailing.equalToSuperview().offset(-d(10))
            make.size.equalTo(d(28))
        }
        return container
    }

    private func imageButton(_ name: String, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .custom)
        button.setImage(LiveKitResources.image(named: name), for: .normal)
        button.imageView?.contentMode = .scaleAspectFit
        button.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return button
    }

    private func d(_ value: CGFloat) -> CGFloat { value }
}
