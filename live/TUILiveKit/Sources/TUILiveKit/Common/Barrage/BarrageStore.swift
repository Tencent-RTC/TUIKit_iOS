import AtomicXCore
import Combine
import Foundation
import UIKit

@MainActor final class BarrageUIStore {
    static let localTipTimestampKey = "livekit.localTipTimestamp"

    struct Comment: Equatable {
        let id: String
        let senderName: String
        let text: String
        let level: Int
        let role: Role
        let gift: LiveGiftBarrage?
        let timestamp: TimeInterval
    }

    struct State: Equatable {
        var liveID = ""
        var comments: [Comment] = []
    }

    var onStateChanged: ((State) -> Void)? { didSet { onStateChanged?(state) } }

    var onSendError: ((String) -> Void)?

    /// 可选：按到达顺序排序。礼物弹幕取连击首次收到时间，文本弹幕在其整秒内按本地首次出现时间细化
    /// （SDK 时间戳只有整秒）。语聊房开启，保证「先送的礼物在前、后到的本地提示在后」；直播端不设置，行为不变。
    var ordersByArrival = false
    /// 语聊房用它挡掉魔音卡，视频直播不设置。
    var giftNameFilter: ((String) -> Bool)?
    private var textArrivals: [String: TimeInterval] = [:]

    private struct ComboKey: Hashable {
        let senderID: String
        let receiverID: String
        let giftID: String
    }

    private struct PendingBarrage {
        var barrage: LiveGiftBarrage
        let timerID: UUID
        let timer: DispatchWorkItem
    }

    private var sessionID = UUID()
    private var pendingSends = Set<UUID>()
    private(set) var state = State()
    private var cancellables = Set<AnyCancellable>()
    private var hostUserID = ""
    private var adminUserIDs: Set<String> = []
    private var barrages: [Barrage] = []
    private var textComments: [Comment] = []
    private var giftBarrages: [Comment] = []
    private var giftStore: GiftStore { GiftStore.create(liveID: state.liveID) }
    private var giftSubscription: AnyCancellable?
    private var pendingGiftBarrages: [ComboKey: PendingBarrage] = [:]
    private var giftCollectionID = UUID()
    private var usesGiftReceiverEvents = false
    private var isGiftBarrageBound = false
    private var isGiftBarrageSuspended = false
    private var isApplicationActive = false

    func bind(
        liveID: String, hostUserID: String = LoginStore.shared.state.value.loginUserInfo?.userID ?? "",
        usesGiftReceiverEvents: Bool = false
    ) {
        guard !liveID.isEmpty else {
            unbind()
            return
        }
        if state.liveID == liveID, self.usesGiftReceiverEvents == usesGiftReceiverEvents {
            if self.hostUserID != hostUserID {
                self.hostUserID = hostUserID
                rebuildTextComments()
            }
            return
        }

        unbind()
        state.liveID = liveID
        self.hostUserID = hostUserID
        self.usesGiftReceiverEvents = usesGiftReceiverEvents
        isApplicationActive = UIApplication.shared.applicationState != .background

        let sessionID = self.sessionID
        let barrageStore = BarrageStore.create(liveID: liveID)
        barrageStore.state.subscribe().receive(on: DispatchQueue.main).sink { [weak self] barrageState in
            guard let self, self.sessionID == sessionID, self.state.liveID == liveID else { return }
            self.apply(barrageState)
        }.store(in: &cancellables)
        subscribeAdministrators(liveID: liveID, sessionID: sessionID)
        subscribeGiftLifecycle(sessionID: sessionID)
        // The player announcement must not wait for the first SDK message.
        notify()
    }

