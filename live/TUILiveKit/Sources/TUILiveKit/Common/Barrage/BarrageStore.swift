import AtomicXCore
import Combine
import Foundation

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
    private var textArrivals: [String: TimeInterval] = [:]
    private var sessionID = UUID()
    private var pendingSends = Set<UUID>()
    private(set) var state = State()
    private var barrageStore: BarrageStore?
    private var cancellables = Set<AnyCancellable>()
    private var audienceStore: LiveAudienceStore?
    private var audienceCancellables = Set<AnyCancellable>()
    private var hostUserID = ""
    private var adminUserIDs: Set<String> = []
    private var barrages: [Barrage] = []
    private var textComments: [Comment] = []
    private var giftBarrages: [Comment] = []

    func activate(liveID: String, hostUserID: String) {
        guard !liveID.isEmpty else {
            deactivate()
            return
        }
        if state.liveID == liveID, self.hostUserID == hostUserID, barrageStore != nil { return }

        deactivate()
        state.liveID = liveID
        self.hostUserID = hostUserID

        let sessionID = self.sessionID
        let barrageStore = BarrageStore.create(liveID: liveID)
        self.barrageStore = barrageStore
        barrageStore.state.subscribe().receive(on: DispatchQueue.main).sink { [weak self] barrageState in
            guard let self, self.sessionID == sessionID, self.state.liveID == liveID else { return }
            self.apply(barrageState)
        }.store(in: &cancellables)
        subscribeAdministrators(liveID: liveID, sessionID: sessionID)
    }

    // Administrator marks are room-wide audience state, so the badge also follows later grants and revokes.
    private func subscribeAdministrators(liveID: String, sessionID: UUID) {
        let audienceStore = LiveAudienceStore.create(liveID: liveID)
        self.audienceStore = audienceStore
        audienceStore.state.subscribe().map { Set($0.adminList.map(\.userID).filter { !$0.isEmpty }) }
            .removeDuplicates().receive(on: DispatchQueue.main).sink { [weak self] adminUserIDs in
                guard let self, self.sessionID == sessionID, self.state.liveID == liveID else { return }
                self.adminUserIDs = adminUserIDs
                self.rebuildTextComments()
            }.store(in: &audienceCancellables)
        audienceStore.fetchAudienceList(completion: nil)
    }

    func deactivate() {
        sessionID = UUID()
        pendingSends.removeAll()
        cancellables.removeAll()
        audienceCancellables.removeAll()
        barrageStore = nil
        audienceStore = nil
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
        guard !value.isEmpty else { return }
        guard let barrageStore else { return }
        if isSelfMessageBanned() {
            onSendError?(Self.sendErrorMessage(code: 10017))
            return
        }
        let sessionID = self.sessionID
        let requestID = UUID()
        let liveID = state.liveID
        pendingSends.insert(requestID)
        barrageStore.sendTextMessage(text: value, extensionInfo: nil) { [weak self] result in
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

    func appendGiftBarrage(_ gift: LiveGiftBarrage) {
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
