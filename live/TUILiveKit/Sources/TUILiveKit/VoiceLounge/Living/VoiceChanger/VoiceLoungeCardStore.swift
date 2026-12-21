import AtomicXCore
import Combine
import Foundation

/// 语聊房魔音卡：收礼解析、排队和本端倒计时。
///
/// - 主播与观众各自监听送给主播的礼物，按同一规则排队：同卡累加时长，异卡排队，
///   因此送出特效、弹幕与「排第几位」在各端一致；只有主播端据此真正切换 AI 变声；
/// - 秒数由一只主线程计时器推进，浮窗、按钮外圈、名牌都读同一份 `snapshot`。
@MainActor final class VoiceLoungeCardStore {
    /// 卡片事件。
    /// - `sender` 非空表示刚收到的礼物（需要播送出 / 排队特效和弹幕），为空表示队列自动接上下一张；
    /// - `queued` 为真表示这张卡排在队尾尚未生效，`position` 为排队位次（从 1 起），`waitSeconds` 为预计等待秒数。
    struct Event {
        let card: VoiceCardQueue.Card
        let queued: Bool
        let sender: LiveUserInfo?
        var position = 0
        var waitSeconds = 0
    }

    var onCardEvent: ((Event) -> Void)?
    /// 最后一张卡播完：参数为刚结束的那张，宿主据此恢复原声并发结束弹幕。
    var onAllCardsEnded: ((VoiceCardQueue.Card) -> Void)?
    /// 每秒推进，宿主据此刷新浮窗进度与倒计时。
    let changes = PassthroughSubject<Void, Never>()

    private(set) var snapshot = VoiceCardQueue.Snapshot()
    private var queue = VoiceCardQueue()
    private var liveID = ""
    private var hostUserID = ""
    private var serial = 0
    private var timer: Timer?
    private var giftSubscription: AnyCancellable?
    private var loungeSubscription: AnyCancellable?
    private var lounge: VoiceLounge?
    private var isHost = false
    private(set) var areCardEffectsDisabled = false
    private var isCardEffectsReady = false
    var isUpdatingCardEffects: Bool { pendingCardEffectsChange != nil }
    private var pendingCardEffectsChange: (disabled: Bool, onPaused: () -> Void, onTimeout: () -> Void)?
    private var cardEffectsTimeout: Task<Void, Never>?
    private var cardEffectsGeneration = 0
    private var remoteQueueDeadline: Int64 = 0
    private var deferredQueueDeadline: Int64?
    private var generation = 0
    private static let cardEffectsKey = "voice_card_effects_disabled_v1"
    private static let queueDeadlineKey = "voice_card_queue_deadline_v1"

    enum SendBlock {
        case paused
        case syncing
        case waiting(Int)
    }

    func sendBlock() -> SendBlock? {
        guard let room = lounge?.state.value.currentLounge, room.liveID == liveID else { return .syncing }
        observeRoomMetadata()
        if areCardEffectsDisabled { return .paused }
        // CONNECTED can arrive before the room metadata fetch. An empty map is not an unlocked queue.
        let metadata = room.metaData
        guard metadata[VoiceLoungeConfig.hostNameMetaKey] != nil || metadata[Self.queueDeadlineKey] != nil else {
            return .syncing
        }
        let now = max(0, Int64(Date().timeIntervalSince1970 * 1_000))
        let delta = max(0, remoteQueueDeadline - now)
        let remoteWait = Int(delta / 1_000 + (delta % 1_000 > 0 ? 1 : 0))
        let wait = max(snapshot.sendWaitSeconds, remoteWait)
        if wait > 0 { return .waiting(wait) }
        // Local clocks can run ahead. Only the host's zero clears a published queue lock.
        return remoteQueueDeadline > 0 ? .syncing : nil
    }

