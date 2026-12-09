import AtomicXCore
import Combine
import Foundation
import ImSDK_Plus

@MainActor final class VoiceLoungeNoticeStore {
    private var liveID = ""
    private var lounge: VoiceLounge?
    private var role: VoiceLoungeRole = .audience
    private var isActive = false
    private var pendingNotices: [String] = []
    private var cancellables = Set<AnyCancellable>()
    private var sequence = 0
    private var openingTopic = ""
    private var isOpeningTopicShown = false
    private var hostProfileRequestID = 0
    private var requestedHostUserID = ""
    private var resolvedHost: LiveUserInfo?

    func activate(liveID: String, role: VoiceLoungeRole, topic: String, lounge: VoiceLounge) {
        deactivate()
        guard !liveID.isEmpty else { return }
        self.liveID = liveID
        self.lounge = lounge
        self.role = role
        isActive = true
        append(.civilityNotice)
        append(.adNotice)
        openingTopic = topic
        if role == .host { showOpeningTopic() }
        guard !pendingNotices.isEmpty else { return }
        lounge.state.subscribe().map(\.currentLounge).filter { [liveID] info in
            info.liveID == liveID && !info.ownerInfo.userID.isEmpty
        }.first().receive(on: DispatchQueue.main).sink { [weak self] _ in
            self?.flushPending()
            self?.resolveHostProfile()
        }.store(in: &cancellables)
    }

    func updateTopic(_ topic: String) {
        guard isActive, !isOpeningTopicShown else { return }
        openingTopic = topic
    }

    func showOpeningTopic() {
        guard isActive, !isOpeningTopicShown else { return }
        isOpeningTopicShown = true
        guard !openingTopic.isEmpty else { return }
        append(.topicNotice(openingTopic))
    }

    func deactivate() {
        isActive = false
        liveID = ""
        lounge = nil
        openingTopic = ""
        isOpeningTopicShown = false
        pendingNotices = []
        hostProfileRequestID += 1
        requestedHostUserID = ""
        resolvedHost = nil
        cancellables.removeAll()
    }

    private func append(_ text: String) {
        guard let host = hostSender() else {
            pendingNotices.append(text)
            resolveHostProfile()
            return
        }
        appendTip(text, sender: host)
    }

    private func flushPending() {
        guard isActive, let host = hostSender() else { return }
        let notices = pendingNotices
        pendingNotices = []
        notices.forEach { appendTip($0, sender: host) }
    }

    private func appendTip(_ text: String, sender: LiveUserInfo) {
        sequence += 1
        var barrage = Barrage()
        barrage.liveID = liveID
        barrage.sender = sender
        barrage.sequence = -sequence
        barrage.timestampInSecond = Date().timeIntervalSince1970
        barrage.messageType = .text
        barrage.textContent = text
        BarrageStore.create(liveID: liveID).appendLocalTip(message: barrage)
    }

    private func hostSender() -> LiveUserInfo? {
        if role == .host {
            guard let profile = LoginStore.shared.state.value.loginUserInfo, !profile.userID.isEmpty else { return nil }
            var user = LiveUserInfo()
            user.userID = profile.userID
            user.userName = profile.nickname ?? ""
            user.avatarURL = profile.avatarURL ?? ""
            user.level = Int(profile.level ?? 0)
            return user
        }
        guard let info = lounge?.state.value.currentLounge, info.liveID == liveID, !info.ownerInfo.userID.isEmpty
        else { return nil }
        return resolvedHost?.userID == info.ownerInfo.userID ? resolvedHost : nil
    }

    private func resolveHostProfile() {
        guard isActive, role == .audience else { return }
        guard let info = lounge?.state.value.currentLounge else { return }
        let owner = info.ownerInfo
        guard info.liveID == liveID, !owner.userID.isEmpty, requestedHostUserID != owner.userID else { return }
        requestedHostUserID = owner.userID
        let requestID = hostProfileRequestID
        guard let manager = V2TIMManager.sharedInstance() else {
            completeHostProfile(level: nil, owner: owner, requestID: requestID)
            return
        }
        manager.getUsersInfo(
            [owner.userID],
            succ: { [weak self] profiles in
                let level = profiles?.first { $0.userID == owner.userID }.map { Int($0.level) }
                DispatchQueue.main.async { [weak self] in
                    self?.completeHostProfile(level: level, owner: owner, requestID: requestID)
                }
            },
            fail: { [weak self] _, _ in
                DispatchQueue.main.async { [weak self] in
                    self?.completeHostProfile(level: nil, owner: owner, requestID: requestID)
                }
            })
    }

    private func completeHostProfile(level: Int?, owner: LiveUserInfo, requestID: Int) {
        guard isActive, requestID == hostProfileRequestID, requestedHostUserID == owner.userID,
            lounge?.state.value.currentLounge.ownerInfo.userID == owner.userID
        else { return }
        var host = owner
        if let level { host.level = max(0, level) }
        resolvedHost = host
        flushPending()
    }
}

private extension String {
    static var civilityNotice: String { LiveKitResources.localizedString("tuilivekit.voiceroom.notice.civility") }
    static var adNotice: String { LiveKitResources.localizedString("tuilivekit.voiceroom.notice.no_ads") }
    static func topicNotice(_ args: CVarArg...) -> String {
        LiveKitResources.localizedFormat("tuilivekit.voiceroom.notice.topic", args)
    }
}