    private func subscribeGiftLifecycle(sessionID: UUID) {
        NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification).map { _ in false }
            .merge(
                with: NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification).map { _ in
                    true
                }
            ).receive(on: DispatchQueue.main).sink { [weak self] isActive in
                guard let self, self.sessionID == sessionID, self.isApplicationActive != isActive else { return }
                self.isApplicationActive = isActive
                self.updateGiftCollection()
            }.store(in: &cancellables)
    }

    // Administrator marks are room-wide audience state, so the badge also follows later grants and revokes.
    private func subscribeAdministrators(liveID: String, sessionID: UUID) {
        let audienceStore = LiveAudienceStore.create(liveID: liveID)
        audienceStore.state.subscribe().map { Set($0.adminList.map(\.userID).filter { !$0.isEmpty }) }
            .removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] adminUserIDs in
                guard let self, self.sessionID == sessionID, self.state.liveID == liveID else { return }
                self.adminUserIDs = adminUserIDs
                self.rebuildTextComments()
            }.store(in: &cancellables)
        audienceStore.fetchAudienceList(completion: nil)
    }

    func unbind() {
        sessionID = UUID()
        pendingSends.removeAll()
        cancellables.removeAll()
        giftCollectionID = UUID()
        giftSubscription = nil
        pendingGiftBarrages.values.forEach { $0.timer.cancel() }
        pendingGiftBarrages.removeAll()
        usesGiftReceiverEvents = false
        isGiftBarrageBound = false
        isGiftBarrageSuspended = false
        isApplicationActive = false
        hostUserID = ""
        adminUserIDs = []
        barrages.removeAll()
        textComments.removeAll()
        giftBarrages.removeAll()
        textArrivals.removeAll()
        state = State()
        notify()
    }

    func sendComment(_ text: String) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !state.liveID.isEmpty else { return }
        if isSelfMessageBanned() {
            onSendError?(Self.sendErrorMessage(code: 10017))
            return
        }
        let sessionID = self.sessionID
        let requestID = UUID()
        let liveID = state.liveID
        pendingSends.insert(requestID)
        BarrageStore.create(liveID: liveID).sendTextMessage(text: value, extensionInfo: nil) { [weak self] result in
            DispatchQueue.main.async {
                guard let self, self.sessionID == sessionID, self.pendingSends.remove(requestID) != nil else { return }
                if case .failure(let error) = result {
                    LiveKitLog.error(
                        "[BarrageUIStore] send comment failed liveID=\(liveID) code=\(error.code) message=\(error.message)"
                    )
                    self.onSendError?(Self.sendErrorMessage(code: error.code))
                }
            }
        }
    }

    // An empty list of visible seats can also mean an active grid is waiting for its first frames.
    var isGridActive: Bool {
        let liveID = state.liveID
        guard !liveID.isEmpty else { return false }
        if CoHostStore.create(liveID: liveID).state.value.coHostStatus == .connected { return true }
        let template = LiveSeatStore.create(liveID: liveID).state.value.canvas.templateID
        if template == CoGuestLayoutTemplate.gridLayout.templateId { return true }
        guard template == CoGuestLayoutTemplate.dynamicLayout.templateId else { return false }
        let localID = LoginStore.shared.state.value.loginUserInfo?.userID
        return CoGuestStore.create(liveID: liveID).state.value.connected.contains { user in
            if case .owner = user.role { return false }
            return !user.userID.isEmpty && user.userID != localID && (user.liveID.isEmpty || user.liveID == liveID)
        }
    }

    func isSelfMessageBanned() -> Bool {
        guard !state.liveID.isEmpty, let userID = LoginStore.shared.state.value.loginUserInfo?.userID, !userID.isEmpty
        else { return false }
        return LiveAudienceStore.create(liveID: state.liveID).state.value.messageBannedUserList.contains {
            $0.userID == userID
        }
    }

    static func sendErrorMessage(code: Int) -> String {
        let key: String
        switch code {
        case 10017, -2381: key = "muted"
        case -2380: key = "all_muted"
        case 10023, 10006, 7008, 9506, -2: key = "too_frequent"
        case 7015, 80001: key = "content_rejected"
        case 8001, 80002: key = "too_long"
        case 6014, 6206, -1002: key = "login_expired"
        case 6208: key = "login_elsewhere"
        case -2101: key = "not_joined"
        case 10010: key = "room_unavailable"
        case 10007: key = "no_permission"
        case 9508, 9512: key = "network_error"
        case 9510, 9518...9521, 9523...9525: key = "timeout"
        case 10016: key = "send_rejected"
        default: key = "send_failed"
        }
        return LiveKitResources.localizedString("tuilivekit.comment.\(key)")
    }

    func bindGiftBarrage() {
        guard !state.liveID.isEmpty, !isGiftBarrageBound else { return }
        isGiftBarrageBound = true
        updateGiftCollection()
    }

    func unbindGiftBarrage() {
        guard isGiftBarrageBound else { return }
        isGiftBarrageBound = false
        updateGiftCollection()
    }

    func setGiftBarrageSuspended(_ suspended: Bool) {
        guard !state.liveID.isEmpty, isGiftBarrageSuspended != suspended else { return }
        isGiftBarrageSuspended = suspended
        updateGiftCollection()
    }

    private func updateGiftCollection() {
        giftCollectionID = UUID()
        giftSubscription = nil
        pendingGiftBarrages.values.forEach { $0.timer.cancel() }
        pendingGiftBarrages.removeAll()
        guard isGiftBarrageBound, !isGiftBarrageSuspended, isApplicationActive, !state.liveID.isEmpty else { return }

        // Resubscribe after interruptions so queued events cannot settle on resume.
        let giftStore = self.giftStore
        giftStore.setLanguage(LiveKitResources.giftLanguageCode)
        let collectionID = giftCollectionID
        giftSubscription = giftStore.giftEventPublisher.receive(on: DispatchQueue.main).sink { [weak self] event in
            guard let self, self.giftCollectionID == collectionID else { return }
            self.receiveGift(event)
        }
    }

    private func receiveGift(_ event: GiftEvent) {
        if usesGiftReceiverEvents {
            guard case let .onReceiveGiftWithReceiver(eventLiveID, gift, count, sender, receiver) = event,
                eventLiveID == state.liveID, count > 0
            else { return }
            mergeIntoCombo(gift: gift, count: count, sender: sender, receiver: receiverIfNotHost(receiver))
            return
        }
        guard case let .onReceiveGift(eventLiveID, gift, count, sender) = event, eventLiveID == state.liveID, count > 0
        else { return }
        mergeIntoCombo(gift: gift, count: count, sender: sender, receiver: nil)
    }

    private func receiverIfNotHost(_ receiver: LiveUserInfo?) -> LiveUserInfo? {
        guard !hostUserID.isEmpty, let receiver, !receiver.userID.isEmpty, receiver.userID != hostUserID else {
            return nil
        }
        return receiver
    }

    private func mergeIntoCombo(gift: Gift, count: UInt, sender: LiveUserInfo, receiver: LiveUserInfo?) {
        guard giftNameFilter?(gift.name) ?? true else { return }
        let key = ComboKey(senderID: sender.userID, receiverID: receiver?.userID ?? "", giftID: gift.giftID)
        var barrage =
            pendingGiftBarrages[key]?.barrage
            ?? LiveGiftBarrage(
                giftID: gift.giftID, giftName: gift.name, giftIconURL: gift.iconURL, count: 0, senderID: sender.userID,
                senderName: sender.userName, senderLevel: sender.level, receiverID: receiver?.userID ?? "",
                receiverName: receiver.map { $0.userName.isEmpty ? $0.userID : $0.userName } ?? "")
        let total = barrage.count.addingReportingOverflow(count)
        barrage.count = total.overflow ? UInt.max : total.partialValue
        pendingGiftBarrages[key]?.timer.cancel()

        let timerID = UUID()
        let timer = DispatchWorkItem { [weak self] in self?.settleBarrage(for: key, timerID: timerID) }
        pendingGiftBarrages[key] = PendingBarrage(barrage: barrage, timerID: timerID, timer: timer)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: timer)
    }

    private func settleBarrage(for key: ComboKey, timerID: UUID) {
        guard pendingGiftBarrages[key]?.timerID == timerID, let pending = pendingGiftBarrages.removeValue(forKey: key)
        else { return }
        appendGiftBarrage(pending.barrage)
    }

    private func appendGiftBarrage(_ gift: LiveGiftBarrage) {
        guard !state.liveID.isEmpty, !giftBarrages.contains(where: { $0.id == "gift-\(gift.id)" }) else { return }

        let senderName = gift.senderName.isEmpty ? gift.senderID : gift.senderName
        giftBarrages.append(
            Comment(
                id: "gift-\(gift.id)",
                senderName: senderName.isEmpty
                    ? LiveKitResources.localizedString("tuilivekit.common.viewer") : senderName, text: "",
                level: gift.senderLevel, role: getRole(for: gift.senderID), gift: gift,
                timestamp: ordersByArrival ? gift.receivedAt : Date().timeIntervalSince1970))
        giftBarrages = Array(giftBarrages.suffix(100))
        rebuildComments()
    }

    private func getRole(for senderID: String) -> Role {
        if !hostUserID.isEmpty, senderID == hostUserID { return .owner }
        return adminUserIDs.contains(senderID) ? .admin : .generalUser
    }

    private func apply(_ barrageState: BarrageState) {
        barrages = Array(barrageState.messageList.suffix(100))
        rebuildTextComments()
    }

    private func rebuildTextComments() {
        let now = Date().timeIntervalSince1970
        textComments = barrages.map { barrage in
            let senderName = barrage.sender.userName.isEmpty ? barrage.sender.userID : barrage.sender.userName
            let senderID = barrage.sender.userID
            let id = "\(barrage.sequence)-\(barrage.timestampInSecond)"
            let seconds = TimeInterval(barrage.timestampInSecond)
            var timestamp = seconds
            if ordersByArrival {
                let localTimestamp =
                    barrage.sequence < 0
                    ? barrage.extensionInfo?[Self.localTipTimestampKey].flatMap(TimeInterval.init) : nil
                let arrival = seconds > 0 ? min(max(now, seconds), seconds + 0.999) : now
                if let localTimestamp, localTimestamp.isFinite, localTimestamp.rounded(.down) == seconds {
                    timestamp = localTimestamp
                } else {
                    timestamp = textArrivals[id] ?? arrival
                }
                textArrivals[id] = timestamp
            }
            return Comment(
                id: id,
                senderName: senderName.isEmpty
                    ? LiveKitResources.localizedString("tuilivekit.common.viewer") : senderName,
                text: barrage.textContent, level: barrage.sender.level, role: getRole(for: senderID), gift: nil,
                timestamp: timestamp)
        }
        if ordersByArrival {
            let ids = Set(textComments.map(\.id))
            textArrivals = textArrivals.filter { ids.contains($0.key) }
        }
        giftBarrages = giftBarrages.map { comment in
            guard let gift = comment.gift else { return comment }
            return Comment(
                id: comment.id, senderName: comment.senderName, text: comment.text, level: comment.level,
                role: getRole(for: gift.senderID), gift: gift, timestamp: comment.timestamp)
        }
        rebuildComments()
    }

    private func rebuildComments() {
        state.comments = Array(
            (textComments + giftBarrages).sorted { lhs, rhs in
                if lhs.timestamp == rhs.timestamp { return lhs.id < rhs.id }
                return lhs.timestamp < rhs.timestamp
            }.suffix(100))
        notify()
    }

    private func notify() { onStateChanged?(state) }
}

struct LiveGiftBarrage: Equatable {
    let id: String
    let giftID: String
    let giftName: String
    let giftIconURL: String
    var count: UInt
    let senderID: String
    let senderName: String
    let senderLevel: Int
    let receiverID: String
    let receiverName: String
    let receivedAt: TimeInterval

    init(
        id: String = UUID().uuidString, giftID: String, giftName: String, giftIconURL: String, count: UInt,
        senderID: String, senderName: String, senderLevel: Int, receiverID: String = "", receiverName: String = "",
        receivedAt: TimeInterval = Date().timeIntervalSince1970
    ) {
        self.id = id
        self.giftID = giftID
        self.giftName = giftName
        self.giftIconURL = giftIconURL
        self.count = count
        self.senderID = senderID
        self.senderName = senderName
        self.senderLevel = senderLevel
        self.receiverID = receiverID
        self.receiverName = receiverName
        self.receivedAt = receivedAt
    }
}
