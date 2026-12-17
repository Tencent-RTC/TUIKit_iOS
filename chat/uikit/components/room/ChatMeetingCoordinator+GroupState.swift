import Foundation
import AtomicXCore
import ImSDK_Plus

internal final class ChatMeetingGroupStateSync {
    fileprivate var receivedGroupStates: [String: ChatMeetingGroupState] = [:]
    fileprivate var pendingGroupStates: [String: ChatMeetingGroupState] = [:]
    fileprivate var publishedGroupStates: [String: ChatMeetingGroupState] = [:]
    fileprivate var lastGroupPublish: [String: Date] = [:]
    fileprivate var groupPublishRequests: [String: UUID] = [:]
    fileprivate var groupWriteByteLimits: [String: Int] = [:]
    fileprivate var groupStateWork: DispatchWorkItem?

    internal init() {}

    internal func reset() {
        groupStateWork?.cancel()
        groupStateWork = nil
        receivedGroupStates.removeAll()
        pendingGroupStates.removeAll()
        publishedGroupStates.removeAll()
        lastGroupPublish.removeAll()
        groupPublishRequests.removeAll()
        groupWriteByteLimits.removeAll()
    }

    internal func lastReceivedState(for meetingID: String) -> ChatMeetingGroupState? {
        receivedGroupStates[meetingID]
    }
}

