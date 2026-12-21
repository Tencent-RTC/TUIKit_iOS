import AtomicXCore
import Combine
import UIKit
import SnapKit

@MainActor public enum GiftDisplayConfig {
    public static var isLandscapeGiftAnimationEnabled = false {
        didSet {
            guard isLandscapeGiftAnimationEnabled != oldValue else { return }
            NotificationCenter.default.post(name: animationConfigurationChanged, object: nil)
        }
    }

    static let animationConfigurationChanged = Notification.Name(
        "TUILiveKit.GiftDisplayConfig.animationConfigurationChanged")
}

/// Owns the "gift received -> gift rendered" loop by subscribing to
/// `GiftStore.giftEventPublisher` itself. Hosts may reserve local successful-send
/// previews, but never forward received gift events into the view.
final class GiftDisplayView: UIView {
    var onNoticeContentHeightChanged: ((CGFloat) -> Void)?
    var noticeContentHeight: CGFloat { noticeView.visibleContentHeight }
    var showsNoticeAvatarBorder = true { didSet { noticeView.showsAvatarBorder = showsNoticeAvatarBorder } }
    /// 可选过滤：返回 false 的礼物不弹提词条也不播特效动画。语聊房用它挡掉魔音卡，直播端不设置。
    var giftNameFilter: ((String) -> Bool)?

    private enum Constants {
        static let horizontalInset: CGFloat = 12
        static let channelHeight: CGFloat = 44
        static let channelSpacing: CGFloat = 4
    }

    private struct LocalGiftReservation {
        let id: UUID
        let comboKey: GiftDisplayItem.ComboKey
        let gift: GiftDisplayItem
        let presentationID: UUID?
        let animationID: UUID?
        var remainingCount: UInt
        var isDisplayed: Bool
    }

    /// SDK events can arrive off the main thread, before Combine queues delivery.
    private final class PresentationGeneration {
        private let lock = NSLock()
        private var id = UUID()

        var current: UUID {
            lock.lock()
            defer { lock.unlock() }
            return id
        }

        func reset() {
            lock.lock()
            defer { lock.unlock() }
            id = UUID()
        }
    }

    private let noticeViewport = UIView()
    private let noticeClipMask = CAShapeLayer()
    private var noticeTopBoundary: CGFloat?
    private let noticeView = GiftNoticeView()
    private let animationView = GiftAnimationView()
    private var noticeBottomConstraint: Constraint?
    private var giftStore: GiftStore?
    private var cancellables = Set<AnyCancellable>()
    private var liveID = ""
    var hostUserID: String?
    private var activatedLiveID: String?
    private var activationID = UUID()
    private let presentationGeneration = PresentationGeneration()
    private let fullscreenAnimationGeneration = PresentationGeneration()
    private var isPresentationEnabled = true
    private var isLandscapeMode = false
    private var isLandscapePresentationEnabled = true
    private var isFullscreenGiftAnimationEnabled = true
    private var isInBackground = UIApplication.shared.applicationState == .background
    private var isActive = true
    private var localGiftReservations: [LocalGiftReservation] = []