    func setCardEffectsDisabled(_ disabled: Bool, onPaused: @escaping () -> Void, onTimeout: @escaping () -> Void) {
        guard isHost, !isUpdatingCardEffects, let lounge, lounge.state.value.currentLounge.liveID == liveID else {
            return
        }
        observeRoomMetadata()
        guard areCardEffectsDisabled != disabled else { return }
        pendingCardEffectsChange = (disabled, onPaused, onTimeout)
        cardEffectsGeneration &+= 1
        let request = cardEffectsGeneration
        cardEffectsTimeout = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 5_000_000_000) } catch { return }
            guard let self, self.cardEffectsGeneration == request, !Task.isCancelled else { return }
            self.observeRoomMetadata()
            self.finishCardEffectsChange(confirmed: false)
        }
        changes.send()
        lounge.setMetaData([Self.cardEffectsKey: disabled ? "1" : "0"])
    }

    func canPlayCardEffect(fullscreenEnabled: Bool) -> Bool {
        observeRoomMetadata()
        return fullscreenEnabled && isCardEffectsReady && !areCardEffectsDisabled
    }

    private func observeRoomMetadata() {
        guard let room = lounge?.state.value.currentLounge, room.liveID == liveID else { return }
        if let raw = room.metaData[Self.queueDeadlineKey], let deadline = Int64(raw), deadline >= 0 {
            remoteQueueDeadline = deadline
        }
        let disabled: Bool
        switch room.metaData[Self.cardEffectsKey] {
        case "1": disabled = true
        case "0": disabled = false
        case nil:
            // 新旧语聊房都在开房时发布主播名；仅队列更新不能确认首次动效设置。
            if room.metaData[VoiceLoungeConfig.hostNameMetaKey] != nil { isCardEffectsReady = true }
            return
        default: return
        }
        isCardEffectsReady = true
        let changed = disabled != areCardEffectsDisabled
        areCardEffectsDisabled = disabled
        if pendingCardEffectsChange?.disabled == disabled {
            finishCardEffectsChange(confirmed: true)
        } else if changed {
            changes.send()
        }
    }

    private func finishCardEffectsChange(confirmed: Bool) {
        guard let pendingCardEffectsChange else { return }
        self.pendingCardEffectsChange = nil
        cardEffectsTimeout?.cancel()
        cardEffectsTimeout = nil
        let deadline = deferredQueueDeadline
        deferredQueueDeadline = nil
        let currentRoom = lounge?.state.value.currentLounge.liveID == liveID
        if currentRoom, let deadline { lounge?.setMetaData([Self.queueDeadlineKey: String(deadline)]) }
        changes.send()
        guard currentRoom else { return }
        if !confirmed {
            pendingCardEffectsChange.onTimeout()
        } else if pendingCardEffectsChange.disabled {
            pendingCardEffectsChange.onPaused()
        }
    }

    private func publishQueueDeadline() {
        guard isHost, let lounge, lounge.state.value.currentLounge.liveID == liveID else { return }
        let wait = queue.snapshot.sendWaitSeconds
        let deadline = wait > 0 ? Int64(Date().timeIntervalSince1970 * 1_000) + Int64(wait) * 1_000 : 0
        if isUpdatingCardEffects {
            deferredQueueDeadline = deadline
        } else {
            lounge.setMetaData([Self.queueDeadlineKey: String(deadline)])
        }
    }

    private static let maxBatch: UInt = 99

    /// `hostUserID` 为空时接收全部礼物事件，拿到主播后用 `updateHostUserID` 补上。
    func activate(liveID: String, hostUserID: String, lounge: VoiceLounge, isHost: Bool) {
        deactivate()
        guard !liveID.isEmpty else { return }
        self.liveID = liveID
        self.hostUserID = hostUserID
        self.lounge = lounge
        self.isHost = isHost
        observeRoomMetadata()
        let generation = generation
        loungeSubscription = lounge.state.subscribe().receive(on: DispatchQueue.main).sink { [weak self] _ in
            guard let self, self.generation == generation else { return }
            self.observeRoomMetadata()
        }
        giftSubscription = GiftStore.create(liveID: liveID).giftEventPublisher.receive(on: DispatchQueue.main).sink {
            [weak self] event in
            guard let self, self.generation == generation else { return }
            self.receive(event)
        }
    }

    func updateHostUserID(_ hostUserID: String) { self.hostUserID = hostUserID }

    func deactivate() {
        generation &+= 1
        giftSubscription = nil
        loungeSubscription = nil
        cardEffectsGeneration &+= 1
        cardEffectsTimeout?.cancel()
        cardEffectsTimeout = nil
        pendingCardEffectsChange = nil
        remoteQueueDeadline = 0
        deferredQueueDeadline = nil
        lounge = nil
        isHost = false
        areCardEffectsDisabled = false
        isCardEffectsReady = false
        liveID = ""
        hostUserID = ""
        stopTimer()
        queue.clear()
        publish()
    }

    private func receive(_ event: GiftEvent) {
        if !hostUserID.isEmpty {
            // 收礼人为空按送给主播处理，与礼物弹幕一致；知道主播时只走这一路，避免重复计数。
            guard case let .onReceiveGiftWithReceiver(eventLiveID, gift, count, sender, receiver) = event,
                eventLiveID == liveID
            else { return }
            let receiverID = receiver?.userID ?? ""
            guard receiverID.isEmpty || receiverID == hostUserID else { return }
            handle(gift: gift, count: count, sender: sender)
            return
        }
        guard case let .onReceiveGift(eventLiveID, gift, count, sender) = event, eventLiveID == liveID else { return }
        handle(gift: gift, count: count, sender: sender)
    }

    private func handle(gift: Gift, count: UInt, sender: LiveUserInfo) {
        guard let roleIndex = AIVoice.cardRoleIndex(gift.name) else { return }
        var user = sender
        if user.userName.isEmpty { user.userName = user.userID }
        // 档位随角色：基础音色是魔音卡，进阶 / 旗舰（会员）音色是至尊卡（交互原型 tierOf）。
        let premium = AIVoice.catalog.indices.contains(roleIndex) && AIVoice.catalog[roleIndex].access == .member
        for _ in 0..<min(max(count, 1), Self.maxBatch) {
            serial += 1
            let card = VoiceCardQueue.Card(
                serial: serial, roleIndex: roleIndex, senderName: user.userName, premium: premium,
                senderID: user.userID, senderAvatar: user.avatarURL)
            _ = queue.enqueue(card)
            let state = queue.snapshot
            // 同角色累加到当前卡；否则看这张卡是否立即成为当前卡。
            let queued = state.card.map { $0 != card && $0.roleIndex != roleIndex } ?? true
            let position = queued ? state.queued.count : 0
            let wait = queued ? state.left + (position - 1) * AIVoice.cardSeconds : 0
            LiveKitLog.info("[VoiceLounge] card received role=\(roleIndex) queued=\(queued) position=\(position)")
            snapshot = state
            onCardEvent?(Event(card: card, queued: queued, sender: user, position: position, waitSeconds: wait))
        }
        ensureTimer()
        if queue.snapshot.isSendLocked { publishQueueDeadline() }
        publish()
    }

    private func ensureTimer() {
        guard timer == nil, queue.snapshot.card != nil else { return }
        let generation = self.generation
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.generation == generation else { return }
                self.tick()
            }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func tick() {
        let previous = queue.snapshot
        guard let ending = previous.card else {
            stopTimer()
            return
        }
        if queue.tick() {
            snapshot = queue.snapshot
            if let next = queue.snapshot.card {
                onCardEvent?(Event(card: next, queued: false, sender: nil))
            } else {
                stopTimer()
                if previous.isSendLocked { publishQueueDeadline() }
                onAllCardsEnded?(ending)
            }
        }
        publish()
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func publish() {
        snapshot = queue.snapshot
        changes.send()
    }
}
