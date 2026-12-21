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

/// Plays advanced gift effects on its own canvas.
final class GiftDisplayView: UIView {
    /// 语聊房用它挡掉魔音卡，视频直播不设置。
    var giftNameFilter: ((String) -> Bool)?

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

    private var animationView: GiftAnimationView?
    private var giftStore: GiftStore?
    private var cancellables = Set<AnyCancellable>()
    private let liveID: String
    var hostUserID: String?
    private var boundLiveID: String?
    private var activationID = UUID()
    private let presentationGeneration = PresentationGeneration()
    private let fullscreenAnimationGeneration = PresentationGeneration()
    private var isSuspended = false
    private var isLandscapeMode = false
    private var isLandscapePresentationEnabled = true
    private var isFullscreenGiftAnimationEnabled = true
    private var isInBackground = UIApplication.shared.applicationState == .background
    private var isBound = true

    init(liveID: String) {
        self.liveID = liveID
        super.init(frame: .zero)
        isUserInteractionEnabled = false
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
    /// unbind its gift presentation without removing the view hierarchy.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { unbindGiftEvents() } else { bindGiftEvents() }
    }

    func bind() {
        isBound = true
        if window != nil { bindGiftEvents() }
    }

    func unbind() {
        isBound = false
        unbindGiftEvents()
    }

    /// Interruptions end the current presentation; enabling accepts only new gifts.
    func setSuspended(_ suspended: Bool) {
        guard isSuspended != suspended else { return }
        isSuspended = suspended
        isHidden = suspended
        resetPresentation()
    }

    private var canPresent: Bool {
        isBound && boundLiveID != nil && window != nil && !isSuspended && isLandscapePresentationEnabled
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
        resetPresentation()
    }

    /// 房间设置只重置当前高级特效，不影响 Barrage 横幅和评论。
    func setFullscreenGiftAnimationEnabled(_ enabled: Bool) {
        guard isFullscreenGiftAnimationEnabled != enabled else { return }
        isFullscreenGiftAnimationEnabled = enabled
        fullscreenAnimationGeneration.reset()
        if !enabled { animationView?.reset() }
    }

    private func show(_ gift: GiftDisplayItem, animationID: UUID?) {
        guard canPresent, giftNameFilter?(gift.name) ?? true else { return }
        guard gift.isAdvanced, isFullscreenGiftAnimationEnabled, animationID == fullscreenAnimationGeneration.current
        else { return }
        if animationView == nil {
            let canvas = GiftAnimationView()
            addSubview(canvas)
            canvas.snp.makeConstraints { $0.edges.equalToSuperview() }
            animationView = canvas
        }
        animationView?.enqueue(resourceURL: gift.resourceURL)
    }

    private func resetPresentation() {
        presentationGeneration.reset()
        animationView?.reset()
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

    private func bindGiftEvents() {
        guard isBound, !liveID.isEmpty, boundLiveID != liveID else { return }
        unbindGiftEvents()

        let activationID = UUID()
        self.activationID = activationID
        boundLiveID = liveID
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

    private func unbindGiftEvents() {
        activationID = UUID()
        cancellables.removeAll()
        giftStore = nil
        boundLiveID = nil
        resetPresentation()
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
        guard eventLiveID == boundLiveID, count > 0 else { return }
        let receivedGift = GiftDisplayItem(
            giftID: gift.giftID, name: gift.name, iconURL: gift.iconURL, resourceURL: gift.resourceURL,
            coins: gift.coins, count: count, senderID: sender.userID, senderName: sender.userName,
            senderAvatarURL: sender.avatarURL, receiverID: noticeReceiverID(receiver?.userID),
            receiverName: receiver?.userName ?? "")
        guard presentationID == presentationGeneration.current else { return }
        show(receivedGift, animationID: animationID)
    }

    private func noticeReceiverID(_ receiverID: String?) -> String {
        guard let hostUserID, !hostUserID.isEmpty, let receiverID, receiverID != hostUserID else { return "" }
        return receiverID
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