    init(liveID: String) {
        self.liveID = liveID
        super.init(frame: .zero)
        configureUI()
        NotificationCenter.default.addObserver(
            self, selector: #selector(handleApplicationDidEnterBackground),
            name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(handleApplicationDidBecomeActive),
            name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(updateAnimationPresentation),
            name: GiftDisplayConfig.animationConfigurationChanged, object: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit { NotificationCenter.default.removeObserver(self) }

    /// Window presence owns subscriptions; a retained, hidden stage can also
    /// deactivate its gift presentation without removing the view hierarchy.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { deactivate() } else { activate() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateNoticeClip()
    }

    /// Final Y coordinates in this view; the full-screen effect keeps its own canvas.
    func updateNoticeLayout(bottom: CGFloat, topBoundary: CGFloat?) {
        noticeBottomConstraint?.update(offset: bottom)
        if noticeTopBoundary != topBoundary {
            noticeTopBoundary = topBoundary
            updateNoticeClip()
        }
    }

    private func updateNoticeClip() {
        guard let noticeTopBoundary else {
            noticeViewport.layer.mask = nil
            return
        }
        let top = min(max(0, noticeTopBoundary), bounds.height)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        noticeClipMask.frame = noticeViewport.bounds
        noticeClipMask.path =
            UIBezierPath(rect: CGRect(x: 0, y: top, width: bounds.width, height: max(0, bounds.height - top))).cgPath
        noticeViewport.layer.mask = noticeClipMask
        CATransaction.commit()
    }

    func setActive(_ active: Bool) {
        isActive = active
        if active, window != nil { activate() } else { deactivate() }
    }

    /// Interruptions end the current presentation; enabling accepts only new gifts.
    func setPresentationEnabled(_ enabled: Bool) {
        guard isPresentationEnabled != enabled else { return }
        isPresentationEnabled = enabled
        resetPresentation()
    }

    private var canPresentNotices: Bool {
        isActive && activatedLiveID != nil && window != nil && isPresentationEnabled && isLandscapePresentationEnabled
            && !isInBackground
    }

    func setLandscapeMode(_ landscape: Bool) {
        isLandscapeMode = landscape
        updateAnimationPresentation()
    }

    @objc private func updateAnimationPresentation() {
        let enabled = !isLandscapeMode || GiftDisplayConfig.isLandscapeGiftAnimationEnabled
        guard isLandscapePresentationEnabled != enabled else { return }
        isLandscapePresentationEnabled = enabled
        noticeViewport.isHidden = !enabled
        resetPresentation()
    }

    /// The room preference only resets animations. Notices and local SDK echo reservations stay intact.
    func setFullscreenGiftAnimationEnabled(_ enabled: Bool) {
        guard isFullscreenGiftAnimationEnabled != enabled else { return }
        isFullscreenGiftAnimationEnabled = enabled
        fullscreenAnimationGeneration.reset()
        if !enabled { animationView.reset() }
    }

    private func show(_ gift: GiftDisplayItem, animationID: UUID?) {
        guard canPresentNotices, giftNameFilter?(gift.name) ?? true else { return }
        noticeView.enqueue(gift)
        if gift.isAdvanced, isFullscreenGiftAnimationEnabled, animationID == fullscreenAnimationGeneration.current {
            animationView.enqueue(resourceURL: gift.resourceURL)
        }
    }

    @discardableResult func reserveLocalGift(_ gift: GiftDisplayItem) -> UUID? {
        guard isActive, activatedLiveID != nil, gift.count > 0, giftNameFilter?(gift.name) ?? true else { return nil }
        let id = UUID()
        localGiftReservations.append(
            LocalGiftReservation(
                id: id, comboKey: gift.comboKey, gift: gift,
                // Hidden sends still need an SDK echo reservation, but never a preview.
                presentationID: canPresentNotices ? presentationGeneration.current : nil,
                animationID: isFullscreenGiftAnimationEnabled ? fullscreenAnimationGeneration.current : nil,
                remainingCount: gift.count, isDisplayed: false))
        return id
    }

    func confirmLocalGift(id: UUID) {
        guard let index = localGiftReservations.firstIndex(where: { $0.id == id }),
            !localGiftReservations[index].isDisplayed, localGiftReservations[index].remainingCount > 0
        else { return }
        localGiftReservations[index].isDisplayed = true
        guard localGiftReservations[index].presentationID == presentationGeneration.current else { return }
        let reservation = localGiftReservations[index]
        show(Self.copy(reservation.gift, count: reservation.remainingCount), animationID: reservation.animationID)
    }

    func cancelLocalGift(id: UUID) { removeLocalGiftReservation(id: id) }

    func resetNotices() { noticeView.reset() }

    func resetPresentation() {
        presentationGeneration.reset()
        resetNotices()
        animationView.reset()
    }

    private func resetSession() {
        localGiftReservations.removeAll()
        resetPresentation()
    }

    private func configureUI() {
        isUserInteractionEnabled = false
        clipsToBounds = false
        addSubview(noticeViewport)
        noticeViewport.addSubview(noticeView)
        noticeView.onVisibleContentHeightChanged = { [weak self] height in self?.onNoticeContentHeightChanged?(height) }
        addSubview(animationView)
        // Keep overlapping capsules below the effect, including newly animated entries.
        noticeView.layer.zPosition = 0
        animationView.layer.zPosition = 1
        noticeViewport.snp.makeConstraints { make in make.edges.equalToSuperview() }
        noticeView.snp.makeConstraints { make in
            make.leading.trailing.equalToSuperview().inset(Constants.horizontalInset)
            make.height.equalTo(Constants.channelHeight * 2 + Constants.channelSpacing)
            noticeBottomConstraint = make.bottom.equalTo(self.snp.top).constraint
        }
        animationView.snp.makeConstraints { make in make.edges.equalToSuperview() }
    }

    @objc private func handleApplicationDidEnterBackground() {
        isInBackground = true
        resetPresentation()
    }

    @objc private func handleApplicationDidBecomeActive() {
        guard isInBackground else { return }
        isInBackground = false
        resetPresentation()
    }

    private func activate() {
        guard isActive, !liveID.isEmpty, activatedLiveID != liveID else { return }
        deactivate()

        let activationID = UUID()
        self.activationID = activationID
        activatedLiveID = liveID
        let giftStore = GiftStore.create(liveID: liveID)
        self.giftStore = giftStore
        giftStore.setLanguage(LiveKitResources.giftLanguageCode)

        let presentationGeneration = presentationGeneration
        let fullscreenAnimationGeneration = fullscreenAnimationGeneration
        giftStore.giftEventPublisher.map { ($0, presentationGeneration.current, fullscreenAnimationGeneration.current) }
            .receive(on: DispatchQueue.main).sink { [weak self] event, presentationID, animationID in
                guard let self, self.activationID == activationID else { return }
                self.receive(event, presentationID: presentationID, animationID: animationID)
            }.store(in: &cancellables)
    }

    private func deactivate() {
        activationID = UUID()
        cancellables.removeAll()
        giftStore = nil
        activatedLiveID = nil
        resetSession()
    }

    private func receive(_ event: GiftEvent, presentationID: UUID, animationID: UUID) {
        let payload: (String, Gift, UInt, LiveUserInfo, LiveUserInfo?)
        switch event {
        case let .onReceiveGiftWithReceiver(liveID, gift, count, sender, receiver) where hostUserID != nil:
            payload = (liveID, gift, count, sender, receiver)
        case let .onReceiveGift(liveID, gift, count, sender) where hostUserID == nil:
            payload = (liveID, gift, count, sender, nil)
        default: return
        }
        let (eventLiveID, gift, count, sender, receiver) = payload
        guard eventLiveID == activatedLiveID, count > 0 else { return }
        let receiverID = noticeReceiverID(receiver?.userID)
        let receivedGift = GiftDisplayItem(
            giftID: gift.giftID, name: gift.name, iconURL: gift.iconURL, resourceURL: gift.resourceURL,
            coins: gift.coins, count: count, senderID: sender.userID, senderName: sender.userName,
            senderAvatarURL: sender.avatarURL, receiverID: receiverID, receiverName: receiver?.userName ?? "")
        let visibleGifts = consumeLocalGiftReservations(
            comboKey: receivedGift.comboKey, count: receivedGift.count, animationID: animationID)
        guard presentationID == presentationGeneration.current else { return }
        for (visibleCount, animationID) in visibleGifts {
            show(Self.copy(receivedGift, count: visibleCount), animationID: animationID)
        }
    }

    func noticeReceiverID(_ receiverID: String?) -> String {
        guard let hostUserID, !hostUserID.isEmpty, let receiverID, receiverID != hostUserID else { return "" }
        return receiverID
    }

    private func consumeLocalGiftReservations(comboKey: GiftDisplayItem.ComboKey, count: UInt, animationID: UUID) -> [(
        UInt, UUID?
    )] {
        var unconsumedCount = count
        var visibleGifts: [(UInt, UUID?)] = []
        var index = 0
        while index < localGiftReservations.count, unconsumedCount > 0 {
            guard localGiftReservations[index].comboKey == comboKey else {
                index += 1
                continue
            }
            let consumed = min(unconsumedCount, localGiftReservations[index].remainingCount)
            // Preserve each local send when an aggregated SDK event arrives
            // before individual completions. Displayed or interrupted sends
            // are only reconciled; they must not enqueue another animation.
            if !localGiftReservations[index].isDisplayed,
                localGiftReservations[index].presentationID == presentationGeneration.current, consumed > 0
            {
                let reservedAnimationID = localGiftReservations[index].animationID
                visibleGifts.append((consumed, reservedAnimationID == animationID ? animationID : nil))
            }
            unconsumedCount -= consumed
            localGiftReservations[index].remainingCount -= consumed
            if localGiftReservations[index].remainingCount == 0 {
                localGiftReservations.remove(at: index)
            } else {
                index += 1
            }
        }
        if unconsumedCount > 0 { visibleGifts.append((unconsumedCount, animationID)) }
        return visibleGifts
    }

    private func removeLocalGiftReservation(id: UUID) {
        guard let index = localGiftReservations.firstIndex(where: { $0.id == id }) else { return }
        localGiftReservations.remove(at: index)
    }

    private static func copy(_ gift: GiftDisplayItem, count: UInt) -> GiftDisplayItem {
        GiftDisplayItem(
            giftID: gift.giftID, name: gift.name, iconURL: gift.iconURL, resourceURL: gift.resourceURL,
            coins: gift.coins, count: count, senderID: gift.senderID, senderName: gift.senderName,
            senderAvatarURL: gift.senderAvatarURL, receiverID: gift.receiverID, receiverName: gift.receiverName)
    }
}

// MARK: - Display data

struct GiftDisplayItem: Equatable {
    struct ComboKey: Equatable {
        let senderID: String
        let giftID: String
        let receiverID: String
    }

    let giftID: String
    let name: String
    let iconURL: String
    let resourceURL: String
    let coins: UInt
    let count: UInt
    let senderID: String
    let senderName: String
    let senderAvatarURL: String
    var receiverID = ""
    var receiverName = ""

    var comboKey: ComboKey { ComboKey(senderID: senderID, giftID: giftID, receiverID: receiverID) }
    var isAdvanced: Bool { !resourceURL.isEmpty }
}
