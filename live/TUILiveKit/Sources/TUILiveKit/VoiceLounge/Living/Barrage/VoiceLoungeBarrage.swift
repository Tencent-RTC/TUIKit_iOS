import AtomicXCore
import Combine
import Foundation
import ImSDK_Plus

@MainActor final class VoiceLoungeBarrage {
    private struct Session {
        let id = UUID()
        let liveID: String
        let lounge: VoiceLounge
    }

    private var session: Session?
    private var openingSubscription: AnyCancellable?
    private var localBarrageSequence = 0

    func activate(liveID: String, voiceLounge: VoiceLounge, fallbackTopic: String) {
        deactivate()
        guard !liveID.isEmpty else { return }
        let session = Session(liveID: liveID, lounge: voiceLounge)
        self.session = session
        let sessionID = session.id
        openingSubscription = voiceLounge.state.subscribe().map(\.currentLounge).first {
            $0.liveID == liveID && !$0.ownerInfo.userID.isEmpty
        }.receive(on: DispatchQueue.main).sink { [weak self] room in
            guard let self, self.session?.id == sessionID else { return }
            self.loadHostProfileForOpeningTips(room.ownerInfo) { [weak self] sender in
                guard let self, let session = self.session, session.id == sessionID else { return }
                let currentRoom = session.lounge.state.value.currentLounge
                guard currentRoom.liveID == liveID, currentRoom.ownerInfo.userID == sender.userID else { return }
                let topic =
                    VoiceLoungeConfig.topicFromMeta(currentRoom.metaData)
                    ?? (currentRoom.notice.isEmpty ? fallbackTopic : currentRoom.notice)
                self.showLocalBarrageTip(sender, text: .civilityNotice)
                self.showLocalBarrageTip(sender, text: .adNotice)
                if !topic.isEmpty { self.showLocalBarrageTip(sender, text: .topicNotice(topic)) }
            }
        }
    }

    func deactivate() {
        session = nil
        openingSubscription = nil
    }

    func showLocalBarrageTip(_ sender: LiveUserInfo, text: String) {
        guard !text.isEmpty, !sender.userID.isEmpty, let session else { return }
        let roomID = session.lounge.state.value.currentLounge.liveID
        guard roomID.isEmpty || roomID == session.liveID else { return }
        appendTip(text, sender: sender, liveID: session.liveID)
    }

    private func appendTip(_ text: String, sender: LiveUserInfo, liveID: String) {
        localBarrageSequence += 1
        var barrage = Barrage()
        barrage.liveID = liveID
        barrage.sender = sender
        barrage.sequence = -localBarrageSequence
        let timestamp = Date().timeIntervalSince1970
        barrage.timestampInSecond = timestamp.rounded(.down)
        barrage.extensionInfo = [BarrageUIStore.localTipTimestampKey: String(timestamp)]
        barrage.messageType = .text
        barrage.textContent = text
        BarrageStore.create(liveID: liveID).appendLocalTip(message: barrage)
    }

    private func loadHostProfileForOpeningTips(_ owner: LiveUserInfo, completion: @escaping (LiveUserInfo) -> Void) {
        if let profile = LoginStore.shared.state.value.loginUserInfo, profile.userID == owner.userID {
            var sender = owner
            sender.userName = profile.nickname ?? ""
            sender.avatarURL = profile.avatarURL ?? ""
            sender.level = Int(profile.level ?? 0)
            completion(sender)
            return
        }
        guard let manager = V2TIMManager.sharedInstance() else {
            completion(owner)
            return
        }
        var didComplete = false
        func finish(_ level: Int?) {
            DispatchQueue.main.async {
                guard !didComplete else { return }
                didComplete = true
                var sender = owner
                if let level { sender.level = max(0, level) }
                completion(sender)
            }
        }
        manager.getUsersInfo(
            [owner.userID],
            succ: { profiles in finish(profiles?.first { $0.userID == owner.userID }.map { Int($0.level) }) },
            fail: { _, _ in finish(nil) })
    }
}

private extension String {
    static var civilityNotice: String { LiveKitResources.localizedString("tuilivekit.voiceroom.notice.civility") }
    static var adNotice: String { LiveKitResources.localizedString("tuilivekit.voiceroom.notice.no_ads") }
    static func topicNotice(_ args: CVarArg...) -> String {
        LiveKitResources.localizedFormat("tuilivekit.voiceroom.notice.topic", args)
    }
}