extension ChatMeetingCoordinator {
    internal func onGroupAttributeChanged(_ groupID: String!, attributes: NSMutableDictionary!) {
        guard let groupID, let attributes = attributes as? [String: String] else { return }
        let states = ChatMeetingGroupState.decodeStates(attributes[ChatMeetingGroupState.attributeKey])
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.account.isEmpty else { return }
            for message in self.knownMeetings.values where ChatUtil.getGroupID(message.conversationID) == groupID {
                if let state = states[message.meetingID] { self.applyGroupState(state, to: message) }
            }
        }
    }

    private func applyGroupState(_ state: ChatMeetingGroupState, to message: ChatMeetingMessage) {
        guard state.isValid, state.meetingID == message.meetingID, state.roomID == message.roomID else { return }
        if let previous = groupStateSync.receivedGroupStates[message.meetingID], previous.updatedAt > state.updatedAt,
           !state.ended { return }
        groupStateSync.receivedGroupStates[message.meetingID] = state
        if state.ended {
            markEnded(message)
            if let current = session, current.message.meetingID == message.meetingID {
                finishSession(current, ended: true)
            }
        } else if !ended.contains(message.meetingID) {
            var value = snapshot(for: message)
            if !value.joined {
                value.participants = ChatMeetingPerson.ordered(state.rosterParticipants, preserving: value.participants)
                if value.status == .running, value.participantCount == nil {
                    value.participantCount = recentGroupParticipantCount(for: message)
                }
            }
            snapshots[message.meetingID] = value
            changes.send(message.meetingID)
        }
    }

    internal func refreshGroupState(_ message: ChatMeetingMessage, generation: UUID) {
        guard let groupID = ChatUtil.getGroupID(message.conversationID) else { return }
        V2TIMManager.sharedInstance().getGroupAttributes(groupID, keys: [ChatMeetingGroupState.attributeKey], succ: { [weak self] attributes in
            let raw = (attributes as? [String: String])?[ChatMeetingGroupState.attributeKey]
            let states = ChatMeetingGroupState.decodeStates(raw)
            DispatchQueue.main.async {
                guard let self, self.accountGeneration == generation,
                      let state = states[message.meetingID] else { return }
                self.applyGroupState(state, to: message)
            }
        }, fail: nil)
    }

    internal func queueGroupState(_ message: ChatMeetingMessage, didEnd: Bool = false) {
        guard let groupID = ChatUtil.getGroupID(message.conversationID), !groupID.isEmpty else { return }
        let snapshot = snapshot(for: message)
        guard didEnd || (session?.message.meetingID == message.meetingID && session?.joined == true) else { return }
        guard didEnd || (snapshot.participantCount ?? 0) > 0 else { return }
        let count = didEnd ? 0 : (snapshot.participantCount ?? 0)
        var seen = Set<String>()
        var roster: [ChatMeetingPerson] = []
        let limit = min(count, ChatMeetingGroupState.maxRosterSize)
        for person in snapshot.participants {
            if roster.count >= limit { break }
            if !person.id.isEmpty, person.id.utf8.count <= 256, seen.insert(person.id).inserted {
                roster.append(person)
            }
        }
        let previewSize = ChatMeetingGroupState.legacyPreviewSize
        let people = roster.prefix(previewSize).map { person in
            let name = String(person.displayName().prefix(32))
            return ChatMeetingPerson(id: person.id, name: name.utf8.count <= 128 ? name : "")
        }
        let additionalIDs = roster.dropFirst(previewSize).map(\.id)
        let content = ChatMeetingGroupState(version: 1, meetingID: message.meetingID, roomID: message.roomID,
                                           participantCount: count, participants: people, ended: didEnd, updatedAt: 0,
                                           additionalParticipantIDs: additionalIDs.isEmpty ? nil : additionalIDs)
        guard content.isValid else { return }
        if groupStateSync.groupPublishRequests[groupID] == nil, groupStateSync.publishedGroupStates[message.meetingID] == content,
           let publishedAt = groupStateSync.lastGroupPublish[message.meetingID],
           Date().timeIntervalSince(publishedAt) < Self.groupHeartbeatInterval {
            return
        }
        groupStateSync.pendingGroupStates[message.meetingID] = content
        guard groupStateSync.groupStateWork == nil else { return }
        let generation = accountGeneration
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.accountGeneration == generation else { return }
            self.groupStateSync.groupStateWork = nil
            for (id, state) in self.groupStateSync.pendingGroupStates {
                guard let message = self.knownMeetings[state.roomID], message.meetingID == id else { continue }
                self.publishGroupState(message, generation: generation)
            }
        }
        groupStateSync.groupStateWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    private func publishGroupState(_ message: ChatMeetingMessage, generation: UUID, attempts: Int = 3) {
        guard generation == accountGeneration, let state = groupStateSync.pendingGroupStates[message.meetingID],
              let groupID = ChatUtil.getGroupID(message.conversationID),
              groupStateSync.groupPublishRequests[groupID] == nil else { return }
        guard state.ended || (session?.message.meetingID == message.meetingID && session?.joined == true) else {
            groupStateSync.pendingGroupStates.removeValue(forKey: message.meetingID)
            return
        }
        let request = UUID()
        groupStateSync.groupPublishRequests[groupID] = request
        let finish: (Bool, Bool) -> Void = { [weak self] success, written in
            DispatchQueue.main.async {
                self?.finishGroupPublish(message, state: state, groupID: groupID, request: request,
                                         generation: generation, attempts: attempts, success: success, written: written)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.roomQueryTimeout) {
            finish(false, false)
        }
        V2TIMManager.sharedInstance().getGroupAttributes(groupID, keys: [ChatMeetingGroupState.attributeKey], succ: { [weak self] attributes in
            DispatchQueue.main.async {
                self?.writeGroupState(state, for: message, groupID: groupID, request: request, generation: generation,
                                      raw: (attributes as? [String: String])?[ChatMeetingGroupState.attributeKey], finish: finish)
            }
        }, fail: { _, _ in finish(false, false) })
    }

    private func finishGroupPublish(_ message: ChatMeetingMessage, state: ChatMeetingGroupState, groupID: String,
                                    request: UUID, generation: UUID, attempts: Int, success: Bool, written: Bool) {
        guard accountGeneration == generation, groupStateSync.groupPublishRequests[groupID] == request else { return }
        groupStateSync.groupPublishRequests.removeValue(forKey: groupID)
        if written {
            groupStateSync.publishedGroupStates[message.meetingID] = state
            groupStateSync.lastGroupPublish[message.meetingID] = Date()
            if groupStateSync.pendingGroupStates[message.meetingID] == state {
                groupStateSync.pendingGroupStates.removeValue(forKey: message.meetingID)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, self.accountGeneration == generation else { return }
            for pending in self.groupStateSync.pendingGroupStates.values {
                guard let other = self.knownMeetings[pending.roomID],
                      ChatUtil.getGroupID(other.conversationID) == groupID else { continue }
                if other.meetingID == message.meetingID {
                    if success || attempts > 1 {
                        self.publishGroupState(other, generation: generation, attempts: success ? 3 : attempts - 1)
                    }
                } else {
                    self.publishGroupState(other, generation: generation)
                }
            }
        }
    }

    private func writeGroupState(_ state: ChatMeetingGroupState, for message: ChatMeetingMessage, groupID: String,
                                 request: UUID, generation: UUID, raw: String?, finish: @escaping (Bool, Bool) -> Void) {
        guard accountGeneration == generation, groupStateSync.groupPublishRequests[groupID] == request else { return }
        guard state.ended || (session?.message.meetingID == message.meetingID && session?.joined == true) else {
            groupStateSync.pendingGroupStates.removeValue(forKey: message.meetingID)
            finish(true, false)
            return
        }
        var states = ChatMeetingGroupState.decodeStates(raw)
        if let existing = states[message.meetingID], existing.ended {
            groupStateSync.pendingGroupStates.removeValue(forKey: message.meetingID)
            applyGroupState(existing, to: message)
            finish(true, false)
            return
        }
        let outgoing = ChatMeetingGroupState(version: state.version, meetingID: state.meetingID,
                                              roomID: state.roomID, participantCount: state.participantCount,
                                              participants: state.participants, ended: state.ended,
                                              updatedAt: Date().timeIntervalSince1970,
                                              additionalParticipantIDs: state.additionalParticipantIDs)
        states[message.meetingID] = outgoing
        let byteLimit = groupStateSync.groupWriteByteLimits[groupID] ?? ChatMeetingGroupState.writeByteLimit
        guard let json = ChatMeetingGroupState.encodeStates(states, keeping: message.meetingID, byteLimit: byteLimit) else {
            finish(false, false)
            return
        }
        let bytes = json.utf8.count
        V2TIMManager.sharedInstance().setGroupAttributes(groupID: groupID,
            attributes: [ChatMeetingGroupState.attributeKey: json], succ: { finish(true, true) },
            fail: { [weak self] code, _ in
                DispatchQueue.main.async {
                    guard let self, self.accountGeneration == generation,
                          self.groupStateSync.groupPublishRequests[groupID] == request else { return }
                    let minimum = ChatMeetingGroupState.minimumWriteByteLimit
                    if code == 10046, byteLimit > minimum {
                        self.groupStateSync.groupWriteByteLimits[groupID] = max(minimum, min(byteLimit, bytes) / 2)
                    }
                    finish(false, false)
                }
            })
    }
}
