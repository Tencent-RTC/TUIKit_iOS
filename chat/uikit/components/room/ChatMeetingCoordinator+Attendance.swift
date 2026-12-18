import Foundation
import AtomicXCore
import ImSDK_Plus

extension ChatMeetingCoordinator {
    internal func onRecvNewMessage(msg: V2TIMMessage) {
        if msg.groupID?.isEmpty != false {
            handleDirectMeetingMessage(msg)
            return
        }
        guard let notice = decodeAttendanceNotice(msg) else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.synchronizeAccount(LoginStore.shared.state.value)
            guard let message = self.knownMeetings[notice.roomID] else { return }
            _ = self.applyAttendanceNotice(notice, raw: msg, to: message)
        }
    }

    private func handleDirectMeetingMessage(_ raw: V2TIMMessage) {
        guard raw.status == .MSG_STATUS_SEND_SUCC,
              let data = raw.customElem?.data, let json = String(data: data, encoding: .utf8),
              let peerID = raw.userID, let senderID = raw.sender,
              let userID = V2TIMManager.sharedInstance().getLoginUser(),
              let decoded = ChatMeetingMessage.decode(json) else { return }
        let isEnd = decoded.businessID == ChatMeetingMessage.endedID
        let local = isEnd
            ? decoded.directEndNotice(for: userID, senderID: senderID, messagePeerID: peerID, isSentBySelf: raw.isSelf)
            : decoded.directCard(for: userID, senderID: senderID, messagePeerID: peerID,
                                 conversationID: "c2c_" + peerID, isSentBySelf: raw.isSelf)
        guard let local else { return }
        let appID = LoginStore.shared.sdkAppID
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.synchronizeAccount(LoginStore.shared.state.value)
            let known = self.knownMeetings[local.roomID]
            guard self.account == "\(appID):\(userID)", local.isCompatible(with: known) else { return }
            if !isEnd {
                self.knownMeetings[local.roomID] = local
                return
            }
            guard let known, known.directPeerID != nil, !self.ended.contains(known.meetingID) else { return }
            self.markEnded(known)
            if let current = self.session, current.message.meetingID == known.meetingID {
                self.finishSession(current, ended: true)
            }
        }
    }

    private func decodeAttendanceNotice(_ raw: V2TIMMessage) -> ChatMeetingMessage? {
        guard raw.groupID != nil, let data = raw.customElem?.data,
              let json = String(data: data, encoding: .utf8), let notice = ChatMeetingMessage.decode(json),
              notice.businessID == ChatMeetingMessage.endedID, notice.attendeeIDs?.isEmpty == false else { return nil }
        return notice
    }

    private func applyAttendanceNotice(_ notice: ChatMeetingMessage, raw: V2TIMMessage, to message: ChatMeetingMessage) -> Bool {
        let key = attendanceKey(message)
        guard !account.isEmpty, raw.groupID == ChatUtil.getGroupID(message.conversationID),
              notice.conversationID == message.conversationID, notice.meetingID == message.meetingID,
              notice.roomID == message.roomID, notice.creatorID == message.creatorID,
              let ids = notice.attendeeIDs, let sender = raw.sender,
              sender == message.creatorID || sender == attendancePublishers[key] else { return false }
        recordAttendance(ids, for: message)
        syncedAttendance.insert(key)
        if ended.contains(message.meetingID) { changes.send(message.meetingID) }
        return true
    }

    internal func refreshAttendance(_ message: ChatMeetingMessage) {
        guard let groupID = ChatUtil.getGroupID(message.conversationID), !groupID.isEmpty else { return }
        let key = attendanceKey(message)
        let now = Date()
        guard !syncedAttendance.contains(key),
              attendanceRequests[key].map({ now.timeIntervalSince($0) >= 60 }) ?? true else { return }
        attendanceRequests[key] = now
        loadAttendancePage(for: message, groupID: groupID, cursor: nil, remaining: 10,
                           generation: accountGeneration, request: now)
    }

    private func loadAttendancePage(for message: ChatMeetingMessage, groupID: String, cursor: V2TIMMessage?,
                                    remaining: Int, generation: UUID, request: Date) {
        let key = attendanceKey(message)
        V2TIMManager.sharedInstance().getGroupHistoryMessageList(groupID: groupID, count: 20, lastMsg: cursor, succ: { [weak self] page in
            DispatchQueue.main.async {
                guard let self, self.accountGeneration == generation, self.attendanceRequests[key] == request else { return }
                let items: [V2TIMMessage] = page ?? []
                for item in items {
                    guard item.status == .MSG_STATUS_SEND_SUCC, let notice = self.decodeAttendanceNotice(item) else { continue }
                    if self.applyAttendanceNotice(notice, raw: item, to: message) { return }
                }
                guard remaining > 1, let next = items.last, let id = next.msgID, id != cursor?.msgID,
                      let time = next.timestamp, time.timeIntervalSince1970 + 300 >= message.createdAt else { return }
                self.loadAttendancePage(for: message, groupID: groupID, cursor: next, remaining: remaining - 1,
                                        generation: generation, request: request)
            }
        }, fail: nil)
    }

    internal func attendanceKey(_ message: ChatMeetingMessage) -> String {
        message.conversationID + "/" + message.meetingID
    }

    private func attendanceStorageKey(_ key: String) -> String {
        "demo.meeting.attendance." + account + "/" + key
    }

    private func attendeeIDs(for message: ChatMeetingMessage) -> [String] {
        let key = attendanceKey(message)
        if let ids = attendance[key] { return ids }
        guard !account.isEmpty, message.hasGroupContext else { return [] }
        let ids = UserDefaults.standard.stringArray(forKey: attendanceStorageKey(key)) ?? []
        attendance[key] = ids
        return ids
    }

    internal func recordAttendance(_ ids: [String], for message: ChatMeetingMessage) {
        guard !account.isEmpty, !ids.isEmpty else { return }
        let previous = attendeeIDs(for: message)
        var seen = Set(previous)
        let added = ids.filter { !$0.isEmpty && seen.insert($0).inserted }
        guard !added.isEmpty else { return }
        let key = attendanceKey(message)
        let updated = previous + added
        attendance[key] = updated
        if message.hasGroupContext {
            UserDefaults.standard.set(updated, forKey: attendanceStorageKey(key))
        }
    }

    internal func snapshot(for message: ChatMeetingMessage) -> ChatMeetingSnapshot {
        var value = snapshots[message.meetingID] ?? ChatMeetingSnapshot()
        if ended.contains(message.meetingID) {
            value.status = .ended
            let ids = attendeeIDs(for: message)
            value.participants = ids.map { ChatMeetingPerson(id: $0, name: $0 == message.creatorID ? message.creatorName : "") }
            value.participantCount = ids.isEmpty ? nil : ids.count
            value.joined = false
            return value
        }
        value.joined = session?.message.meetingID == message.meetingID && session?.joined == true
        return value
    }

    internal func sendMeetingMessage(_ message: ChatMeetingMessage, to conversationID: String, completion: @escaping (Bool) -> Void) {
        if let peerID = message.directPeerID {
            guard [ChatMeetingMessage.invitationID, ChatMeetingMessage.endedID].contains(message.businessID),
                  conversationID == message.conversationID,
                  peerID != message.creatorID, LoginStore.shared.state.value.loginUserInfo?.userID == message.creatorID else {
                completion(false)
                return
            }
        }
        guard let json = message.encoded else {
            completion(false)
            return
        }
        var options = SendMessageOption()
        options.onlineUserOnly = false
        options.needReadReceipt = false
        let description = message.businessID == ChatMeetingMessage.endedID
            ? String(format: meetingText("EndedFormat"), message.title) : "[\(meetingText("Meeting"))] \(message.title)"
        if let groupID = ChatUtil.getGroupID(conversationID) {
            options.offlinePushInfo = Self.groupMessagePushInfo(groupID: groupID, title: message.title,
                                                                                description: description)
        } else if message.directPeerID != nil, message.businessID == ChatMeetingMessage.endedID {
            var push = OfflinePushInfo()
            push.extensionInfo = ["disablePush": true]
            options.offlinePushInfo = push
        }
        let inputStore = MessageInputStore.create(conversationID: conversationID)
        inputStore.sendMessage(
            payload: .custom(CustomSendMessagePayload(customData: json, description: description)), option: options
        ) { [inputStore] result in
            DispatchQueue.main.async {
                _ = inputStore
                if case .success = result {
                    completion(true)
                } else {
                    completion(false)
                }
            }
        }
    }

    internal func notifyEnd(_ message: ChatMeetingMessage) {
        if message.hasGroupContext {
            queueGroupState(message, didEnd: true)
        } else if message.directPeerID == nil || LoginStore.shared.state.value.loginUserInfo?.userID != message.creatorID {
            return
        }
        guard !notified.contains(message.meetingID) else {
            return
        }
        notified.insert(message.meetingID)
        let generation = accountGeneration
        let notice = message.endNotice(attendees: message.hasGroupContext ? attendeeIDs(for: message) : [])
        sendMeetingMessage(notice, to: message.conversationID) { [weak self] success in
            guard let self, self.accountGeneration == generation else {
                return
            }
            if !success {
                self.notified.remove(message.meetingID)
            }
        }
    }

    internal func markEnded(_ message: ChatMeetingMessage) {
        dismissIncomingRoom(message.roomID)
        let firstEnd = ended.insert(message.meetingID).inserted
        cancelCardJoinIfPending(message)
        if firstEnd, !account.isEmpty { refreshAttendance(message) }
        if ended.count > 500 {
            ended = Set(ended.sorted().suffix(500))
        }
        UserDefaults.standard.set(Array(ended), forKey: "demo.meeting.ended." + account)
        var value = snapshot(for: message)
        value.status = .ended
        value.busy = false
        snapshots[message.meetingID] = value
        changes.send(message.meetingID)
    }

    internal static func groupMessagePushInfo(groupID: String, title: String, description: String) -> OfflinePushInfo? {
        guard !groupID.isEmpty else { return nil }
        let payload: [String: Any] = [
            "entity": ["version": 1, "action": 1, "chatType": 2, "sender": groupID],
            "timPushFeatures": ["fcmPushType": 0, "fcmNotificationType": 0]
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload) else { return nil }
        var push = OfflinePushInfo()
        push.title = String(title.prefix(50))
        push.description = String(description.prefix(50))
        push.extensionInfo = [
            "ext": String(decoding: data, as: UTF8.self),
            "AndroidOPPOChannelID": "tuikit",
            "AndroidHuaWeiCategory": "IM",
            "AndroidVIVOCategory": "IM",
            "AndroidHonorImportance": "NORMAL",
            "AndroidMeizuNotifyType": 1,
            "iOSInterruptionLevel": "time-sensitive",
            "enableIOSBackgroundNotification": false
        ]
        return push
    }
}
